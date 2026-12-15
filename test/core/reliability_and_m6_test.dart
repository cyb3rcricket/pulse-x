import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/app/pulse_x_app.dart';
import 'package:pulse_x/core/app_info.dart';
import 'package:pulse_x/core/models/metric_status.dart';
import 'package:pulse_x/core/models/service_models.dart';
import 'package:pulse_x/core/providers/io_abstractions.dart';
import 'package:pulse_x/core/providers/telemetry_provider_factory.dart';
import 'package:pulse_x/core/sampling/sampling_coordinator.dart';
import 'package:pulse_x/core/settings/app_settings.dart';
import 'package:pulse_x/core/settings/settings_controller.dart';
import 'package:pulse_x/core/settings/settings_store.dart';
import 'package:pulse_x/integrations/hermes/hermes_provider.dart';
import 'package:pulse_x/windowing/autostart_adapter.dart';
import 'package:pulse_x/windowing/window_adapter.dart';

import '../helpers/fakes.dart';

void main() {
  group('M6: Reliability, performance guards, accuracy, and version consistency', () {
    test('SamplingCoordinator batches core ticks into 1 snapshot notification and resets baselines on suspend/resume', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 12, 18, 0, 0));
      final files = FakeFileReader(<String, String>{
        '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
        '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n',
        '/proc/net/dev': '''
Inter-| Receive | Transmit
 face |bytes packets errs drop fifo frame compressed multicast|bytes packets errs drop fifo colls carrier compressed
wlp12s0: 1000 1 0 0 0 0 0 0 1000 1 0 0 0 0 0 0
''',
        '/sys/class/net/wlp12s0/operstate': 'up\n',
        '/etc/os-release': 'PRETTY_NAME="Test Linux"\n',
        '/proc/uptime': '100.0 0.0\n',
      });

      final providers = TelemetryProviderFactory.create(
        operatingSystemOverride: 'linux',
        clock: clock,
        fileReader: files,
        commandRunner: FakeCommandRunner(
          (_, _) async =>
              const CommandResult(exitCode: 0, stdout: '', stderr: ''),
        ),
      );
      final coordinator = SamplingCoordinator(
        providers: providers,
        clock: clock,
      );
      addTearDown(coordinator.dispose);

      var notifications = 0;
      coordinator.snapshot.addListener(() => notifications++);

      // Coalesced core poll avoids 4 separate unbatched ValueNotifier updates.
      await coordinator.sampleCoreNow();
      expect(notifications, lessThanOrEqualTo(2));
      final afterFirst = notifications;

      clock.advance(const Duration(seconds: 1));
      files.files['/proc/stat'] = 'cpu  150 0 150 900 0 0 0 0 0 0\n';
      files.files['/proc/net/dev'] = '''
Inter-| Receive | Transmit
 face |bytes packets errs drop fifo frame compressed multicast|bytes packets errs drop fifo colls carrier compressed
wlp12s0: 5000 2 0 0 0 0 0 0 3000 2 0 0 0 0 0 0
''';
      await coordinator.sampleCoreNow();
      expect(notifications - afterFirst, lessThanOrEqualTo(2));
      expect(
        coordinator.snapshot.value.cpu.utilization.status,
        MetricStatus.valid,
      );
      expect(coordinator.snapshot.value.network.status, MetricStatus.valid);

      // Simulate system suspend/resume (wall clock jumps +120s while monotonic advances 1s)
      clock.currentNow = clock.currentNow.add(const Duration(seconds: 120));
      clock.elapsed += const Duration(seconds: 1);
      files.files['/proc/stat'] = 'cpu  200 0 200 1000 0 0 0 0 0 0\n';
      await coordinator.sampleCoreNow();
      expect(
        coordinator.snapshot.value.cpu.utilization.status,
        MetricStatus.warmingUp,
      );
      expect(coordinator.snapshot.value.network.status, MetricStatus.warmingUp);

      // Minimized pause stops timers and marks paused state cleanly
      coordinator.setPausedForMinimized(true);
      expect(coordinator.isPausedForMinimized, isTrue);
      coordinator.setPausedForMinimized(false);
      expect(coordinator.isPausedForMinimized, isFalse);
    });

    test('LocalHermesProvider caches service-status descriptor and uses fast systemctl path', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 12, 18, 0, 0));
      var hermesCalls = 0;
      var systemctlCalls = 0;

      final runner = FakeCommandRunner((exe, args) async {
        if (exe == 'hermes') {
          hermesCalls++;
          if (args.contains('--version')) {
            return const CommandResult(
              exitCode: 0,
              stdout: 'Hermes Agent v1.0.2\n',
              stderr: '',
            );
          }
          return const CommandResult(
            exitCode: 0,
            stdout: '{"available":true,"backend":"systemd","installed":true,"enabled":true}\n',
            stderr: '',
          );
        }
        if (exe == 'systemctl') {
          systemctlCalls++;
          return const CommandResult(
            exitCode: 3,
            stdout: 'inactive\n',
            stderr: '',
          );
        }
        return const CommandResult(exitCode: 1, stdout: '', stderr: '');
      });

      final provider = LocalHermesProvider(commandRunner: runner, clock: clock);
      final s1 = await provider.sample();
      expect(s1.state, ServiceState.stopped);
      expect(hermesCalls, 2); // service-status + --version once
      expect(systemctlCalls, 1);

      // 10s later (within 60s descriptor TTL): ONLY systemctl runs (0 Python spawns!)
      clock.advance(const Duration(seconds: 10));
      final s2 = await provider.sample();
      expect(s2.state, ServiceState.stopped);
      expect(hermesCalls, 2);
      expect(systemctlCalls, 2);
    });

    test('LinuxXdgAutostartAdapter safely escapes paths with spaces and detects obsolete targets', () async {
      final tmpDir = await Directory.systemTemp.createTemp('pulse_x_m6_auto_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final fakeBin = File('${tmpDir.path}/My Apps/pulse x');
      await fakeBin.parent.create(recursive: true);
      await fakeBin.writeAsString('#!/bin/sh\n');

      final desktopPath = '${tmpDir.path}/pulse-x.desktop';
      final adapter = LinuxXdgAutostartAdapter(
        desktopFilePathOverride: desktopPath,
        executablePathOverride: fakeBin.path,
      );

      expect(await adapter.setEnabled(true), isTrue);
      final content = await File(desktopPath).readAsString();
      expect(content, contains('Exec="${fakeBin.path}"'));
      expect(LinuxXdgAutostartAdapter.extractExecPath(content), fakeBin.path);
      expect(await adapter.isEnabled(verifyExecutableExists: true), isTrue);

      // Remove binary -> obsolete path detected cleanly
      await fakeBin.delete();
      expect(await adapter.isEnabled(verifyExecutableExists: true), isFalse);
    });

    test(
      'AppInfo.version stays synchronized with pubspec.yaml version',
      () async {
        final pubspec = await File('pubspec.yaml').readAsString();
        final match = RegExp(
          r'^version:\s*([^\s+]+)',
          multiLine: true,
        ).firstMatch(pubspec);
        expect(match, isNotNull);
        expect(match!.group(1), AppInfo.version);
      },
    );

    testWidgets(
      'Exposes accessible window control semantics and handles minimized events cleanly',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 790);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final clock = FakeClock(DateTime.utc(2026, 12, 12, 18, 0, 0));
        final providers = TelemetryProviderFactory.create(
          operatingSystemOverride: 'linux',
          clock: clock,
          fileReader: FakeFileReader(<String, String>{
            '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
            '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n',
            '/etc/os-release': 'PRETTY_NAME="Fixture Linux"\n',
            '/proc/uptime': '100.0 0.0\n',
          }),
          commandRunner: FakeCommandRunner(
            (_, _) async =>
                const CommandResult(exitCode: 0, stdout: '', stderr: ''),
          ),
        );

        final coordinator = SamplingCoordinator(
          providers: providers,
          clock: clock,
          coreInterval: const Duration(hours: 1),
        );
        addTearDown(coordinator.dispose);

        final settings = SettingsController(
          store: MemorySettingsStore(AppSettings.defaults),
        );
        addTearDown(settings.dispose);

        final windowAdapter = FakeWindowAdapter(
          capabilities: const WindowCapabilities(
            platformName: 'linux',
            sessionType: 'wayland',
            canResize: true,
            canCustomChrome: true,
            canPosition: false,
            canAlwaysOnTop: false,
            canTransparency: false,
            canSystemTray: false,
            canAutoStart: true,
          ),
        );

        final semanticsHandle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            PulseXApp(
              coordinator: coordinator,
              settingsController: settings,
              windowAdapter: windowAdapter,
            ),
          );
          await tester.pumpAndSettle();

          // Accessible names for custom-painted window & mode controls
          expect(find.bySemanticsLabel('Minimize window'), findsOneWidget);
          expect(find.bySemanticsLabel('Maximize window'), findsOneWidget);
          expect(find.bySemanticsLabel('Close Pulse X'), findsOneWidget);
          expect(
            find.bySemanticsLabel('Switch to compact windowshade mode'),
            findsOneWidget,
          );
          expect(find.bySemanticsLabel('Open preferences'), findsOneWidget);

          // Minimized signal pauses coordinator; unminimize resumes it cleanly
          windowAdapter.simulateMinimized(true);
          expect(coordinator.isPausedForMinimized, isTrue);
          windowAdapter.simulateMinimized(false);
          expect(coordinator.isPausedForMinimized, isFalse);

          // Live and Economy refresh presets in Monitoring preferences
          await tester.tap(find.text('PREFS'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('MONITORING'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('ECONOMY (3s / 5s)'));
          await tester.pumpAndSettle();
          expect(settings.value.coreIntervalSec, 3);
          expect(settings.value.gpuIntervalSec, 5);
          expect(settings.value.storageIntervalSec, 30);
          expect(settings.value.serviceIntervalSec, 30);

          await tester.tap(find.text('LIVE (1s / 2s)'));
          await tester.pumpAndSettle();
          expect(settings.value.coreIntervalSec, 1);
          expect(settings.value.gpuIntervalSec, 2);
          expect(settings.value.storageIntervalSec, 10);
          expect(settings.value.serviceIntervalSec, 10);
        } finally {
          semanticsHandle.dispose();
        }
      },
    );
  });
}

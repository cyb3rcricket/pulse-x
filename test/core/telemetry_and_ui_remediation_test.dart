import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_x/app/pulse_x_app.dart';
import 'package:pulse_x/core/models/metric_status.dart';
import 'package:pulse_x/core/models/service_models.dart';
import 'package:pulse_x/core/providers/io_abstractions.dart';
import 'package:pulse_x/core/providers/telemetry_provider_factory.dart';
import 'package:pulse_x/core/sampling/sampling_coordinator.dart';
import 'package:pulse_x/core/settings/app_settings.dart';
import 'package:pulse_x/core/settings/settings_controller.dart';
import 'package:pulse_x/core/settings/settings_store.dart';
import 'package:pulse_x/integrations/hermes/hermes_parsers.dart';
import 'package:pulse_x/integrations/hermes/hermes_provider.dart';
import 'package:pulse_x/integrations/ollama/ollama_provider.dart';
import 'package:pulse_x/platforms/linux/linux_hardware_parsers.dart';
import 'package:pulse_x/platforms/linux/linux_hardware_providers.dart';
import 'package:pulse_x/platforms/linux/linux_telemetry_providers.dart';
import 'package:pulse_x/ui/components/neural_subsystem_panel.dart';
import 'package:pulse_x/ui/components/reactor_storage_bar.dart';
import 'package:pulse_x/ui/screens/compact_dashboard_screen.dart';
import 'package:pulse_x/ui/screens/reactor_dashboard_screen.dart';
import 'package:pulse_x/windowing/autostart_adapter.dart';
import 'package:pulse_x/windowing/window_adapter.dart';

import '../helpers/fakes.dart';

void main() {
  group(
    'PX-UI-001: Named window controls expose accessible tap activation',
    () {
      testWidgets(
        'Minimize, Close, and Open preferences expose SemanticsAction.tap and fire callbacks',
        (WidgetTester tester) async {
          tester.view.physicalSize = const Size(1080, 790);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);

          final semanticsHandle = tester.ensureSemantics();

          final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
          final hw = TelemetryProviderFactory.create(
            operatingSystemOverride: 'linux',
            clock: clock,
            fileReader: FakeFileReader(<String, String>{
              '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
              '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n',
              '/etc/os-release': 'PRETTY_NAME="Test Linux"\n',
              '/proc/uptime': '100.0 0.0\n',
            }),
            commandRunner: FakeCommandRunner(
              (_, _) async =>
                  const CommandResult(exitCode: 0, stdout: '', stderr: ''),
            ),
          );
          final coordinator = SamplingCoordinator(
            providers: hw,
            clock: clock,
            coreInterval: const Duration(hours: 1),
            hardwareInterval: const Duration(hours: 1),
            storageInterval: const Duration(hours: 1),
          );
          addTearDown(coordinator.dispose);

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

          await tester.pumpWidget(
            PulseXApp(
              coordinator: coordinator,
              settingsStore: MemorySettingsStore(),
              windowAdapter: windowAdapter,
              autostartAdapter: const UnsupportedAutostartAdapter(
                platformName: 'test',
              ),
            ),
          );
          await tester.pumpAndSettle();

          final minFinder = find.bySemanticsLabel('Minimize window');
          final closeFinder = find.bySemanticsLabel('Close Pulse X');
          final prefsFinder = find.bySemanticsLabel('Open preferences');

          expect(minFinder, findsOneWidget);
          expect(closeFinder, findsOneWidget);
          expect(prefsFinder, findsOneWidget);

          final minNode = tester.getSemantics(minFinder);
          final closeNode = tester.getSemantics(closeFinder);
          final prefsNode = tester.getSemantics(prefsFinder);

          expect(
            minNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
          expect(
            closeNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
          expect(
            prefsNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );

          tester.semantics.tap(find.semantics.byLabel('Minimize window'));
          await tester.pump();
          expect(windowAdapter.minimizeCalls, 1);

          tester.semantics.tap(find.semantics.byLabel('Close Pulse X'));
          await tester.pumpAndSettle();
          expect(windowAdapter.closeCalls, 1);

          tester.semantics.tap(find.semantics.byLabel('Open preferences'));
          await tester.pumpAndSettle();
          expect(find.text('APPEARANCE'), findsOneWidget);
          semanticsHandle.dispose();
        },
      );
    },
  );

  group(
    'PX-UI-002: Responsive footer at minimum window dimensions and text scales',
    () {
      testWidgets(
        'Full (640x520) and Compact (520x195) render without overflow at 1x, 1.5x, 2x',
        (WidgetTester tester) async {
          final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
          final hw = TelemetryProviderFactory.create(
            operatingSystemOverride: 'linux',
            clock: clock,
            fileReader: FakeFileReader(<String, String>{
              '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
              '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n',
              '/etc/os-release': 'PRETTY_NAME="Test Linux"\n',
              '/proc/uptime': '100.0 0.0\n',
            }),
            commandRunner: FakeCommandRunner(
              (_, _) async => const CommandResult(
                exitCode: 0,
                stdout:
                    'Filesystem Type 1B-blocks Used Available Capacity Mounted on\n'
                    '/dev/sda2 ext4 100000 50000 45000 50% /\n',
                stderr: '',
              ),
            ),
          );
          final coordinator = SamplingCoordinator(
            providers: hw,
            clock: clock,
            coreInterval: const Duration(hours: 1),
            hardwareInterval: const Duration(hours: 1),
            storageInterval: const Duration(hours: 1),
          );
          addTearDown(coordinator.dispose);
          await coordinator.sampleCoreNow();
          await coordinator.sampleStorageNow();

          for (final scale in <double>[1.0, 1.5, 2.0]) {
            // Full minimum size 640x520
            tester.view.physicalSize = const Size(640, 520);
            tester.view.devicePixelRatio = 1.0;
            await tester.pumpWidget(
              MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: MaterialApp(
                  home: ReactorDashboardScreen(
                    coordinator: coordinator,
                    settings: AppSettings.defaults,
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'Full 640x520 overflowed at ${scale}x text scale',
            );

            // Compact minimum size 520x195
            tester.view.physicalSize = const Size(520, 195);
            await tester.pumpWidget(
              MediaQuery(
                data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                child: MaterialApp(
                  home: CompactDashboardScreen(
                    coordinator: coordinator,
                    settings: AppSettings.defaults,
                    showWindowButtons: false,
                    isMaximized: false,
                    onExpandToFull: () {},
                    onOpenPreferences: () {},
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'Compact 520x195 overflowed at ${scale}x text scale',
            );
          }
          tester.view.resetPhysicalSize();
        },
      );
    },
  );

  group('PX-UI-003 & PX-UI-005: Window memory constraints and live Preferences refresh', () {
    testWidgets(
      'applies full mode constraints with rememberWindowSize=false and saves size on close',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 790);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
        final hw = TelemetryProviderFactory.create(
          operatingSystemOverride: 'linux',
          clock: clock,
          fileReader: FakeFileReader(<String, String>{
            '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
            '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n',
          }),
          commandRunner: FakeCommandRunner(
            (_, _) async =>
                const CommandResult(exitCode: 0, stdout: '', stderr: ''),
          ),
        );
        final coordinator = SamplingCoordinator(
          providers: hw,
          clock: clock,
          coreInterval: const Duration(hours: 1),
          hardwareInterval: const Duration(hours: 1),
          storageInterval: const Duration(hours: 1),
        );
        addTearDown(coordinator.dispose);

        final store = MemorySettingsStore(
          AppSettings.defaults.copyWith(rememberWindowSize: false),
        );
        final controller = SettingsController(
          store: store,
          initialSettings: AppSettings.defaults.copyWith(
            rememberWindowSize: false,
          ),
        );
        addTearDown(controller.dispose);

        final adapter = FakeWindowAdapter(
          capabilities: const WindowCapabilities(
            platformName: 'linux',
            sessionType: 'x11',
            canResize: true,
            canCustomChrome: true,
            canPosition: true,
            canAlwaysOnTop: true,
            canTransparency: false,
            canSystemTray: false,
            canAutoStart: true,
          ),
        );

        await tester.pumpWidget(
          PulseXApp(
            coordinator: coordinator,
            settingsController: controller,
            windowAdapter: adapter,
            autostartAdapter: const UnsupportedAutostartAdapter(
              platformName: 'test',
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Switch to Compact -> back to Full with rememberWindowSize == false.
        await tester.tap(
          find.bySemanticsLabel('Switch to compact windowshade mode'),
        );
        await tester.pumpAndSettle();
        expect(adapter.currentHeight, AppSettings.defaults.savedCompactHeight);

        await tester.tap(find.bySemanticsLabel('Expand to full dashboard'));
        await tester.pumpAndSettle();
        expect(
          adapter.currentHeight,
          AppSettings.defaults.savedFullHeight,
          reason: 'Switching Compact->Full with rememberWindowSize=false must restore full size/min constraints',
        );

        // Enable rememberWindowSize, simulate user resize, and close -> persisted!
        await controller.update(
          controller.value.copyWith(rememberWindowSize: true),
        );
        await tester.pump();
        adapter.currentWidth = 1234;
        adapter.currentHeight = 820;

        await tester.tap(find.bySemanticsLabel('Close Pulse X'));
        await tester.pumpAndSettle();
        expect(controller.value.savedFullWidth, 1234);
        expect(controller.value.savedFullHeight, 820);
        expect(adapter.closeCalls, 1);
      },
    );

    testWidgets(
      'Preferences Monitoring tab updates mounts live when coordinator refreshes',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 790);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
        var includeSecondDrive = false;
        final hw = TelemetryProviderFactory.create(
          operatingSystemOverride: 'linux',
          clock: clock,
          fileReader: FakeFileReader(<String, String>{
            '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
            '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n',
          }),
          commandRunner: FakeCommandRunner((exe, args) async {
            final extra = includeSecondDrive
                ? '/dev/sdb1 ext4 500000 100000 380000 20% /mnt/usb\n'
                : '';
            return CommandResult(
              exitCode: 0,
              stdout:
                  'Filesystem Type 1B-blocks Used Available Capacity Mounted on\n'
                  '/dev/sda2 ext4 100000 50000 45000 50% /\n$extra',
              stderr: '',
            );
          }),
        );
        final coordinator = SamplingCoordinator(
          providers: hw,
          clock: clock,
          coreInterval: const Duration(hours: 1),
          hardwareInterval: const Duration(hours: 1),
          storageInterval: const Duration(hours: 1),
        );
        addTearDown(coordinator.dispose);

        await tester.pumpWidget(
          PulseXApp(
            coordinator: coordinator,
            settingsStore: MemorySettingsStore(),
            windowAdapter: FakeWindowAdapter(
              capabilities: WindowCapabilities.conservativeFallback(),
            ),
            autostartAdapter: const UnsupportedAutostartAdapter(
              platformName: 'test',
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.bySemanticsLabel('Open preferences'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('MONITORING'));
        await tester.pumpAndSettle();

        expect(find.textContaining('/ (ext4)'), findsOneWidget);
        expect(find.textContaining('/mnt/usb'), findsNothing);

        // Plug in a second drive and refresh while Preferences remains open.
        includeSecondDrive = true;
        await coordinator.sampleStorageNow();
        await tester.pumpAndSettle();

        expect(find.textContaining('/ (ext4)'), findsOneWidget);
        expect(find.textContaining('/mnt/usb (ext4)'), findsOneWidget);
      },
    );
  });

  group('PX-TEL-001 through PX-TEL-010: Telemetry accuracy regressions', () {
    test('PX-TEL-001: History trims by time window independently of polling cadence', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
      final hw = TelemetryProviderFactory.create(
        operatingSystemOverride: 'linux',
        clock: clock,
        fileReader: FakeFileReader(<String, String>{
          '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
          '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n',
        }),
        commandRunner: FakeCommandRunner(
          (_, _) async =>
              const CommandResult(exitCode: 0, stdout: '', stderr: ''),
        ),
      );
      final coordinator = SamplingCoordinator(providers: hw, clock: clock);
      addTearDown(coordinator.dispose);

      coordinator.applySettings(
        AppSettings.defaults.copyWith(
          historyDurationSec: 30,
          coreIntervalSec: 3,
        ),
      );
      for (var i = 0; i < 20; i++) {
        await coordinator.sampleCoreNow();
        clock.advance(const Duration(seconds: 3));
      }
      final memHistory = coordinator.snapshot.value.memoryHistory;
      final span = memHistory.last.observedAt.difference(
        memHistory.first.observedAt,
      );
      expect(span.inSeconds, lessThanOrEqualTo(30));
    });

    testWidgets(
      'PX-TEL-002: Temperature-only GPU shows Unavailable for utilization (not LIVE)',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 790);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
        final files = FakeFileReader(
          <String, String>{
            '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
            '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n',
            '/sys/class/drm/card0/device/vendor': '0x8086\n',
            '/sys/class/drm/card0/device/device': '0x9a49\n',
            '/sys/class/drm/card0/device/hwmon/hwmon1/temp1_input': '44000\n',
          },
          <String, List<String>>{
            '/sys/class/drm': <String>['/sys/class/drm/card0'],
            '/sys/class/drm/card0/device/hwmon': <String>[
              '/sys/class/drm/card0/device/hwmon/hwmon1',
            ],
          },
        );
        final hw = TelemetryProviderFactory.create(
          operatingSystemOverride: 'linux',
          clock: clock,
          fileReader: files,
          commandRunner: FakeCommandRunner(
            (_, _) async =>
                const CommandResult(exitCode: 0, stdout: '', stderr: ''),
          ),
        );
        final coordinator = SamplingCoordinator(providers: hw, clock: clock);
        addTearDown(coordinator.dispose);
        await coordinator.sampleHardwareNow();

        await tester.pumpWidget(
          MaterialApp(
            home: ReactorDashboardScreen(
              coordinator: coordinator,
              settings: AppSettings.defaults,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // GPU device has temp (44.0 °C) but no gpu_busy_percent -> GPU USAGE must NOT say LIVE!
        final gpuUsageRow = find
            .ancestor(of: find.text('GPU USAGE'), matching: find.byType(Row))
            .first;
        expect(
          find.descendant(of: gpuUsageRow, matching: find.text('UNAVAILABLE')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: gpuUsageRow, matching: find.text('LIVE')),
          findsNothing,
        );
      },
    );

    test('PX-TEL-003: GPU PCI identity, cache invalidation on swap, multi-sensor hwmon, and unclassified memory', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
      final files = FakeFileReader(
        <String, String>{
          '/sys/class/drm/card0/device/vendor': '0x1002\n',
          '/sys/class/drm/card0/device/device': '0x9999\n',
          '/sys/class/drm/card0/device/mem_info_vram_used': '104857600\n',
          '/sys/class/drm/card0/device/mem_info_vram_total': '536870912\n',
          '/sys/class/drm/card0/device/uevent': 'PCI_SLOT_NAME=0000:01:00.0\n',
          '/sys/class/drm/card0/device/hwmon/hwmon0/temp1_input': '31000\n',
          '/sys/class/drm/card0/device/hwmon/hwmon0/temp1_label': 'mem\n',
          '/sys/class/drm/card0/device/hwmon/hwmon0/temp2_input': '58000\n',
          '/sys/class/drm/card0/device/hwmon/hwmon0/temp2_label': 'edge\n',
        },
        <String, List<String>>{
          '/sys/class/drm': <String>['/sys/class/drm/card0'],
          '/sys/class/drm/card0/device/hwmon': <String>[
            '/sys/class/drm/card0/device/hwmon/hwmon0',
          ],
          '/sys/class/drm/card0/device/hwmon/hwmon0': <String>[
            '/sys/class/drm/card0/device/hwmon/hwmon0/temp1_input',
            '/sys/class/drm/card0/device/hwmon/hwmon0/temp2_input',
          ],
        },
      );

      final runner = FakeCommandRunner((exe, args) async {
        if (exe == 'lspci' && args.contains('0000:01:00.0')) {
          return const CommandResult(
            exitCode: 0,
            stdout: '01:00.0 VGA: Custom Graphics [Small Card A]\n',
            stderr: '',
          );
        }
        if (exe == 'lspci' && args.contains('0000:02:00.0')) {
          return const CommandResult(
            exitCode: 0,
            stdout: '02:00.0 VGA: Custom Graphics [Radeon RX 7600]\n',
            stderr: '',
          );
        }
        return const CommandResult(exitCode: 1, stdout: '', stderr: '');
      });

      final provider = LinuxGpuProvider(
        fileReader: files,
        commandRunner: runner,
        clock: clock,
      );

      final first = await provider.sample();
      expect(first.devices.single.id, 'pci:0000:01:00.0');
      expect(first.devices.single.name, 'Small Card A');
      expect(first.devices.single.vramLabel, 'GPU Memory (unclassified)');
      expect(
        first.devices.single.temperatureCelsius.value,
        closeTo(58.0, 0.01),
      );
      expect(first.devices.single.temperatureLabel, 'edge');

      // Swap card0 to a different PCI slot/device -> cache must NOT return old name.
      files.files['/sys/class/drm/card0/device/uevent'] =
          'PCI_SLOT_NAME=0000:02:00.0\n';
      files.files['/sys/class/drm/card0/device/device'] = '0x7480\n';
      final swapped = await provider.sample();
      expect(swapped.devices.single.id, 'pci:0000:02:00.0');
      expect(swapped.devices.single.name, 'Radeon RX 7600');
      expect(swapped.devices.single.vramLabel, 'Dedicated VRAM');

      // Non-finite CSV numbers rejected cleanly.
      final nv = parseNvidiaSmiCsv(
        '0, NVIDIA Test, NaN, Infinity, [N/A], NaN',
        observedAt: clock.now(),
      );
      expect(nv.single.utilization.status, MetricStatus.unavailable);
      expect(nv.single.temperatureCelsius.status, MetricStatus.unavailable);
      expect(nv.single.vramTotalBytes, isNull);
    });

    testWidgets(
      'PX-TEL-004: Failed Ollama /api/tags shows inventory unavailable instead of 0 installed',
      (WidgetTester tester) async {
        final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
        final http = FakeLocalHttpClient((uri) async {
          if (uri.path == '/api/ps') {
            return const LocalHttpResponse(
              statusCode: 200,
              body: '{"models":[]}',
            );
          }
          if (uri.path == '/api/tags') {
            return const LocalHttpResponse(
              statusCode: null,
              body: '',
              timedOut: true,
              errorMessage: 'Local API request timed out',
            );
          }
          return const LocalHttpResponse(
            statusCode: 200,
            body: '{"version":"0.40.22"}',
          );
        });

        final provider = LocalOllamaProvider(
          httpClient: http,
          commandRunner: FakeCommandRunner(
            (_, _) async =>
                const CommandResult(exitCode: 0, stdout: '', stderr: ''),
          ),
          clock: clock,
        );
        final sample = await provider.sample();
        expect(sample.state, ServiceState.running);
        expect(sample.inventoryAvailable, isFalse);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NeuralSubsystemPanel(
                neural: NeuralSubsystemSnapshot(
                  ollama: sample,
                  hermes: HermesStatusSample.initial(clock.now()),
                  tailscale: TailscaleStatusSample.initial(clock.now()),
                ),
                now: clock.now(),
                initiallyExpanded: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('inventory unavailable'), findsWidgets);
        expect(find.textContaining('0 models installed'), findsNothing);
      },
    );

    test('PX-TEL-006: Hermes non-zero failure is unavailable (not stopped), activating is unknown, version refreshes', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
      final failed = classifyHermesGatewayStatus(
        statusStdout: '',
        statusStderr: 'Traceback: unexpected database error',
        exitCode: 1,
        descriptor: const HermesServiceDescriptor(
          available: true,
          installed: true,
          enabled: true,
          backend: 'systemd',
        ),
      );
      expect(failed, ServiceState.unavailable);

      var versionStr = 'Hermes Agent v1.0.2\n';
      final runner = FakeCommandRunner((exe, args) async {
        if (exe == 'hermes' && args.contains('service-status')) {
          return const CommandResult(
            exitCode: 0,
            stdout: '{"available":true,"backend":"systemd","installed":true,"enabled":true}\n',
            stderr: '',
          );
        }
        if (exe == 'hermes' && args.contains('--version')) {
          return CommandResult(exitCode: 0, stdout: versionStr, stderr: '');
        }
        if (exe == 'systemctl') {
          return const CommandResult(
            exitCode: 3,
            stdout: 'activating\n',
            stderr: '',
          );
        }
        return const CommandResult(exitCode: 1, stdout: '', stderr: '');
      });

      final provider = LocalHermesProvider(
        commandRunner: runner,
        clock: clock,
        descriptorCacheTtl: const Duration(seconds: 60),
      );
      final s1 = await provider.sample();
      expect(s1.state, ServiceState.unknown);
      expect(s1.version, 'v1.0.2');

      // Upgrade CLI and advance past descriptor TTL -> version refreshes!
      versionStr = 'Hermes Agent v1.2.0\n';
      clock.advance(const Duration(seconds: 61));
      final s2 = await provider.sample();
      expect(s2.version, 'v1.2.0');
    });

    test('PX-TEL-007: Network auto-selection prefers default route and active delta over idle high-total adapter', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
      final files = FakeFileReader(<String, String>{
        '/proc/net/dev': '''
Inter-|   Receive |  Transmit
 face |bytes packets errs drop fifo frame compressed multicast|bytes packets errs drop fifo colls carrier compressed
  eth0: 999999999 0 0 0 0 0 0 0 999999999 0 0 0 0 0 0 0
  wlan0: 1000 0 0 0 0 0 0 0 1000 0 0 0 0 0 0 0
''',
        '/sys/class/net/eth0/operstate': 'up\n',
        '/sys/class/net/wlan0/operstate': 'up\n',
        '/proc/net/route':
            'Iface\tDestination\tGateway\tFlags\tRefCnt\tUse\tMetric\tMask\n'
            'wlan0\t00000000\t0101A8C0\t0003\t0\t0\t100\t00000000\n',
      });

      final provider = LinuxNetworkProvider(fileReader: files, clock: clock);
      final s1 = await provider.sample();
      expect(s1.interfaceName, 'wlan0');

      // Without default route, active delta on wlan0 beats idle eth0.
      files.files.remove('/proc/net/route');
      clock.advance(const Duration(seconds: 1));
      files.files['/proc/net/dev'] = '''
Inter-|   Receive |  Transmit
 face |bytes packets errs drop fifo frame compressed multicast|bytes packets errs drop fifo colls carrier compressed
  eth0: 999999999 0 0 0 0 0 0 0 999999999 0 0 0 0 0 0 0
  wlan0: 50000 0 0 0 0 0 0 0 25000 0 0 0 0 0 0 0
''';
      final s2 = await provider.sample();
      expect(s2.interfaceName, 'wlan0');
      expect(s2.status, MetricStatus.valid);
    });

    test('PX-TEL-008: CPU refreshes logical cores and labels ACPI / dual-socket sensors accurately', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
      final files = FakeFileReader(
        <String, String>{
          '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
          '/sys/class/hwmon/hwmon0/name': 'acpitz\n',
          '/sys/class/hwmon/hwmon0/temp1_input': '41000\n',
        },
        <String, List<String>>{
          '/sys/class/hwmon': <String>['/sys/class/hwmon/hwmon0'],
        },
      );

      final provider = LinuxCpuProvider(fileReader: files, clock: clock);
      final initial = await provider.sample();
      expect(initial.logicalCores, isNull);
      expect(initial.temperatureSensorLabel, 'ACPI thermal zone (acpitz)');

      // Now /proc/cpuinfo becomes readable with 2 cores and dual coretemp sensors appear.
      files.files['/proc/cpuinfo'] = 'processor\t: 0\nmodel name\t: Dual Xeon\n\nprocessor\t: 1\nmodel name\t: Dual Xeon\n';
      files.files['/sys/class/hwmon/hwmon1/name'] = 'coretemp\n';
      files.files['/sys/class/hwmon/hwmon1/temp1_input'] = '52000\n';
      files.files['/sys/class/hwmon/hwmon2/name'] = 'coretemp\n';
      files.files['/sys/class/hwmon/hwmon2/temp1_input'] = '64000\n';
      files.directories['/sys/class/hwmon'] = <String>[
        '/sys/class/hwmon/hwmon0',
        '/sys/class/hwmon/hwmon1',
        '/sys/class/hwmon/hwmon2',
      ];
      clock.advance(const Duration(seconds: 6));

      final refreshed = await provider.sample();
      expect(refreshed.logicalCores, 2);
      expect(refreshed.temperatureCelsius?.value, closeTo(64.0, 0.01));
      expect(refreshed.temperatureSensorLabel, contains('max of 2 packages'));
    });

    testWidgets(
      'PX-TEL-009 & PX-TEL-010: Honest footer/condition, available RAM/storage, and no silent mount substitution',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
        var statStep = 0;
        final files = FakeFileReader(<String, String>{
          '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
          '/proc/meminfo': 'MemTotal: 16777216 kB\nMemAvailable: 10485760 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n',
          '/etc/os-release': 'PRETTY_NAME="Test Linux"\n',
          '/proc/uptime': '100.0 0.0\n',
        });

        final hw = TelemetryProviderFactory.create(
          operatingSystemOverride: 'linux',
          clock: clock,
          fileReader: files,
          commandRunner: FakeCommandRunner((exe, args) async {
            return const CommandResult(
              exitCode: 0,
              stdout:
                  'Filesystem Type 1B-blocks Used Available Capacity Mounted on\n'
                  '/dev/sda2 ext4 107374182400 53687091200 42949672960 56% /\n',
              stderr: '',
            );
          }),
        );
        final coordinator = SamplingCoordinator(providers: hw, clock: clock);
        addTearDown(coordinator.dispose);

        // Two CPU samples for valid core; GPU & network unavailable.
        await coordinator.sampleCoreNow();
        statStep++;
        files.files['/proc/stat'] =
            'cpu  ${100 + statStep * 50} 0 100 ${800 + statStep * 50} 0 0 0 0 0 0\n';
        clock.advance(const Duration(seconds: 1));
        await coordinator.sampleCoreNow();
        await coordinator.sampleHardwareNow();
        await coordinator.sampleStorageNow();

        // Test with all services disabled and missing selected mount '/mnt/unplugged'.
        final settings = AppSettings.defaults.copyWith(
          enableOllama: false,
          enableHermes: false,
          enableTailscale: false,
          selectedStorageMounts: const <String>['/mnt/unplugged'],
        );
        coordinator.applySettings(settings);

        await tester.pumpWidget(
          MaterialApp(
            home: ReactorDashboardScreen(
              coordinator: coordinator,
              settings: settings,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // PX-TEL-009: footer reflects disabled monitors, condition reflects peripheral partial.
        expect(
          find.textContaining('optional service monitors disabled'),
          findsOneWidget,
        );
        expect(find.text('Core Live (Peripheral Partial)'), findsOneWidget);

        // PX-TEL-010: RAM shows AVAILABLE; vanished selected mount does NOT silently substitute '/'.
        expect(find.text('AVAILABLE'), findsOneWidget);
        expect(find.text('10.00 GiB'), findsOneWidget);
        expect(find.textContaining('not currently mounted'), findsOneWidget);
        expect(find.byType(ReactorStorageRow), findsNothing);

        // When selected mounts cleared (auto), reserved-space volume exposes Avail bytes!
        await tester.pumpWidget(
          MaterialApp(
            home: ReactorDashboardScreen(
              coordinator: coordinator,
              settings: settings.copyWith(
                selectedStorageMounts: const <String>[],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Avail 40.00 GiB'), findsOneWidget);
      },
    );
  });
}

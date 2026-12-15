import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/core/models/service_models.dart';
import 'package:pulse_x/core/providers/io_abstractions.dart';
import 'package:pulse_x/core/providers/service_providers.dart';
import 'package:pulse_x/core/providers/telemetry_provider_factory.dart';
import 'package:pulse_x/core/sampling/sampling_coordinator.dart';
import 'package:pulse_x/core/settings/app_settings.dart';
import 'package:pulse_x/core/settings/settings_controller.dart';
import 'package:pulse_x/core/settings/settings_store.dart';
import 'package:pulse_x/windowing/autostart_adapter.dart';
import 'package:pulse_x/windowing/window_adapter.dart';

import '../helpers/fakes.dart';

void main() {
  group(
    'T09: Settings validation, persistence, corruption recovery, and reset',
    () {
      test('clamps out-of-range and non-finite values safely', () {
        final raw = const AppSettings(
          uiScale: 9.9,
          glowIntensity: -2.0,
          coreIntervalSec: 0,
          gpuIntervalSec: 999,
          tempIntervalSec: 0,
          storageIntervalSec: 1,
          serviceIntervalSec: 500,
          historyDurationSec: 5,
          savedFullWidth: 100,
          savedCompactHeight: 50,
        ).validated();

        expect(raw.uiScale, 1.50);
        expect(raw.glowIntensity, 0.0);
        expect(raw.coreIntervalSec, 1);
        expect(raw.gpuIntervalSec, 30);
        expect(raw.tempIntervalSec, 1);
        expect(raw.storageIntervalSec, 5);
        expect(raw.serviceIntervalSec, 120);
        expect(raw.historyDurationSec, 15);
        expect(raw.savedFullWidth, 640.0);
        expect(raw.savedCompactHeight, 180.0);
      });

      test(
        'persists, reloads, recovers from corrupted JSON, and resets cleanly',
        () async {
          final tmpDir = await Directory.systemTemp.createTemp(
            'pulse_x_settings_',
          );
          addTearDown(() async {
            if (await tmpDir.exists()) {
              await tmpDir.delete(recursive: true);
            }
          });

          final filePath = '${tmpDir.path}/settings.json';
          final store = FileSettingsStore(filePathOverride: filePath);

          // Missing file returns defaults without error
          final initial = await store.load();
          expect(initial.recoveredFromCorruption, isFalse);
          expect(initial.settings.coreIntervalSec, 1);
          expect(initial.settings.launchAtLogin, isFalse);

          // Save modified preferences and verify reload
          final controller = SettingsController(store: store);
          addTearDown(controller.dispose);
          await controller.update(
            AppSettings.defaults.copyWith(
              startInCompactMode: true,
              uiScale: 1.25,
              glowIntensity: 0.4,
              coreIntervalSec: 3,
              historyDurationSec: 120,
              enableHermes: false,
              includeEfiPartitions: true,
            ),
          );

          final reloaded = await store.load();
          expect(reloaded.recoveredFromCorruption, isFalse);
          expect(reloaded.settings.startInCompactMode, isTrue);
          expect(reloaded.settings.uiScale, closeTo(1.25, 0.001));
          expect(reloaded.settings.glowIntensity, closeTo(0.4, 0.001));
          expect(reloaded.settings.coreIntervalSec, 3);
          expect(reloaded.settings.historyDurationSec, 120);
          expect(reloaded.settings.enableHermes, isFalse);
          expect(reloaded.settings.includeEfiPartitions, isTrue);

          // Corrupt the JSON file -> recovers safely to defaults
          await File(filePath).writeAsString('{broken json!!!');
          final corrupted = await store.load();
          expect(corrupted.recoveredFromCorruption, isTrue);
          expect(
            corrupted.settings.coreIntervalSec,
            AppSettings.defaults.coreIntervalSec,
          );

          // Non-object JSON also recovers safely
          await File(filePath).writeAsString('[1, 2, 3]');
          final nonMap = await store.load();
          expect(nonMap.recoveredFromCorruption, isTrue);

          // Reset overwrites with clean defaults
          await controller.resetAll();
          final afterReset = await store.load();
          expect(afterReset.recoveredFromCorruption, isFalse);
          expect(afterReset.settings.startInCompactMode, isFalse);
          expect(afterReset.settings.enableHermes, isTrue);
        },
      );

      test('LinuxXdgAutostartAdapter creates and removes user desktop file only when toggled', () async {
        final tmpDir = await Directory.systemTemp.createTemp(
          'pulse_x_autostart_',
        );
        addTearDown(() async {
          if (await tmpDir.exists()) {
            await tmpDir.delete(recursive: true);
          }
        });

        final desktopPath = '${tmpDir.path}/pulse-x.desktop';
        final adapter = LinuxXdgAutostartAdapter(
          desktopFilePathOverride: desktopPath,
          executablePathOverride: '/opt/pulse_x/pulse_x',
        );

        expect(adapter.isSupported, isTrue);
        expect(await adapter.isEnabled(), isFalse);

        expect(await adapter.setEnabled(true), isTrue);
        expect(await adapter.isEnabled(), isTrue);
        final contents = await File(desktopPath).readAsString();
        expect(contents, contains('Exec=/opt/pulse_x/pulse_x'));
        expect(contents, contains('X-GNOME-Autostart-enabled=true'));

        expect(await adapter.setEnabled(false), isTrue);
        expect(await adapter.isEnabled(), isFalse);
        expect(await File(desktopPath).exists(), isFalse);
      });

      test('disabling services in live settings stops polling and preserves hardware history', () async {
        final clock = FakeClock(DateTime.utc(2026, 12, 12, 17, 0, 0));
        var ollamaPolls = 0;
        var hermesPolls = 0;
        var tailscalePolls = 0;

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

        final services = ServiceProviderSet(
          ollama: _CountingOllama(() {
            ollamaPolls++;
            return OllamaStatusSample(
              state: ServiceState.running,
              installedModels: const <OllamaInstalledModel>[],
              loadedModels: const <OllamaLoadedModel>[],
              source: 'test',
              observedAt: clock.now(),
            );
          }),
          hermes: _CountingHermes(() {
            hermesPolls++;
            return HermesStatusSample(
              state: ServiceState.stopped,
              source: 'test',
              observedAt: clock.now(),
            );
          }),
          tailscale: _CountingTailscale(() {
            tailscalePolls++;
            return TailscaleStatusSample(
              state: ServiceState.connected,
              daemonAvailable: true,
              source: 'test',
              observedAt: clock.now(),
            );
          }),
        );

        final coordinator = SamplingCoordinator(
          providers: hw,
          services: services,
          clock: clock,
        );
        addTearDown(coordinator.dispose);

        // Collect core + service samples
        await coordinator.sampleCoreNow();
        await coordinator.sampleCoreNow();
        await coordinator.sampleServicesNow(force: true);
        expect(coordinator.snapshot.value.memoryHistory.length, 2);
        expect(ollamaPolls, 1);
        expect(hermesPolls, 1);
        expect(tailscalePolls, 1);

        // Disable Ollama and Tailscale while active
        coordinator.applySettings(
          AppSettings.defaults.copyWith(
            enableOllama: false,
            enableTailscale: false,
            historyDurationSec: 120,
          ),
        );

        // History preserved on settings change!
        expect(coordinator.snapshot.value.memoryHistory.length, 2);
        expect(
          coordinator.snapshot.value.neural.ollama.diagnostic,
          'Disabled in preferences',
        );
        expect(
          coordinator.snapshot.value.neural.tailscale.diagnostic,
          'Disabled in preferences',
        );

        // Subsequent service polls skip disabled services completely
        await coordinator.sampleServicesNow(force: true);
        expect(ollamaPolls, 1);
        expect(tailscalePolls, 1);
        expect(hermesPolls, 2);
      });

      test(
        'FakeWindowAdapter enforces unsupported Wayland capabilities honestly',
        () async {
          final waylandCaps = const WindowCapabilities(
            platformName: 'linux',
            sessionType: 'wayland',
            canResize: true,
            canCustomChrome: true,
            canPosition: false,
            canAlwaysOnTop: false,
            canTransparency: false,
            canSystemTray: false,
            canAutoStart: true,
            positionReason: 'Restricted by GNOME Wayland compositor',
            alwaysOnTopReason: 'Restricted by GNOME Wayland compositor',
          );
          final adapter = FakeWindowAdapter(capabilities: waylandCaps);
          expect(await adapter.setAlwaysOnTop(true), isFalse);
          expect(await adapter.setPosition(100, 100), isFalse);
          expect(await adapter.setDecorated(false), isTrue);
          expect(adapter.decorated, isFalse);
        },
      );
    },
  );
}

class _CountingOllama implements OllamaServiceProvider {
  _CountingOllama(this._fn);
  final OllamaStatusSample Function() _fn;
  @override
  Future<OllamaStatusSample> sample({bool Function()? isCancelled}) async =>
      _fn();
  @override
  void dispose() {}
}

class _CountingHermes implements HermesServiceProvider {
  _CountingHermes(this._fn);
  final HermesStatusSample Function() _fn;
  @override
  Future<HermesStatusSample> sample({bool Function()? isCancelled}) async =>
      _fn();
  @override
  void dispose() {}
}

class _CountingTailscale implements TailscaleServiceProvider {
  _CountingTailscale(this._fn);
  final TailscaleStatusSample Function() _fn;
  @override
  Future<TailscaleStatusSample> sample({bool Function()? isCancelled}) async =>
      _fn();
  @override
  void dispose() {}
}

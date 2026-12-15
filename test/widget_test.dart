import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/app/pulse_x_app.dart';
import 'package:pulse_x/core/app_info.dart';
import 'package:pulse_x/core/models/service_models.dart';
import 'package:pulse_x/core/providers/io_abstractions.dart';
import 'package:pulse_x/core/providers/service_providers.dart';
import 'package:pulse_x/core/providers/telemetry_provider_factory.dart';
import 'package:pulse_x/core/sampling/sampling_coordinator.dart';
import 'package:pulse_x/core/settings/app_settings.dart';
import 'package:pulse_x/core/settings/settings_controller.dart';
import 'package:pulse_x/core/settings/settings_store.dart';
import 'package:pulse_x/ui/components/neural_subsystem_panel.dart';
import 'package:pulse_x/ui/components/reactor_emblem.dart';
import 'package:pulse_x/ui/components/reactor_wordmark.dart';
import 'package:pulse_x/ui/components/slanted_segmented_meter.dart';
import 'package:pulse_x/ui/components/telemetry_history_graph.dart';
import 'package:pulse_x/ui/screens/compact_dashboard_screen.dart';
import 'package:pulse_x/ui/screens/preferences_screen.dart';
import 'package:pulse_x/ui/screens/reactor_dashboard_screen.dart';
import 'package:pulse_x/windowing/autostart_adapter.dart';
import 'package:pulse_x/windowing/window_adapter.dart';

import 'helpers/fakes.dart';

void main() {
  group('T10: M2 Reactor Green dashboard widget tests', () {
    testWidgets(
      'renders Reactor Green components, live telemetry, and honest deferred panels',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final clock = FakeClock(DateTime(2026, 12, 12, 12, 0, 0));
        var statPoll = 0;
        final files = FakeFileReader(<String, String>{
          '/proc/cpuinfo': 'processor\t: 0\nmodel name\t: Fixture Ryzen 6C\n',
          '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
          '/proc/meminfo': '''
MemTotal:       16777216 kB
MemAvailable:    8388608 kB
SwapTotal:             0 kB
SwapFree:              0 kB
''',
          '/etc/os-release': 'PRETTY_NAME="Fixture Linux 1.0"\n',
          '/proc/sys/kernel/osrelease': '7.0.0-fixture\n',
          '/proc/sys/kernel/hostname': 'fixture-host\n',
          '/proc/uptime': '3665.0 0.0\n',
        });

        final providers = TelemetryProviderFactory.create(
          operatingSystemOverride: 'linux',
          clock: clock,
          fileReader: _SteppingStatFileReader(
            files,
            onStatRead: () {
              statPoll++;
              if (statPoll >= 2) {
                return 'cpu  150 0 150 900 0 0 0 0 0 0\n';
              }
              return 'cpu  100 0 100 800 0 0 0 0 0 0\n';
            },
          ),
          commandRunner: FakeCommandRunner((_, _) async {
            return const CommandResult(
              exitCode: 0,
              stdout:
                  'Filesystem Type 1B-blocks Used Available Capacity Mounted on\n'
                  '/dev/sda2 ext4 107374182400 53687091200 53687091200 50% /\n',
              stderr: '',
            );
          }),
        );

        final coordinator = SamplingCoordinator(
          providers: providers,
          clock: clock,
          coreInterval: const Duration(hours: 1),
          storageInterval: const Duration(hours: 1),
        );
        addTearDown(coordinator.dispose);

        await tester.pumpWidget(
          PulseXApp(
            coordinator: coordinator,
            settingsStore: MemorySettingsStore(),
          ),
        );
        await tester.pumpAndSettle();

        // Custom Reactor Green components present
        expect(find.byType(ReactorEmblem), findsOneWidget);
        expect(find.byType(ReactorWordmark), findsOneWidget);
        expect(find.byType(SlantedSegmentedMeter), findsNWidgets(3));
        expect(find.byType(TelemetryHistoryGraph), findsNWidgets(3));

        // First sample: CPU is warming up (never fake 0%), RAM/storage/system live.
        expect(find.text('PROCESSOR'), findsOneWidget);
        expect(find.text('PHYSICAL MEMORY'), findsOneWidget);
        expect(find.text('GRAPHICS CORE'), findsOneWidget);
        expect(find.text('MASS STORAGE'), findsOneWidget);
        expect(find.text('NETWORK ACTIVITY'), findsOneWidget);
        expect(find.text('EFI: OFF'), findsOneWidget);
        expect(find.text('WARMING UP'), findsWidgets);
        expect(find.text('50.0%'), findsWidgets);
        expect(find.textContaining('Fixture Linux 1.0'), findsOneWidget);
        expect(find.textContaining('Disabled (0 B)'), findsOneWidget);
        expect(find.text('SYSTEM ROOT'), findsOneWidget);

        // Live Neural Subsystem panel replaces deferred placeholder
        expect(find.byType(NeuralSubsystemPanel), findsOneWidget);
        expect(find.text('NEURAL SUBSYSTEM'), findsOneWidget);
        expect(find.text('DEFERRED M4'), findsNothing);

        // Second sample produces real CPU delta (50.0%) and transitions header to ONLINE.
        await coordinator.sampleCoreNow();
        await tester.pumpAndSettle();
        expect(find.text('ONLINE'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'NeuralSubsystemPanel handles ultra-long model names, multiple loaded models, and details toggle without overflow',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(520, 860);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final clock = FakeClock(DateTime.utc(2026, 12, 12, 16, 0, 0));
        final providers = TelemetryProviderFactory.create(
          operatingSystemOverride: 'linux',
          clock: clock,
          fileReader: FakeFileReader(<String, String>{
            '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
            '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n',
            '/etc/os-release': 'PRETTY_NAME="Fixture Linux"\n',
            '/proc/uptime': '500.0 0.0\n',
          }),
          commandRunner: FakeCommandRunner(
            (_, _) async =>
                const CommandResult(exitCode: 0, stdout: '', stderr: ''),
          ),
        );

        final services = ServiceProviderSet(
          ollama: _StaticOllamaProvider(
            OllamaStatusSample(
              state: ServiceState.running,
              version: '0.40.22',
              installedModels: const <OllamaInstalledModel>[
                OllamaInstalledModel(
                  name: 'very-long-organization-namespace/extremely-long-quantized-model-identifier-v3.5-instruct:q4_k_m-experimental',
                  parameterSize: '32B',
                  quantization: 'Q4_K_M',
                  contextLength: 65536,
                ),
              ],
              loadedModels: <OllamaLoadedModel>[
                OllamaLoadedModel(
                  name: 'very-long-organization-namespace/extremely-long-quantized-model-identifier-v3.5-instruct:q4_k_m-experimental',
                  parameterSize: '32B',
                  quantization: 'Q4_K_M',
                  memoryBytes: 18000000000,
                  vramBytes: 12000000000,
                  contextLength: 65536,
                  expiresAt: clock.now().add(const Duration(minutes: 4)),
                ),
                OllamaLoadedModel(
                  name: 'second-resident-embedding-model-with-long-suffix:fp16',
                  parameterSize: '568M',
                  quantization: 'F16',
                  memoryBytes: 1200000000,
                  vramBytes: 1200000000,
                  contextLength: 8192,
                  expiresAt: clock.now().add(const Duration(minutes: 9)),
                ),
              ],
              source: 'http://127.0.0.1:11434',
              observedAt: clock.now(),
            ),
          ),
          hermes: _StaticHermesProvider(
            HermesStatusSample(
              state: ServiceState.stopped,
              version: 'v1.0.2',
              backend: 'systemd',
              serviceInstalled: true,
              serviceEnabled: true,
              source: 'hermes gateway status',
              observedAt: clock.now(),
              diagnostic: 'Gateway service stopped',
            ),
          ),
          tailscale: _StaticTailscaleProvider(
            TailscaleStatusSample(
              state: ServiceState.connected,
              daemonAvailable: true,
              backendState: 'Running',
              version: '1.106.4',
              localDeviceOs: 'linux',
              source: 'tailscale status --json',
              observedAt: clock.now(),
            ),
          ),
        );

        final coordinator = SamplingCoordinator(
          providers: providers,
          services: services,
          clock: clock,
          coreInterval: const Duration(hours: 1),
          hardwareInterval: const Duration(hours: 1),
          storageInterval: const Duration(hours: 1),
          serviceInterval: const Duration(hours: 1),
        );
        addTearDown(coordinator.dispose);

        await tester.pumpWidget(
          PulseXApp(
            coordinator: coordinator,
            settingsStore: MemorySettingsStore(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('ONLINE'), findsOneWidget);
        expect(find.text('STOPPED'), findsOneWidget);
        expect(find.text('CONNECTED'), findsOneWidget);
        expect(find.text('LOADED'), findsNWidgets(2));
        expect(find.textContaining('IPs hidden'), findsOneWidget);

        // Scroll to and expand DETAILS drawer, verifying no overflow
        await tester.ensureVisible(find.text('DETAILS'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('DETAILS'));
        await tester.pumpAndSettle();
        expect(find.text('HIDE'), findsOneWidget);
        expect(
          find.textContaining('residency ≠ active generation'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'displays explicit UNSUPPORTED state on narrow viewport and 1.5x text scale without overflow',
      (WidgetTester tester) async {
        final clock = FakeClock(DateTime(2026, 12, 12, 12, 0, 0));
        final providers = TelemetryProviderFactory.create(
          operatingSystemOverride: 'windows',
          clock: clock,
        );
        final coordinator = SamplingCoordinator(
          providers: providers,
          clock: clock,
        );
        addTearDown(coordinator.dispose);

        tester.view.physicalSize = const Size(520, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: PulseXApp(
              coordinator: coordinator,
              settingsStore: MemorySettingsStore(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('UNSUPPORTED'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'switches between Full, Compact (2.png), and Preferences preserving telemetry history and honoring Wayland capabilities',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 790);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final clock = FakeClock(DateTime.utc(2026, 12, 12, 17, 0, 0));
        final files = FakeFileReader(<String, String>{
          '/proc/cpuinfo': 'processor\t: 0\nmodel name\t: Fixture Ryzen 6C\n',
          '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
          '/proc/meminfo': 'MemTotal: 16777216 kB\nMemAvailable: 8388608 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n',
          '/etc/os-release': 'PRETTY_NAME="Fixture Linux"\n',
          '/proc/uptime': '3665.0 0.0\n',
        });

        final providers = TelemetryProviderFactory.create(
          operatingSystemOverride: 'linux',
          clock: clock,
          fileReader: files,
          commandRunner: FakeCommandRunner(
            (_, _) async => const CommandResult(
              exitCode: 0,
              stdout:
                  'Filesystem Type 1B-blocks Used Available Capacity Mounted on\n'
                  '/dev/sda2 ext4 100000 50000 50000 50% /\n',
              stderr: '',
            ),
          ),
        );

        final coordinator = SamplingCoordinator(
          providers: providers,
          clock: clock,
          coreInterval: const Duration(hours: 1),
          hardwareInterval: const Duration(hours: 1),
          storageInterval: const Duration(hours: 1),
        );
        addTearDown(coordinator.dispose);

        final settingsController = SettingsController(
          store: MemorySettingsStore(AppSettings.defaults),
        );
        addTearDown(settingsController.dispose);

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
            positionReason: 'Restricted by GNOME Wayland compositor',
            alwaysOnTopReason: 'Restricted by GNOME Wayland compositor',
            systemTrayReason: 'GNOME 46 Wayland has no native tray',
          ),
        );

        await tester.pumpWidget(
          PulseXApp(
            coordinator: coordinator,
            settingsController: settingsController,
            windowAdapter: windowAdapter,
            autostartAdapter: const UnsupportedAutostartAdapter(
              platformName: 'test',
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Accumulate history in Full mode
        await coordinator.sampleCoreNow();
        await tester.pumpAndSettle();
        final firstObservedAt =
            coordinator.snapshot.value.memoryHistory.first.observedAt;
        final historyCountBefore =
            coordinator.snapshot.value.memoryHistory.length;
        expect(historyCountBefore, greaterThanOrEqualTo(2));
        expect(find.byType(ReactorDashboardScreen), findsOneWidget);

        // Switch to Compact mode -> history preserved & window resized
        await tester.tap(find.text('COMPACT'));
        await tester.pumpAndSettle();
        expect(find.byType(CompactDashboardScreen), findsOneWidget);
        expect(find.textContaining('(COMPACT)'), findsOneWidget);
        expect(
          coordinator.snapshot.value.memoryHistory.length,
          greaterThanOrEqualTo(historyCountBefore),
        );
        expect(
          coordinator.snapshot.value.memoryHistory.first.observedAt,
          firstObservedAt,
        );
        expect(windowAdapter.sizeChanges, isNotEmpty);

        // Render compact mode at actual 980x250 windowshade geometry without overflow
        tester.view.physicalSize = const Size(980, 250);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Open Preferences from Compact mode
        tester.view.physicalSize = const Size(1080, 790);
        await tester.pumpAndSettle();
        await tester.tap(find.text('PREFS'));
        await tester.pumpAndSettle();
        expect(find.byType(PreferencesScreen), findsOneWidget);

        // Visit Desktop tab -> Wayland unsupported capabilities clearly reported
        await tester.tap(find.text('DESKTOP'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Restricted by GNOME Wayland'),
          findsWidgets,
        );

        // Visit About tab -> authoritative version shown
        await tester.tap(find.text('ABOUT'));
        await tester.pumpAndSettle();
        expect(find.text(AppInfo.displayVersion), findsOneWidget);

        // Return to Compact, then expand back to Full -> history still intact
        await tester.tap(find.text('← BACK TO MONITOR'));
        await tester.pumpAndSettle();
        expect(find.byType(CompactDashboardScreen), findsOneWidget);

        await tester.tap(find.text('FULL'));
        await tester.pumpAndSettle();
        expect(find.byType(ReactorDashboardScreen), findsOneWidget);
        expect(
          coordinator.snapshot.value.memoryHistory.length,
          greaterThanOrEqualTo(historyCountBefore),
        );
        expect(
          coordinator.snapshot.value.memoryHistory.first.observedAt,
          firstObservedAt,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}

class _SteppingStatFileReader implements FileReader {
  _SteppingStatFileReader(this._delegate, {required this.onStatRead});
  final FakeFileReader _delegate;
  final String Function() onStatRead;

  @override
  Future<String?> readAsStringIfExists(String path) async {
    if (path == '/proc/stat') {
      return onStatRead();
    }
    return _delegate.readAsStringIfExists(path);
  }

  @override
  Future<List<String>> listDirectory(String path) =>
      _delegate.listDirectory(path);

  @override
  Future<String?> resolveSymbolicLink(String path) =>
      _delegate.resolveSymbolicLink(path);
}

class _StaticOllamaProvider implements OllamaServiceProvider {
  _StaticOllamaProvider(this._sample);
  final OllamaStatusSample _sample;

  @override
  Future<OllamaStatusSample> sample({bool Function()? isCancelled}) async =>
      _sample;

  @override
  void dispose() {}
}

class _StaticHermesProvider implements HermesServiceProvider {
  _StaticHermesProvider(this._sample);
  final HermesStatusSample _sample;

  @override
  Future<HermesStatusSample> sample({bool Function()? isCancelled}) async =>
      _sample;

  @override
  void dispose() {}
}

class _StaticTailscaleProvider implements TailscaleServiceProvider {
  _StaticTailscaleProvider(this._sample);
  final TailscaleStatusSample _sample;

  @override
  Future<TailscaleStatusSample> sample({bool Function()? isCancelled}) async =>
      _sample;

  @override
  void dispose() {}
}

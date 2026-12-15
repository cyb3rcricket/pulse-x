import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pulse_x/app/pulse_x_app.dart';
import 'package:pulse_x/core/models/service_models.dart';
import 'package:pulse_x/core/providers/io_abstractions.dart';
import 'package:pulse_x/core/providers/safe_file_ops.dart';
import 'package:pulse_x/core/providers/service_providers.dart';
import 'package:pulse_x/core/providers/telemetry_provider_factory.dart';
import 'package:pulse_x/core/sampling/sampling_coordinator.dart';
import 'package:pulse_x/core/settings/app_settings.dart';
import 'package:pulse_x/core/settings/settings_controller.dart';
import 'package:pulse_x/core/settings/settings_store.dart';
import 'package:pulse_x/integrations/hermes/hermes_provider.dart';
import 'package:pulse_x/integrations/ollama/ollama_provider.dart';
import 'package:pulse_x/ui/screens/preferences_screen.dart';
import 'package:pulse_x/windowing/autostart_adapter.dart';
import 'package:pulse_x/windowing/window_adapter.dart';

import '../helpers/fakes.dart';

void main() {
  group('PX-REL-001: Concurrent settings saves and failure recovery', () {
    test('30 concurrent FileSettingsStore.save calls all succeed without collision', () async {
      final tmpDir = await Directory.systemTemp.createTemp('pulse_x_rel001_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final filePath = '${tmpDir.path}/settings.json';
      final store = FileSettingsStore(filePathOverride: filePath);

      final futures = <Future<void>>[
        for (var i = 1; i <= 30; i++)
          store.save(AppSettings.defaults.copyWith(coreIntervalSec: i)),
      ];

      await Future.wait<void>(futures);
      final loaded = await store.load();
      expect(loaded.recoveredFromCorruption, isFalse);
      expect(loaded.settings.coreIntervalSec, inInclusiveRange(1, 30));
    });

    test('SettingsController coalesces overlapping saves and reverts on write failure', () async {
      final delayedStore = _ControllableSettingsStore();
      final controller = SettingsController(store: delayedStore);
      addTearDown(controller.dispose);

      // Kick off first save that blocks on a completer.
      final firstGate = Completer<void>();
      delayedStore.nextSaveGate = firstGate;
      final f1 = controller.update(
        AppSettings.defaults.copyWith(coreIntervalSec: 5, enableOllama: false),
      );
      // Queue a second save while first is in flight.
      final f2 = controller.update(
        AppSettings.defaults.copyWith(coreIntervalSec: 12, enableOllama: false),
      );
      firstGate.complete();
      await Future.wait<void>(<Future<void>>[f1, f2]);

      expect(delayedStore.stored.coreIntervalSec, 12);
      expect(delayedStore.stored.enableOllama, isFalse);
      expect(controller.value.coreIntervalSec, 12);

      // Simulate storage failure (e.g. read-only filesystem): retains last durable state.
      delayedStore.failNextSave = true;
      await controller.update(controller.value.copyWith(coreIntervalSec: 25));
      expect(controller.value.coreIntervalSec, 12);
      expect(delayedStore.stored.coreIntervalSec, 12);
    });
  });

  group('PX-SEC-008: Exclusive temp files and autostart entry ownership', () {
    test(
      'FileSettingsStore does not follow pre-existing .tmp dangling symlink',
      () async {
        final tmpDir = await Directory.systemTemp.createTemp('pulse_x_sec008_');
        addTearDown(() async {
          if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
        });

        final settingsPath = '${tmpDir.path}/settings.json';
        final victimPath = '${tmpDir.path}/victim.txt';
        await Link('$settingsPath.tmp').create(victimPath);

        final store = FileSettingsStore(filePathOverride: settingsPath);
        await store.save(AppSettings.defaults.copyWith(coreIntervalSec: 7));

        expect(
          await File(victimPath).exists(),
          isFalse,
          reason: 'Must never write through predictable .tmp symlink',
        );
        // Must refuse relative config directories.
        final relativeStore = FileSettingsStore(
          environmentOverride: const <String, String>{
            'XDG_CONFIG_HOME': 'relative/path',
            'HOME': 'relative_home',
          },
        );
        expect(
          () => relativeStore.resolvePath(),
          throwsA(isA<FileSystemException>()),
        );

        // Check restrictive permissions on Linux (0600 on settings file).
        if (Platform.isLinux) {
          final stat = await File(settingsPath).stat();
          expect(stat.mode & 0x1FF, 0x180);
        }
      },
    );

    test('LinuxXdgAutostartAdapter refuses to delete or overwrite foreign desktop entry or follow .tmp symlink', () async {
      final tmpDir = await Directory.systemTemp.createTemp('pulse_x_auto008_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final desktopPath = '${tmpDir.path}/pulse-x.desktop';
      final victimPath = '${tmpDir.path}/victim.txt';
      await Link('$desktopPath.tmp').create(victimPath);

      // Foreign desktop entry without Pulse X ownership marker.
      const foreignContent =
          '[Desktop Entry]\nType=Application\nName=Custom User Script\nExec=/usr/local/bin/custom\n';
      await File(desktopPath).writeAsString(foreignContent);

      final adapter = LinuxXdgAutostartAdapter(
        desktopFilePathOverride: desktopPath,
        executablePathOverride: '/opt/pulse-x/pulse_x',
      );

      // Must refuse to delete foreign entry.
      expect(await adapter.setEnabled(false), isFalse);
      expect(await File(desktopPath).readAsString(), foreignContent);

      // Must refuse to overwrite foreign entry.
      expect(await adapter.setEnabled(true), isFalse);
      expect(await File(desktopPath).readAsString(), foreignContent);
      expect(await File(victimPath).exists(), isFalse);
    });

    test('preserves pre-existing 0755 config dir and symlink target permissions while applying 0700 to newly created dir and 0600 to file', () async {
      if (!Platform.isLinux) return;
      final tmpRoot = await Directory.systemTemp.createTemp('pulse_x_perm_');
      addTearDown(() async {
        if (await tmpRoot.exists()) await tmpRoot.delete(recursive: true);
      });

      // 1. Pre-existing 0755 PULSE_X_CONFIG_DIR must retain 0755 after save.
      final existingDir = Directory('${tmpRoot.path}/existing_cfg');
      await existingDir.create();
      await Process.run('/bin/chmod', <String>['0755', existingDir.path]);
      expect((await existingDir.stat()).mode & 0x1FF, 0x1ED);

      final existingStore = FileSettingsStore(
        environmentOverride: <String, String>{
          'PULSE_X_CONFIG_DIR': existingDir.path,
        },
      );
      await existingStore.save(
        AppSettings.defaults.copyWith(coreIntervalSec: 4),
      );

      expect(
        (await existingDir.stat()).mode & 0x1FF,
        0x1ED,
        reason: 'Must not chmod pre-existing caller-owned config directory',
      );
      expect(
        (await File('${existingDir.path}/settings.json').stat()).mode & 0x1FF,
        0x180,
        reason: 'Newly created settings.json must receive 0600',
      );

      // 2. Newly created private config directory must receive 0700.
      final newDirPath = '${tmpRoot.path}/new_private_cfg';
      final newStore = FileSettingsStore(
        environmentOverride: <String, String>{'PULSE_X_CONFIG_DIR': newDirPath},
      );
      await newStore.save(AppSettings.defaults.copyWith(coreIntervalSec: 6));

      expect(
        (await Directory(newDirPath).stat()).mode & 0x1FF,
        0x1C0,
        reason: 'Newly created config directory must receive 0700',
      );
      expect(
        (await File('$newDirPath/settings.json').stat()).mode & 0x1FF,
        0x180,
      );

      // 3. Symlinked config directory must NOT mutate target permissions.
      final linkTarget = Directory('${tmpRoot.path}/symlink_target');
      await linkTarget.create();
      await Process.run('/bin/chmod', <String>['0755', linkTarget.path]);
      final linkDirPath = '${tmpRoot.path}/symlink_cfg';
      await Link(linkDirPath).create(linkTarget.path);

      final linkStore = FileSettingsStore(
        environmentOverride: <String, String>{
          'PULSE_X_CONFIG_DIR': linkDirPath,
        },
      );
      await linkStore.save(AppSettings.defaults.copyWith(coreIntervalSec: 8));

      expect(
        (await linkTarget.stat()).mode & 0x1FF,
        0x1ED,
        reason: 'Must not chmod target of symlinked config directory',
      );
      expect(
        (await File('${linkTarget.path}/settings.json').stat()).mode & 0x1FF,
        0x180,
      );
    });

    test('fails cleanly and removes temp file when applying restrictive POSIX permissions fails', () async {
      if (!Platform.isLinux) return;
      final tmpRoot = await Directory.systemTemp.createTemp('pulse_x_chmfail_');
      addTearDown(() async {
        if (await tmpRoot.exists()) await tmpRoot.delete(recursive: true);
      });

      final targetPath = '${tmpRoot.path}/settings.json';
      await expectLater(
        writeTextFileAtomicallyExclusive(
          targetPath: targetPath,
          content: '{"schemaVersion":1}\n',
          restrictDirPermissions: false,
          restrictFilePermissions: true,
          posixChmodOverride: (_, _) => false,
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await File(targetPath).exists(), isFalse);
      final leftover = await tmpRoot.list().toList();
      expect(
        leftover,
        isEmpty,
        reason: 'Failed chmod must clean up temporary file',
      );
    });
  });

  group('PX-SEC-002: Persisted opt-outs enforced on cold start and mid-poll disable', () {
    test('corrupted settings fail conservatively with optional integrations disabled', () async {
      final tmpDir = await Directory.systemTemp.createTemp('pulse_x_corrupt_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final filePath = '${tmpDir.path}/settings.json';
      await File(filePath).writeAsString('{corrupt');
      final store = FileSettingsStore(filePathOverride: filePath);
      final res = await store.load();

      expect(res.recoveredFromCorruption, isTrue);
      expect(res.settings.enableOllama, isFalse);
      expect(res.settings.enableHermes, isFalse);
      expect(res.settings.enableTailscale, isFalse);
    });

    test('malformed non-boolean integration fields fail closed with recoveredFromCorruption', () async {
      final tmpDir = await Directory.systemTemp.createTemp('pulse_x_malform_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final filePath = '${tmpDir.path}/settings.json';
      await File(filePath).writeAsString(
        '{"schemaVersion":1,"enableOllama":"false","enableHermes":0,"enableTailscale":null}',
      );
      final store = FileSettingsStore(filePathOverride: filePath);
      final res = await store.load();

      expect(res.recoveredFromCorruption, isTrue);
      expect(res.settings.enableOllama, isFalse);
      expect(res.settings.enableHermes, isFalse);
      expect(res.settings.enableTailscale, isFalse);

      // Partial malformed: only enableOllama is malformed; valid booleans are preserved.
      await File(filePath).writeAsString(
        '{"schemaVersion":1,"enableOllama":"no","enableHermes":true,"enableTailscale":false}',
      );
      final partial = await store.load();
      expect(partial.recoveredFromCorruption, isTrue);
      expect(partial.settings.enableOllama, isFalse);
      expect(partial.settings.enableHermes, isTrue);
      expect(partial.settings.enableTailscale, isFalse);

      // Invalid schemaVersion also fails closed.
      await File(filePath).writeAsString(
        '{"schemaVersion":"invalid","enableOllama":true,"enableHermes":true,"enableTailscale":true}',
      );
      final badSchema = await store.load();
      expect(badSchema.recoveredFromCorruption, isTrue);
      expect(badSchema.settings.enableOllama, isFalse);
      expect(badSchema.settings.enableHermes, isFalse);
      expect(badSchema.settings.enableTailscale, isFalse);
    });

    test('inaccessible settings file fails closed with zero integration calls on cold start', () async {
      if (!Platform.isLinux) return;
      final tmpDir = await Directory.systemTemp.createTemp('pulse_x_inacc_');
      final filePath = '${tmpDir.path}/settings.json';
      await File(filePath)
          .writeAsString('{"schemaVersion":1,"enableOllama":false}');
      await Process.run('/bin/chmod', <String>['0000', filePath]);
      addTearDown(() async {
        await Process.run('/bin/chmod', <String>['0600', filePath]);
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final store = FileSettingsStore(filePathOverride: filePath);
      final res = await store.load();
      expect(res.recoveredFromCorruption, isTrue);
      expect(res.settings.enableOllama, isFalse);
      expect(res.settings.enableHermes, isFalse);
      expect(res.settings.enableTailscale, isFalse);

      // Verify coordinator initialized with loaded settings makes zero service calls.
      var ollamaCalls = 0;
      var hermesCalls = 0;
      var tailscaleCalls = 0;
      final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
      final hw = TelemetryProviderFactory.create(
        operatingSystemOverride: 'linux',
        clock: clock,
        fileReader: FakeFileReader(),
        commandRunner: FakeCommandRunner(
          (_, _) async =>
              const CommandResult(exitCode: 0, stdout: '', stderr: ''),
        ),
      );
      final coordinator = SamplingCoordinator(
        providers: hw,
        services: ServiceProviderSet(
          ollama: _CountingOllamaProvider(() async {
            ollamaCalls++;
            return OllamaStatusSample.initial(clock.now());
          }),
          hermes: _CountingHermesProvider(() async {
            hermesCalls++;
            return HermesStatusSample.initial(clock.now());
          }),
          tailscale: _FutureTailscaleProvider(() async {
            tailscaleCalls++;
            return TailscaleStatusSample.initial(clock.now());
          }),
        ),
        clock: clock,
      );
      addTearDown(coordinator.dispose);

      final controller = SettingsController(store: store);
      addTearDown(controller.dispose);
      await controller.load();
      coordinator.applySettings(controller.value);
      await coordinator.sampleServicesNow(force: true);

      expect(ollamaCalls, 0);
      expect(hermesCalls, 0);
      expect(tailscaleCalls, 0);
    });

    testWidgets(
      'cold start PulseXApp with malformed settings file makes zero service requests',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 790);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final tmpDir = Directory.systemTemp.createTempSync('pulse_x_malapp_');
        addTearDown(() {
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });
        final filePath = '${tmpDir.path}/settings.json';
        File(filePath).writeAsStringSync(
          '{"enableOllama":"false","enableHermes":0,"enableTailscale":null}',
        );
        final store = FileSettingsStore(filePathOverride: filePath);

        var ollamaCalls = 0;
        var hermesCalls = 0;
        var tailscaleCalls = 0;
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
          services: ServiceProviderSet(
            ollama: _CountingOllamaProvider(() async {
              ollamaCalls++;
              return OllamaStatusSample.initial(clock.now());
            }),
            hermes: _CountingHermesProvider(() async {
              hermesCalls++;
              return HermesStatusSample.initial(clock.now());
            }),
            tailscale: _FutureTailscaleProvider(() async {
              tailscaleCalls++;
              return TailscaleStatusSample.initial(clock.now());
            }),
          ),
          clock: clock,
        );
        addTearDown(coordinator.dispose);

        await tester.runAsync(() async {
          await tester.pumpWidget(
            PulseXApp(
              coordinator: coordinator,
              settingsStore: store,
              windowAdapter: FakeWindowAdapter(
                capabilities: WindowCapabilities.conservativeFallback(),
              ),
              autostartAdapter: const UnsupportedAutostartAdapter(
                platformName: 'test',
              ),
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(seconds: 2));

        expect(ollamaCalls, 0);
        expect(hermesCalls, 0);
        expect(tailscaleCalls, 0);
      },
    );

    testWidgets(
      'cold start PulseXApp with unreadable settings file makes zero service requests',
      (WidgetTester tester) async {
        if (!Platform.isLinux) return;
        tester.view.physicalSize = const Size(1080, 790);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final tmpDir = Directory.systemTemp.createTempSync('pulse_x_unrdapp_');
        final filePath = '${tmpDir.path}/settings.json';
        File(filePath)
            .writeAsStringSync('{"schemaVersion":1,"enableOllama":false}');
        Process.runSync('/bin/chmod', <String>['0000', filePath]);
        addTearDown(() {
          Process.runSync('/bin/chmod', <String>['0600', filePath]);
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });
        final store = FileSettingsStore(filePathOverride: filePath);

        var ollamaCalls = 0;
        var hermesCalls = 0;
        var tailscaleCalls = 0;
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
          services: ServiceProviderSet(
            ollama: _CountingOllamaProvider(() async {
              ollamaCalls++;
              return OllamaStatusSample.initial(clock.now());
            }),
            hermes: _CountingHermesProvider(() async {
              hermesCalls++;
              return HermesStatusSample.initial(clock.now());
            }),
            tailscale: _FutureTailscaleProvider(() async {
              tailscaleCalls++;
              return TailscaleStatusSample.initial(clock.now());
            }),
          ),
          clock: clock,
        );
        addTearDown(coordinator.dispose);

        await tester.runAsync(() async {
          await tester.pumpWidget(
            PulseXApp(
              coordinator: coordinator,
              settingsStore: store,
              windowAdapter: FakeWindowAdapter(
                capabilities: WindowCapabilities.conservativeFallback(),
              ),
              autostartAdapter: const UnsupportedAutostartAdapter(
                platformName: 'test',
              ),
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(seconds: 2));

        expect(ollamaCalls, 0);
        expect(hermesCalls, 0);
        expect(tailscaleCalls, 0);
      },
    );

    test('disabling Ollama or Hermes mid-poll cancels follow-up steps and ignores late results', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
      final psCompleter = Completer<LocalHttpResponse>();
      var tagsCalls = 0;
      var versionCalls = 0;

      final http = FakeLocalHttpClient((uri) {
        if (uri.path == '/api/ps') return psCompleter.future;
        if (uri.path == '/api/tags') {
          tagsCalls++;
          return Future<LocalHttpResponse>.value(
            const LocalHttpResponse(statusCode: 200, body: '{"models":[]}'),
          );
        }
        versionCalls++;
        return Future<LocalHttpResponse>.value(
          const LocalHttpResponse(statusCode: 200, body: '{"version":"0.40"}'),
        );
      });

      final hermesFirstCompleter = Completer<CommandResult>();
      var hermesStatusCalls = 0;
      final runner = FakeCommandRunner((exe, args) {
        if (exe == 'hermes' && args.contains('service-status')) {
          return hermesFirstCompleter.future;
        }
        if (exe == 'hermes' && args.contains('status')) {
          hermesStatusCalls++;
        }
        return Future<CommandResult>.value(
          const CommandResult(exitCode: 0, stdout: '', stderr: ''),
        );
      });

      final ollamaProvider = LocalOllamaProvider(
        httpClient: http,
        commandRunner: runner,
        clock: clock,
      );
      final hermesProvider = LocalHermesProvider(
        commandRunner: runner,
        clock: clock,
      );
      final tailscaleCompleter = Completer<TailscaleStatusSample>();

      final hw = TelemetryProviderFactory.create(
        operatingSystemOverride: 'linux',
        clock: clock,
        fileReader: FakeFileReader(),
        commandRunner: runner,
      );

      final coordinator = SamplingCoordinator(
        providers: hw,
        services: ServiceProviderSet(
          ollama: ollamaProvider,
          hermes: hermesProvider,
          tailscale: _FutureTailscaleProvider(() => tailscaleCompleter.future),
        ),
        clock: clock,
      );
      addTearDown(coordinator.dispose);

      // Start service poll (all three in flight).
      final pollFuture = coordinator.sampleServicesNow(force: true);

      // Disable all three mid-poll.
      coordinator.applySettings(
        AppSettings.defaults.copyWith(
          enableOllama: false,
          enableHermes: false,
          enableTailscale: false,
        ),
      );

      // Complete initial awaits after disable.
      psCompleter.complete(
        const LocalHttpResponse(statusCode: 200, body: '{"models":[]}'),
      );
      hermesFirstCompleter.complete(
        const CommandResult(
          exitCode: 0,
          stdout: '{"available":true,"backend":"systemd","installed":true,"enabled":true}',
          stderr: '',
        ),
      );
      tailscaleCompleter.complete(
        TailscaleStatusSample(
          state: ServiceState.connected,
          daemonAvailable: true,
          source: 'test',
          observedAt: clock.now(),
        ),
      );

      await pollFuture;
      await Future<void>.delayed(Duration.zero);

      expect(
        tagsCalls,
        0,
        reason: 'No follow-up /api/tags after Ollama disabled',
      );
      expect(
        versionCalls,
        0,
        reason: 'No follow-up /api/version after Ollama disabled',
      );
      expect(
        hermesStatusCalls,
        0,
        reason: 'No follow-up hermes status after disabled',
      );
      expect(
        coordinator.snapshot.value.neural.ollama.diagnostic,
        'Disabled in preferences',
      );
      expect(
        coordinator.snapshot.value.neural.hermes.diagnostic,
        'Disabled in preferences',
      );
      expect(
        coordinator.snapshot.value.neural.tailscale.diagnostic,
        'Disabled in preferences',
      );
    });

    testWidgets('cold start with saved opt-outs makes zero service requests', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 790);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final store = MemorySettingsStore(
        AppSettings.defaults.copyWith(
          enableOllama: false,
          enableHermes: false,
          enableTailscale: false,
        ),
      );

      var ollamaCalls = 0;
      var hermesCalls = 0;
      var tailscaleCalls = 0;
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
        services: ServiceProviderSet(
          ollama: _CountingOllamaProvider(() async {
            ollamaCalls++;
            return OllamaStatusSample.initial(clock.now());
          }),
          hermes: _CountingHermesProvider(() async {
            hermesCalls++;
            return HermesStatusSample.initial(clock.now());
          }),
          tailscale: _FutureTailscaleProvider(() async {
            tailscaleCalls++;
            return TailscaleStatusSample.initial(clock.now());
          }),
        ),
        clock: clock,
      );
      addTearDown(coordinator.dispose);

      // Simulate cold start via PulseXApp owning SettingsController backed by saved opt-outs.
      await tester.pumpWidget(
        PulseXApp(
          coordinator: coordinator,
          settingsStore: store,
          windowAdapter: FakeWindowAdapter(
            capabilities: WindowCapabilities.conservativeFallback(),
          ),
          autostartAdapter: const UnsupportedAutostartAdapter(
            platformName: 'test',
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(seconds: 2));

      expect(ollamaCalls, 0, reason: 'Ollama opt-out bypassed on cold start');
      expect(hermesCalls, 0, reason: 'Hermes opt-out bypassed on cold start');
      expect(
        tailscaleCalls,
        0,
        reason: 'Tailscale opt-out bypassed on cold start',
      );
    });

    test('rejects nonregular settings (FIFO, directory), oversized, and corrupt files promptly while preserving absent first-run defaults', () async {
      if (!Platform.isLinux) return;
      final tmpDir = await Directory.systemTemp.createTemp('pulse_x_nonreg_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      // 1. Genuinely absent file -> first-run defaults without corruption flag.
      final absentStore = FileSettingsStore(
        filePathOverride: '${tmpDir.path}/does_not_exist.json',
      );
      final absent = await absentStore.load();
      expect(absent.recoveredFromCorruption, isFalse);
      expect(absent.settings.enableOllama, isTrue);
      expect(absent.settings.enableHermes, isTrue);
      expect(absent.settings.enableTailscale, isTrue);

      // 2. Named pipe (FIFO) with no writer -> must NOT block, fails closed.
      final fifoPath = '${tmpDir.path}/fifo_settings.json';
      final mkfifo = await Process.run('/usr/bin/mkfifo', <String>[fifoPath]);
      expect(mkfifo.exitCode, 0);
      final fifoSw = Stopwatch()..start();
      final fifoRes = await FileSettingsStore(filePathOverride: fifoPath)
          .load();
      fifoSw.stop();
      expect(
        fifoSw.elapsedMilliseconds,
        lessThan(400),
        reason: 'FIFO settings.json must not block startup',
      );
      expect(fifoRes.recoveredFromCorruption, isTrue);
      expect(fifoRes.settings.enableOllama, isFalse);
      expect(fifoRes.settings.enableHermes, isFalse);
      expect(fifoRes.settings.enableTailscale, isFalse);

      // 3. Directory at settings.json -> fails closed promptly.
      final dirPath = '${tmpDir.path}/dir_settings.json';
      await Directory(dirPath).create();
      final dirRes = await FileSettingsStore(filePathOverride: dirPath).load();
      expect(dirRes.recoveredFromCorruption, isTrue);
      expect(dirRes.settings.enableOllama, isFalse);
      expect(dirRes.settings.enableHermes, isFalse);
      expect(dirRes.settings.enableTailscale, isFalse);

      // 4. Oversized regular file (> maxSettingsBytes) -> fails closed promptly.
      final hugePath = '${tmpDir.path}/huge_settings.json';
      final oversizedPayload =
          '{"schemaVersion":1,"enableOllama":true,"pad":"${'A' * (FileSettingsStore.defaultMaxSettingsBytes + 64)}"}';
      await File(hugePath).writeAsString(oversizedPayload);
      final hugeRes = await FileSettingsStore(filePathOverride: hugePath)
          .load();
      expect(hugeRes.recoveredFromCorruption, isTrue);
      expect(hugeRes.settings.enableOllama, isFalse);
      expect(hugeRes.settings.enableHermes, isFalse);
      expect(hugeRes.settings.enableTailscale, isFalse);

      // 5. Corrupt JSON -> fails closed.
      final corruptPath = '${tmpDir.path}/corrupt_settings.json';
      await File(corruptPath).writeAsString('{broken');
      final corruptRes = await FileSettingsStore(filePathOverride: corruptPath)
          .load();
      expect(corruptRes.recoveredFromCorruption, isTrue);
      expect(corruptRes.settings.enableOllama, isFalse);
      expect(corruptRes.settings.enableHermes, isFalse);
      expect(corruptRes.settings.enableTailscale, isFalse);
    });

    testWidgets(
      'cold start PulseXApp with FIFO settings.json starts promptly with zero service requests',
      (WidgetTester tester) async {
        if (!Platform.isLinux) return;
        tester.view.physicalSize = const Size(1080, 790);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final tmpDir = Directory.systemTemp.createTempSync('pulse_x_fifoapp_');
        addTearDown(() {
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });
        final fifoPath = '${tmpDir.path}/settings.json';
        final mkfifo = Process.runSync('/usr/bin/mkfifo', <String>[fifoPath]);
        expect(mkfifo.exitCode, 0);
        final store = FileSettingsStore(filePathOverride: fifoPath);

        var ollamaCalls = 0;
        var hermesCalls = 0;
        var tailscaleCalls = 0;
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
          services: ServiceProviderSet(
            ollama: _CountingOllamaProvider(() async {
              ollamaCalls++;
              return OllamaStatusSample.initial(clock.now());
            }),
            hermes: _CountingHermesProvider(() async {
              hermesCalls++;
              return HermesStatusSample.initial(clock.now());
            }),
            tailscale: _FutureTailscaleProvider(() async {
              tailscaleCalls++;
              return TailscaleStatusSample.initial(clock.now());
            }),
          ),
          clock: clock,
        );
        addTearDown(coordinator.dispose);

        final sw = Stopwatch()..start();
        await tester.runAsync(() async {
          await tester.pumpWidget(
            PulseXApp(
              coordinator: coordinator,
              settingsStore: store,
              windowAdapter: FakeWindowAdapter(
                capabilities: WindowCapabilities.conservativeFallback(),
              ),
              autostartAdapter: const UnsupportedAutostartAdapter(
                platformName: 'test',
              ),
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 80));
        });
        sw.stop();
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(seconds: 2));

        expect(
          sw.elapsedMilliseconds,
          lessThan(1000),
          reason: 'Cold start with FIFO settings must not hang bootstrap',
        );
        expect(ollamaCalls, 0);
        expect(hermesCalls, 0);
        expect(tailscaleCalls, 0);
      },
    );
  });

  group('PX-UI-004: Autostart reconciliation and reset failure reporting', () {
    testWidgets(
      'reconciles stale autostart toggle and surfaces failed removal on reset',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(1080, 790);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final store = MemorySettingsStore(
          AppSettings.defaults.copyWith(launchAtLogin: true),
        );
        final controller = SettingsController(
          store: store,
          initialSettings: AppSettings.defaults.copyWith(launchAtLogin: true),
        );
        addTearDown(controller.dispose);

        // Autostart adapter reports actual login state is FALSE (missing binary / removed entry).
        final fakeAuto = _FailingAutostartAdapter(
          actualEnabled: false,
          failDelete: true,
        );
        final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
        final hw = TelemetryProviderFactory.create(
          operatingSystemOverride: 'linux',
          clock: clock,
          fileReader: FakeFileReader(),
          commandRunner: FakeCommandRunner(
            (_, _) async =>
                const CommandResult(exitCode: 0, stdout: '', stderr: ''),
          ),
        );
        final coordinator = SamplingCoordinator(providers: hw, clock: clock);
        addTearDown(coordinator.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: PreferencesScreen(
              settingsController: controller,
              snapshot: coordinator.snapshot.value,
              capabilities: WindowCapabilities.conservativeFallback(),
              autostartAdapter: fakeAuto,
              showWindowButtons: false,
              isMaximized: false,
              onClosePreferences: () {},
              onRefresh: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Reconciled preference should now agree with actual login state (false).
        expect(controller.value.launchAtLogin, isFalse);

        // Now simulate an active entry whose deletion fails during Reset All.
        fakeAuto.actualEnabled = true;
        await controller.update(controller.value.copyWith(launchAtLogin: true));
        await tester.pump();

        await tester.tap(find.text('DESKTOP'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('RESET ALL SETTINGS TO DEFAULTS'));
        await tester.pumpAndSettle();

        // Must NOT falsely announce plain success without warning about autostart removal failure.
        expect(find.text('All settings reset to defaults.'), findsNothing);
      },
    );
  });
}

class _ControllableSettingsStore implements SettingsStore {
  AppSettings stored = AppSettings.defaults;
  Completer<void>? nextSaveGate;
  bool failNextSave = false;

  @override
  Future<SettingsLoadResult> load() async =>
      SettingsLoadResult(settings: stored);

  @override
  Future<void> save(AppSettings settings) async {
    final gate = nextSaveGate;
    nextSaveGate = null;
    if (gate != null) {
      await gate.future;
    }
    if (failNextSave) {
      failNextSave = false;
      throw const FileSystemException('Read-only file system');
    }
    stored = settings.validated();
  }

  @override
  Future<void> reset() async {
    await save(AppSettings.defaults);
  }
}

class _CountingOllamaProvider implements OllamaServiceProvider {
  _CountingOllamaProvider(this._fn);
  final Future<OllamaStatusSample> Function() _fn;
  @override
  Future<OllamaStatusSample> sample({bool Function()? isCancelled}) => _fn();
  @override
  void dispose() {}
}

class _CountingHermesProvider implements HermesServiceProvider {
  _CountingHermesProvider(this._fn);
  final Future<HermesStatusSample> Function() _fn;
  @override
  Future<HermesStatusSample> sample({bool Function()? isCancelled}) => _fn();
  @override
  void dispose() {}
}

class _FutureTailscaleProvider implements TailscaleServiceProvider {
  _FutureTailscaleProvider(this._fn);
  final Future<TailscaleStatusSample> Function() _fn;
  @override
  Future<TailscaleStatusSample> sample({bool Function()? isCancelled}) => _fn();
  @override
  void dispose() {}
}

class _FailingAutostartAdapter implements AutostartAdapter {
  _FailingAutostartAdapter({
    required this.actualEnabled,
    required this.failDelete,
  });
  bool actualEnabled;
  final bool failDelete;

  @override
  bool get isSupported => true;

  @override
  String? get unsupportedReason => null;

  @override
  Future<bool> isEnabled({bool verifyExecutableExists = false}) async =>
      actualEnabled;

  @override
  Future<bool> setEnabled(bool enabled) async {
    if (!enabled && failDelete) return false;
    actualEnabled = enabled;
    return true;
  }
}

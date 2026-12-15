import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/core/models/metric_status.dart';
import 'package:pulse_x/core/models/service_models.dart';
import 'package:pulse_x/core/providers/io_abstractions.dart';
import 'package:pulse_x/core/providers/service_providers.dart';
import 'package:pulse_x/core/providers/telemetry_provider_factory.dart';
import 'package:pulse_x/core/sampling/sampling_coordinator.dart';
import 'package:pulse_x/integrations/hermes/hermes_provider.dart';
import 'package:pulse_x/integrations/ollama/ollama_provider.dart';
import 'package:pulse_x/integrations/tailscale/tailscale_provider.dart';

import '../helpers/fakes.dart';

void main() {
  group('T06: Ollama read-only local API adapter', () {
    test('parses multiple loaded models with quantization, size, VRAM, context, and expiry', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 12, 16, 0, 0));
      final http = FakeLocalHttpClient((uri) async {
        if (uri.path == '/api/ps') {
          return const LocalHttpResponse(
            statusCode: 200,
            body: '''
{
  "models": [
    {
      "name": "qwen3.5:9b",
      "size": 6442450944,
      "size_vram": 4294967296,
      "context_length": 32768,
      "expires_at": "2026-12-12T16:05:00Z",
      "details": {
        "parameter_size": "9B",
        "quantization_level": "Q4_K_M"
      }
    },
    {
      "name": "nomic-embed-text:latest",
      "size": 536870912,
      "size_vram": 536870912,
      "expires_at": "2026-12-12T16:10:00Z",
      "details": {
        "parameter_size": "137M",
        "quantization_level": "F16"
      }
    }
  ]
}''',
          );
        }
        if (uri.path == '/api/tags') {
          return const LocalHttpResponse(
            statusCode: 200,
            body: '''
{
  "models": [
    {
      "name": "qwen3.5:9b",
      "size": 6000000000,
      "details": {"parameter_size": "9B", "quantization_level": "Q4_K_M", "context_length": 32768}
    },
    {
      "name": "nomic-embed-text:latest",
      "size": 274000000,
      "details": {"parameter_size": "137M", "quantization_level": "F16", "context_length": 8192}
    },
    {
      "name": "llama3.2:3b",
      "size": 2000000000,
      "details": {"parameter_size": "3B", "quantization_level": "Q4_0"}
    }
  ]
}''',
          );
        }
        if (uri.path == '/api/version') {
          return const LocalHttpResponse(
            statusCode: 200,
            body: '{"version":"0.40.22"}',
          );
        }
        return const LocalHttpResponse(statusCode: 404, body: '');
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
      expect(sample.version, '0.40.22');
      expect(sample.installedCount, 3);
      expect(sample.loadedCount, 2);

      final first = sample.loadedModels[0];
      expect(first.name, 'qwen3.5:9b');
      expect(first.parameterSize, '9B');
      expect(first.quantization, 'Q4_K_M');
      expect(first.memoryBytes, 6442450944);
      expect(first.vramBytes, 4294967296);
      expect(first.contextLength, 32768);
      expect(first.expiresAt, DateTime.utc(2026, 12, 12, 16, 5, 0));
      expect(first.vramSharePercent, closeTo(66.666, 0.01));

      // Second loaded model inherits context_length from /api/tags fallback
      final second = sample.loadedModels[1];
      expect(second.name, 'nomic-embed-text:latest');
      expect(second.contextLength, 8192);
      expect(second.vramSharePercent, closeTo(100.0, 0.01));

      provider.dispose();
      expect(http.closed, isTrue);
    });

    test('distinguishes empty loaded list vs installed models, timeout, malformed JSON, stopped vs notInstalled', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 12, 16, 0, 0));
      var mode = 'empty';
      var cliExists = true;

      final http = FakeLocalHttpClient((uri) async {
        if (mode == 'timeout') {
          return const LocalHttpResponse(
            statusCode: null,
            body: '',
            timedOut: true,
            errorMessage: 'Local API request timed out',
          );
        }
        if (mode == 'refused') {
          return const LocalHttpResponse(
            statusCode: null,
            body: '',
            connectionRefused: true,
          );
        }
        if (mode == 'malformed') {
          return const LocalHttpResponse(statusCode: 200, body: '{broken json');
        }
        if (uri.path == '/api/ps') {
          return const LocalHttpResponse(
            statusCode: 200,
            body: '{"models":[]}',
          );
        }
        if (uri.path == '/api/tags') {
          return const LocalHttpResponse(
            statusCode: 200,
            body: '{"models":[{"name":"qwen3.5:9b"}]}',
          );
        }
        return const LocalHttpResponse(
          statusCode: 200,
          body: '{"version":"0.40.22"}',
        );
      });

      final runner = FakeCommandRunner((exe, args) async {
        if (!cliExists) {
          return const CommandResult(
            exitCode: -1,
            stdout: '',
            stderr: 'No such file or directory',
            executableNotFound: true,
          );
        }
        return const CommandResult(
          exitCode: 0,
          stdout: 'ollama version is 0.40.22\n',
          stderr: '',
        );
      });

      final provider = LocalOllamaProvider(
        httpClient: http,
        commandRunner: runner,
        clock: clock,
      );

      final empty = await provider.sample();
      expect(empty.state, ServiceState.running);
      expect(empty.loadedCount, 0);
      expect(empty.installedCount, 1);

      mode = 'timeout';
      final timedOut = await provider.sample();
      expect(timedOut.state, ServiceState.unavailable);

      mode = 'malformed';
      final malformed = await provider.sample();
      expect(malformed.state, ServiceState.unavailable);

      mode = 'refused';
      final stopped = await provider.sample();
      expect(stopped.state, ServiceState.stopped);

      // Fresh provider when binary is missing reports notInstalled
      cliExists = false;
      final missingProvider = LocalOllamaProvider(
        httpClient: http,
        commandRunner: runner,
        clock: clock,
      );
      final notInstalled = await missingProvider.sample();
      expect(notInstalled.state, ServiceState.notInstalled);
    });
  });

  group('T06: Hermes Agent read-only adapter', () {
    test('distinguishes notInstalled, installedInactive, running, stopped, permission denied, timeout, and unknown', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 12, 16, 0, 0));
      var scenario = 'missing';

      final runner = FakeCommandRunner((exe, args) async {
        // Simulate systemctl absent here so this test exercises the hermes CLI fallback path.
        if (exe == 'systemctl') {
          return const CommandResult(
            exitCode: -1,
            stdout: '',
            stderr: 'not found',
            executableNotFound: true,
          );
        }
        expect(exe, 'hermes');
        if (scenario == 'missing') {
          return const CommandResult(
            exitCode: -1,
            stdout: '',
            stderr: 'No such file',
            executableNotFound: true,
          );
        }
        if (scenario == 'denied') {
          return const CommandResult(
            exitCode: -1,
            stdout: '',
            stderr: 'Permission denied',
            permissionDenied: true,
          );
        }
        if (scenario == 'timeout') {
          return const CommandResult(
            exitCode: -1,
            stdout: '',
            stderr: 'Command timed out',
            timedOut: true,
          );
        }
        if (args.contains('--version')) {
          return const CommandResult(
            exitCode: 0,
            stdout: 'Hermes Agent v1.0.2 (2026.9.24)\nInstall directory: /secret/path\n',
            stderr: '',
          );
        }
        if (args.contains('service-status')) {
          final installed = scenario != 'inactive';
          return CommandResult(
            exitCode: 0,
            stdout:
                '{"available":true,"backend":"systemd","installed":$installed,"enabled":$installed}\n',
            stderr: '',
          );
        }
        return switch (scenario) {
          'running' => const CommandResult(
            exitCode: 0,
            stdout: '● hermes-gateway.service\n Active: active (running)\n',
            stderr: '',
          ),
          'stopped' => const CommandResult(
            exitCode: 3,
            stdout: '○ hermes-gateway.service\n Active: inactive (dead)\n✗ User gateway service is stopped\n',
            stderr: '',
          ),
          'inactive' => const CommandResult(
            exitCode: 1,
            stdout: 'Gateway service is not installed\n',
            stderr: '',
          ),
          _ => const CommandResult(
            exitCode: 0,
            stdout: 'ambiguous custom message\n',
            stderr: '',
          ),
        };
      });

      final provider = LocalHermesProvider(
        commandRunner: runner,
        clock: clock,
        descriptorCacheTtl: Duration.zero,
      );

      expect((await provider.sample()).state, ServiceState.notInstalled);

      scenario = 'denied';
      expect((await provider.sample()).state, ServiceState.unavailable);

      scenario = 'timeout';
      expect((await provider.sample()).state, ServiceState.unavailable);

      scenario = 'inactive';
      final inactive = await provider.sample();
      expect(inactive.state, ServiceState.installedInactive);
      expect(inactive.version, 'v1.0.2');

      scenario = 'stopped';
      final stopped = await provider.sample();
      expect(stopped.state, ServiceState.stopped);
      expect(stopped.backend, 'systemd');

      scenario = 'running';
      expect((await provider.sample()).state, ServiceState.running);

      scenario = 'unknown';
      expect((await provider.sample()).state, ServiceState.unknown);
    });
  });

  group('T06: Tailscale privacy-safe read-only adapter', () {
    test('distinguishes connected, disconnected, daemon stopped, notInstalled, malformed, and hides IPs/peers', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 12, 16, 0, 0));
      var scenario = 'connected';

      final runner = FakeCommandRunner((exe, args) async {
        expect(exe, 'tailscale');
        expect(args, const <String>['status', '--json']);
        return switch (scenario) {
          'connected' => const CommandResult(
            exitCode: 0,
            stdout: '''
{
  "Version": "1.106.4-t88274021a",
  "BackendState": "Running",
  "TailscaleIPs": ["100.64.0.42"],
  "CurrentTailnet": {"Name": "private.tailnet.ts.net"},
  "Self": {"HostName": "secret-host", "Online": true, "OS": "linux"},
  "Peer": {"key1": {"HostName": "peer-secret", "TailscaleIPs": ["100.64.0.99"]}}
}''',
            stderr: '',
          ),
          'disconnected' => const CommandResult(
            exitCode: 0,
            stdout: '{"Version":"1.106.4","BackendState":"Stopped","Self":{"Online":false,"OS":"linux"}}',
            stderr: '',
          ),
          'daemon_stopped' => const CommandResult(
            exitCode: 1,
            stdout: '',
            stderr:
                'failed to connect to local tailscaled; is tailscaled running?',
          ),
          'missing' => const CommandResult(
            exitCode: -1,
            stdout: '',
            stderr: 'No such file',
            executableNotFound: true,
          ),
          'denied' => const CommandResult(
            exitCode: 1,
            stdout: '',
            stderr: 'permission denied accessing tailscaled socket',
          ),
          'timeout' => const CommandResult(
            exitCode: -1,
            stdout: '',
            stderr: 'Command timed out',
            timedOut: true,
          ),
          _ => const CommandResult(
            exitCode: 0,
            stdout: '{malformed',
            stderr: '',
          ),
        };
      });

      final provider = LocalTailscaleProvider(
        commandRunner: runner,
        clock: clock,
      );

      final connected = await provider.sample();
      expect(connected.state, ServiceState.connected);
      expect(connected.daemonAvailable, isTrue);
      expect(connected.version, '1.106.4');
      expect(connected.localDeviceOs, 'linux');
      // Privacy check: diagnostic contains no IP/tailnet/peer secrets
      expect(connected.diagnostic ?? '', isNot(contains('100.64')));
      expect(connected.diagnostic ?? '', isNot(contains('tailnet')));

      scenario = 'disconnected';
      final disconnected = await provider.sample();
      expect(disconnected.state, ServiceState.disconnected);
      expect(disconnected.daemonAvailable, isTrue);

      scenario = 'daemon_stopped';
      final daemonOff = await provider.sample();
      expect(daemonOff.state, ServiceState.stopped);
      expect(daemonOff.daemonAvailable, isFalse);

      scenario = 'missing';
      expect((await provider.sample()).state, ServiceState.notInstalled);

      scenario = 'denied';
      expect((await provider.sample()).state, ServiceState.unavailable);

      scenario = 'timeout';
      expect((await provider.sample()).state, ServiceState.unavailable);

      scenario = 'malformed';
      expect((await provider.sample()).state, ServiceState.unavailable);
    });
  });

  group('T06/T07: Service overlap prevention, backoff, and hardware isolation', () {
    test('prevents overlapping service polls, backs off unavailable services, and isolates failures from hardware telemetry', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 12, 16, 0, 0));
      final ollamaCompleter = Completer<OllamaStatusSample>();
      var ollamaCalls = 0;
      var hermesCalls = 0;

      final files = FakeFileReader(<String, String>{
        '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
        '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n',
        '/etc/os-release': 'PRETTY_NAME="Test Linux"\n',
        '/proc/sys/kernel/osrelease': '7.0.0\n',
        '/proc/sys/kernel/hostname': 'host\n',
        '/proc/uptime': '100.0 0.0\n',
      });

      final hwProviders = TelemetryProviderFactory.create(
        operatingSystemOverride: 'linux',
        clock: clock,
        fileReader: files,
        commandRunner: FakeCommandRunner((_, _) async {
          return const CommandResult(
            exitCode: 0,
            stdout:
                'Filesystem Type 1B-blocks Used Available Capacity Mounted on\n'
                '/dev/sda2 ext4 1000 500 500 50% /\n',
            stderr: '',
          );
        }),
      );

      final services = ServiceProviderSet(
        ollama: _CallbackOllamaProvider(() {
          ollamaCalls++;
          return ollamaCompleter.future;
        }),
        hermes: _CallbackHermesProvider(() async {
          hermesCalls++;
          return HermesStatusSample(
            state: ServiceState.notInstalled,
            source: 'test',
            observedAt: clock.now(),
          );
        }),
        tailscale: _CallbackTailscaleProvider(() async {
          throw StateError('Simulated tailscale crash');
        }),
      );

      final coordinator = SamplingCoordinator(
        providers: hwProviders,
        services: services,
        clock: clock,
      );
      addTearDown(coordinator.dispose);

      // Two overlapping service polls -> Ollama called only once (in-flight guard)
      final p1 = coordinator.sampleServicesNow(force: true);
      final p2 = coordinator.sampleServicesNow(force: true);
      expect(ollamaCalls, 1);
      expect(hermesCalls, 1);

      // Hardware telemetry stays completely unaffected while Tailscale threw
      await coordinator.sampleCoreNow();
      await coordinator.sampleStorageNow();
      expect(coordinator.snapshot.value.memory.status, MetricStatus.valid);
      expect(coordinator.snapshot.value.storage.status, MetricStatus.valid);
      expect(
        coordinator.snapshot.value.neural.tailscale.state,
        ServiceState.error,
      );

      ollamaCompleter.complete(
        OllamaStatusSample(
          state: ServiceState.running,
          installedModels: const <OllamaInstalledModel>[],
          loadedModels: const <OllamaLoadedModel>[],
          source: 'test',
          observedAt: clock.now(),
        ),
      );
      await Future.wait<void>(<Future<void>>[p1, p2]);
      expect(
        coordinator.snapshot.value.neural.ollama.state,
        ServiceState.running,
      );

      // Next scheduled tick (force: false): Hermes is in backoff (notInstalled) so it skips 1 tick!
      await coordinator.sampleServicesNow(force: false);
      expect(hermesCalls, 1);
      // Next tick runs Hermes again
      await coordinator.sampleServicesNow(force: false);
      expect(hermesCalls, 2);
    });
  });
}

class _CallbackOllamaProvider implements OllamaServiceProvider {
  _CallbackOllamaProvider(this._fn);
  final Future<OllamaStatusSample> Function() _fn;

  @override
  Future<OllamaStatusSample> sample() => _fn();

  @override
  void dispose() {}
}

class _CallbackHermesProvider implements HermesServiceProvider {
  _CallbackHermesProvider(this._fn);
  final Future<HermesStatusSample> Function() _fn;

  @override
  Future<HermesStatusSample> sample() => _fn();

  @override
  void dispose() {}
}

class _CallbackTailscaleProvider implements TailscaleServiceProvider {
  _CallbackTailscaleProvider(this._fn);
  final Future<TailscaleStatusSample> Function() _fn;

  @override
  Future<TailscaleStatusSample> sample() => _fn();

  @override
  void dispose() {}
}

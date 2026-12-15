import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/core/models/metric_status.dart';
import 'package:pulse_x/core/models/service_models.dart';
import 'package:pulse_x/core/providers/io_abstractions.dart';
import 'package:pulse_x/integrations/ollama/ollama_provider.dart';
import 'package:pulse_x/integrations/tailscale/tailscale_parsers.dart';
import 'package:pulse_x/integrations/tailscale/tailscale_provider.dart';
import 'package:pulse_x/platforms/linux/linux_telemetry_providers.dart';

import '../helpers/fakes.dart';

void main() {
  group('PX-SEC-001 & PX-SEC-004: IoLocalHttpClient loopback & deadline enforcement', () {
    test('ignores proxy settings, enforces numeric loopback only, blocks redirects, and caps size', () async {
      var targetHits = 0;
      var proxyHits = 0;
      var redirectDestHits = 0;

      final targetServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => targetServer.close(force: true));

      final proxyServer = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => proxyServer.close(force: true));

      final redirectDest = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      addTearDown(() => redirectDest.close(force: true));

      targetServer.listen((HttpRequest req) {
        targetHits++;
        if (req.uri.path == '/ok') {
          req.response
            ..statusCode = 200
            ..write('{"models":[]}')
            ..close();
        } else if (req.uri.path == '/redirect') {
          req.response
            ..statusCode = 302
            ..headers.set(
              HttpHeaders.locationHeader,
              'http://127.0.0.1:${redirectDest.port}/escaped',
            )
            ..write('redirecting')
            ..close();
        } else if (req.uri.path == '/oversized') {
          req.response
            ..statusCode = 200
            ..write('x' * 2048)
            ..close();
        } else {
          req.response
            ..statusCode = 404
            ..close();
        }
      });

      proxyServer.listen((HttpRequest req) {
        proxyHits++;
        req.response
          ..statusCode = 200
          ..write('{"models":[{"name":"from-proxy"}]}')
          ..close();
      });

      redirectDest.listen((HttpRequest req) {
        redirectDestHits++;
        req.response
          ..statusCode = 200
          ..write('{"models":[]}')
          ..close();
      });

      await HttpOverrides.runZoned(() async {
        final client = IoLocalHttpClient();
        addTearDown(client.close);

        // Numeric IPv4 loopback must bypass proxy and reach target directly.
        final ok = await client.getLoopback(
          Uri.parse('http://127.0.0.1:${targetServer.port}/ok'),
          timeout: const Duration(seconds: 2),
        );
        expect(ok.isOk, isTrue);
        expect(ok.body, '{"models":[]}');
        expect(targetHits, 1);
        expect(proxyHits, 0, reason: 'Proxy must never be contacted');

        // Named localhost must be rejected (numeric loopback only).
        final localhostResp = await client.getLoopback(
          Uri.parse('http://localhost:${targetServer.port}/ok'),
          timeout: const Duration(seconds: 2),
        );
        expect(localhostResp.isOk, isFalse);
        expect(localhostResp.errorMessage, contains('non-loopback'));
        expect(targetHits, 1);
        expect(proxyHits, 0);

        // Non-loopback host must be rejected.
        final remoteResp = await client.getLoopback(
          Uri.parse('http://192.0.2.1:11434/api/ps'),
          timeout: const Duration(seconds: 2),
        );
        expect(remoteResp.isOk, isFalse);
        expect(proxyHits, 0);

        // Redirects must not be followed.
        final redir = await client.getLoopback(
          Uri.parse('http://127.0.0.1:${targetServer.port}/redirect'),
          timeout: const Duration(seconds: 2),
        );
        expect(redir.isOk, isFalse);
        expect(redir.statusCode, 302);
        expect(redirectDestHits, 0);

        // Oversized response must be rejected cleanly.
        final oversized = await client.getLoopback(
          Uri.parse('http://127.0.0.1:${targetServer.port}/oversized'),
          timeout: const Duration(seconds: 2),
          maxBytes: 1024,
        );
        expect(oversized.isOk, isFalse);
        expect(oversized.errorMessage, contains('exceeded'));
      }, createHttpClient: null);

      // Repeat with explicit proxy override active so unpatched HttpClient fails.
      await HttpOverrides.runZoned(
        () async {
          final client = IoLocalHttpClient();
          addTearDown(client.close);

          final ok = await client.getLoopback(
            Uri.parse('http://127.0.0.1:${targetServer.port}/ok'),
            timeout: const Duration(seconds: 2),
          );
          expect(ok.isOk, isTrue);
          expect(ok.body, '{"models":[]}');
          expect(proxyHits, 0, reason: 'HttpOverrides proxy must be ignored');
        },
        findProxyFromEnvironment: (uri, env) =>
            'PROXY 127.0.0.1:${proxyServer.port}',
      );
    });

    test('supports IPv6 numeric loopback ::1 directly without proxy', () async {
      HttpServer? v6Server;
      try {
        v6Server = await HttpServer.bind(InternetAddress.loopbackIPv6, 0);
      } on SocketException {
        return; // IPv6 loopback disabled in kernel; skip gracefully.
      }
      addTearDown(() => v6Server!.close(force: true));

      v6Server.listen((HttpRequest req) {
        req.response
          ..statusCode = 200
          ..write('{"version":"0.40.22"}')
          ..close();
      });

      await HttpOverrides.runZoned(() async {
        final client = IoLocalHttpClient();
        addTearDown(client.close);
        final resp = await client.getLoopback(
          Uri.parse('http://[::1]:${v6Server!.port}/api/version'),
          timeout: const Duration(seconds: 2),
        );
        expect(resp.isOk, isTrue);
        expect(resp.body, '{"version":"0.40.22"}');
      }, findProxyFromEnvironment: (uri, env) => 'PROXY 127.0.0.1:9');
    });

    test(
      'enforces total monotonic deadline on trickle body and slow headers',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));

        server.listen((HttpRequest req) async {
          if (req.uri.path == '/trickle') {
            req.response.statusCode = 200;
            req.response.bufferOutput = false;
            for (var i = 0; i < 12; i++) {
              try {
                req.response.write('12345678');
                await req.response.flush();
              } catch (_) {
                return;
              }
              await Future<void>.delayed(const Duration(milliseconds: 40));
            }
            try {
              await req.response.close();
            } catch (_) {}
          } else if (req.uri.path == '/slow-headers') {
            await Future<void>.delayed(const Duration(milliseconds: 400));
            try {
              req.response
                ..statusCode = 200
                ..write('{}')
                ..close();
            } catch (_) {}
          } else {
            req.response
              ..statusCode = 200
              ..write('{"ok":true}')
              ..close();
          }
        });

        final client = IoLocalHttpClient();
        addTearDown(client.close);

        final sw1 = Stopwatch()..start();
        final trickle = await client.getLoopback(
          Uri.parse('http://127.0.0.1:${server.port}/trickle'),
          timeout: const Duration(milliseconds: 140),
        );
        sw1.stop();
        expect(trickle.timedOut, isTrue);
        expect(trickle.isOk, isFalse);
        expect(sw1.elapsedMilliseconds, lessThan(320));

        final sw2 = Stopwatch()..start();
        final slowHeaders = await client.getLoopback(
          Uri.parse('http://127.0.0.1:${server.port}/slow-headers'),
          timeout: const Duration(milliseconds: 120),
        );
        sw2.stop();
        expect(slowHeaders.timedOut, isTrue);
        expect(sw2.elapsedMilliseconds, lessThan(300));

        // Verify clean recovery on the next poll.
        final recovered = await client.getLoopback(
          Uri.parse('http://127.0.0.1:${server.port}/ok'),
          timeout: const Duration(seconds: 2),
        );
        expect(recovered.isOk, isTrue);
        expect(recovered.body, '{"ok":true}');
      },
    );
  });

  group('PX-SEC-001: Ollama refusal must never execute CLI binary', () {
    test('does not invoke ollama subprocess on connection refusal', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
      var cliRunCalls = 0;

      final http = FakeLocalHttpClient((uri) async {
        return const LocalHttpResponse(
          statusCode: null,
          body: '',
          connectionRefused: true,
          errorMessage: 'Local service not listening',
        );
      });

      final runner = FakeCommandRunner((exe, args) async {
        cliRunCalls++;
        return const CommandResult(
          exitCode: 0,
          stdout: 'ollama version is 0.40.22',
          stderr: '',
        );
      });

      final provider = LocalOllamaProvider(
        httpClient: http,
        commandRunner: runner,
        clock: clock,
      );

      await provider.sample();
      expect(
        cliRunCalls,
        0,
        reason:
            'Ollama refusal must not execute CLI (which honors OLLAMA_HOST)',
      );
    });
  });

  group(
    'PX-SEC-005 & PX-TEL-005: Tailscale peer suppression and online state',
    () {
      test(
        'requests --peers=false and keeps sensitive strings out of model',
        () async {
          final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
          List<String>? capturedArgs;

          final runner = FakeCommandRunner((exe, args) async {
            capturedArgs = args;
            return const CommandResult(
              exitCode: 0,
              stdout: '''
{
  "Version": "1.106.4-t123456",
  "BackendState": "Running",
  "TailscaleIPs": ["100.64.99.99"],
  "CurrentTailnet": {"Name": "corp.example.ts.net"},
  "Self": {"HostName": "my-laptop", "Online": true, "OS": "linux"},
  "Peer": {"k": {"HostName": "peer-node", "TailscaleIPs": ["100.64.1.2"]}}
}''',
              stderr: '',
            );
          });

          final provider = LocalTailscaleProvider(
            commandRunner: runner,
            clock: clock,
          );
          final sample = await provider.sample();
          expect(capturedArgs, const <String>[
            'status',
            '--json',
            '--peers=false',
          ]);
          expect(sample.state, ServiceState.connected);

          final rendered =
              '${sample.state}|${sample.backendState}|${sample.version}|'
              '${sample.localDeviceOs}|${sample.diagnostic}|${sample.source}';
          expect(rendered, isNot(contains('100.64')));
          expect(rendered, isNot(contains('corp.example')));
          expect(rendered, isNot(contains('my-laptop')));
          expect(rendered, isNot(contains('peer-node')));
        },
      );

      test(
        'treats missing or non-boolean Self.Online under Running as unknown',
        () {
          final now = DateTime.utc(2026, 12, 14, 12, 0, 0);

          final missingSelf = parseTailscaleStatusJson(
            '{"BackendState":"Running"}',
            observedAt: now,
          )!;
          expect(missingSelf.state, ServiceState.unknown);

          final nullOnline = parseTailscaleStatusJson(
            '{"BackendState":"Running","Self":{"Online":null}}',
            observedAt: now,
          )!;
          expect(nullOnline.state, ServiceState.unknown);

          final wrongTypeOnline = parseTailscaleStatusJson(
            '{"BackendState":"Running","Self":{"Online":"true"}}',
            observedAt: now,
          )!;
          expect(wrongTypeOnline.state, ServiceState.unknown);

          final offline = parseTailscaleStatusJson(
            '{"BackendState":"Running","Self":{"Online":false}}',
            observedAt: now,
          )!;
          expect(offline.state, ServiceState.disconnected);

          final online = parseTailscaleStatusJson(
            '{"BackendState":"Running","Self":{"Online":true}}',
            observedAt: now,
          )!;
          expect(online.state, ServiceState.connected);

          final needsLogin = parseTailscaleStatusJson(
            '{"BackendState":"NeedsLogin","Self":{"Online":false}}',
            observedAt: now,
          )!;
          expect(needsLogin.state, ServiceState.disconnected);
          expect(needsLogin.diagnostic, contains('NeedsLogin'));

          final needsMachineAuth = parseTailscaleStatusJson(
            '{"BackendState":"NeedsMachineAuth","Self":{"Online":false}}',
            observedAt: now,
          )!;
          expect(needsMachineAuth.state, ServiceState.disconnected);
          expect(needsMachineAuth.diagnostic, contains('NeedsMachineAuth'));
        },
      );
    },
  );

  group(
    'PX-SEC-007: Storage local-only pre-query filtering and error redaction',
    () {
      test('passes --local / -l to df and redacts raw stderr containing remote paths', () async {
        final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
        List<String>? capturedArgs;

        final runner = FakeCommandRunner((exe, args) async {
          capturedArgs = args;
          return const CommandResult(
            exitCode: 1,
            stdout: '',
            stderr: 'df: /mnt/private-user/nas-share: Stale file handle',
          );
        });

        final provider = LinuxStorageProvider(
          commandRunner: runner,
          fileReader: FakeFileReader(<String, String>{
            '/proc/mounts':
                'remote:/share /mnt/custom fuse.customremote rw 0 0\n'
                '/dev/sda2 / ext4 rw 0 0\n',
          }),
          clock: clock,
        );
        final sample = await provider.sample();

        expect(capturedArgs, isNotNull);
        expect(
          capturedArgs!.contains('-l') || capturedArgs!.contains('--local'),
          isTrue,
          reason: 'df must exclude remote mounts before statfs',
        );
        expect(
          capturedArgs,
          containsAllInOrder(<String>['-x', 'fuse.customremote']),
        );
        expect(sample.status, MetricStatus.error);
        expect(sample.diagnostic, isNotNull);
        expect(sample.diagnostic!, isNot(contains('private-user')));
        expect(sample.diagnostic!, isNot(contains('nas-share')));
      });
    },
  );
}

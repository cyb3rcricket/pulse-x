import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/core/models/metric_status.dart';
import 'package:pulse_x/core/models/telemetry_models.dart';
import 'package:pulse_x/core/providers/io_abstractions.dart';
import 'package:pulse_x/core/providers/safe_file_ops.dart';
import 'package:pulse_x/core/providers/telemetry_provider_factory.dart';
import 'package:pulse_x/core/providers/telemetry_providers.dart';
import 'package:pulse_x/core/sampling/sampling_coordinator.dart';

import '../helpers/fakes.dart';

void main() {
  group('PX-SEC-003: Bounded subprocess output, delayed EOF, and FD stability', () {
    test('allows output at exact byte limit and rejects limit+1 on stdout and stderr', () async {
      final runner = const IoCommandRunner(
        maxStdoutBytes: 128,
        maxStderrBytes: 128,
      );

      // Exact limit on stdout (128 bytes) -> succeeds
      final exactOut = await runner.run('/bin/sh', const <String>[
        '-c',
        'head -c 128 /dev/zero | tr "\\0" "a"',
      ], timeout: const Duration(seconds: 2));
      expect(exactOut.isSuccess, isTrue);
      expect(exactOut.stdout.length, 128);

      // Limit + 1 on stdout (129 bytes) -> rejected
      final overOut = await runner.run('/bin/sh', const <String>[
        '-c',
        'head -c 129 /dev/zero | tr "\\0" "a"',
      ], timeout: const Duration(seconds: 2));
      expect(overOut.isSuccess, isFalse);
      expect(overOut.outputLimitExceeded, isTrue);

      // Limit + 1 on stderr (129 bytes) -> rejected
      final overErr = await runner.run('/bin/sh', const <String>[
        '-c',
        'head -c 129 /dev/zero | tr "\\0" "e" >&2',
      ], timeout: const Duration(seconds: 2));
      expect(overErr.isSuccess, isFalse);
      expect(overErr.outputLimitExceeded, isTrue);
    });

    test(
      'bounds delayed EOF when descendant keeps stdout open after child exits',
      () async {
        final runner = const IoCommandRunner();
        final sw = Stopwatch()..start();
        // Child exits immediately while background sleep holds stdout FD open for 1s.
        final res = await runner.run('/bin/sh', const <String>[
          '-c',
          '(sleep 1) & exit 0',
        ], timeout: const Duration(milliseconds: 120));
        sw.stop();
        expect(res.timedOut, isTrue);
        expect(res.isSuccess, isFalse);
        expect(
          sw.elapsedMilliseconds,
          lessThan(450),
          reason: 'Delayed EOF must be bounded by single overall timeout',
        );
      },
    );

    test('bounds delayed Process.start within timeout and kills/reaps late-started process', () async {
      final startCompleter = Completer<Process>();
      final runner = IoCommandRunner(
        processStarter: (
          executable,
          arguments, {
          environment,
          includeParentEnvironment = true,
          runInShell = false,
        }) => startCompleter.future,
      );

      final sw = Stopwatch()..start();
      final res = await runner.run('/bin/sh', const <String>[
        '-c',
        'echo late',
      ], timeout: const Duration(milliseconds: 80));
      sw.stop();

      expect(res.timedOut, isTrue);
      expect(res.isSuccess, isFalse);
      expect(
        sw.elapsedMilliseconds,
        lessThan(350),
        reason: 'Pre-start deadline must bound delayed Process.start',
      );

      // Now resolve Process.start late with a controllable fake Process and
      // verify it is immediately killed (SIGKILL) and its exitCode observed.
      final lateProcess = _RecordingFakeProcess();
      startCompleter.complete(lateProcess);
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(lateProcess.stdinClosed, isTrue);
      expect(lateProcess.killSignals, contains(ProcessSignal.sigkill));
      expect(
        lateProcess.exitCodeObserved,
        isTrue,
        reason: 'Late-started process exitCode must be observed/reaped',
      );
    });

    test(
      'terminates owned descendant holding stdout open on Linux when timed out',
      () async {
        if (!Platform.isLinux) return;
        final tmpDir = await Directory.systemTemp.createTemp('pulse_x_pgid_');
        int? helperPid;
        addTearDown(() async {
          final pidToKill = helperPid;
          if (pidToKill != null) {
            try {
              Process.killPid(pidToKill, ProcessSignal.sigkill);
            } catch (_) {}
          }
          if (await tmpDir.exists()) {
            await tmpDir.delete(recursive: true);
          }
        });

        final pidFile = File('${tmpDir.path}/helper.pid');
        final runner = const IoCommandRunner();
        final sw = Stopwatch()..start();
        final res = await runner.run('/bin/sh', <String>[
          '-c',
          '(sleep 30) & echo \$! > "${pidFile.path}"; exit 0',
        ], timeout: const Duration(milliseconds: 180));
        sw.stop();

        expect(res.timedOut, isTrue);
        expect(res.isSuccess, isFalse);
        expect(sw.elapsedMilliseconds, lessThan(650));

        expect(await pidFile.exists(), isTrue);
        helperPid = int.tryParse((await pidFile.readAsString()).trim());
        expect(helperPid, isNotNull);
        expect(helperPid!, greaterThan(1));

        // Poll briefly for kernel teardown of the killed descendant.
        var alive = true;
        for (var i = 0; i < 20; i++) {
          final procDir = Directory('/proc/$helperPid');
          if (!await procDir.exists()) {
            alive = false;
            break;
          }
          final statFile = File('/proc/$helperPid/stat');
          if (await statFile.exists()) {
            final statText = await statFile.readAsString();
            if (statText.contains(') Z ')) {
              alive = false;
              break;
            }
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }

        expect(
          alive,
          isFalse,
          reason: 'Owned descendant helper in setsid process group must be terminated on timeout',
        );
      },
    );

    test('process-group helper refuses ambiguous getpgid errors and signals only verified ownership (injected fakes only)', () {
      final sentSignals = <(int, int)>[];
      bool fakeKill(int target, int sig) {
        sentSignals.add((target, sig));
        return true;
      }

      // 1. Confirmed active group leader (getpgid(childPid) == childPid != ourPgid) -> signals -childPid.
      sentSignals.clear();
      expect(
        terminateLinuxProcessGroupIfOwned(
          4200,
          isLinuxOverride: true,
          getpgidOverride: (pid) => pid == 0 ? 1000 : 4200,
          lastErrnoOverride: () => 0,
          killOverride: fakeKill,
        ),
        isTrue,
      );
      expect(sentSignals, <(int, int)>[(-4200, 9)]);

      // 2. Child still in another process group -> refuses to signal.
      sentSignals.clear();
      expect(
        terminateLinuxProcessGroupIfOwned(
          4200,
          isLinuxOverride: true,
          getpgidOverride: (pid) => pid == 0 ? 1000 : 2000,
          lastErrnoOverride: () => 0,
          killOverride: fakeKill,
        ),
        isFalse,
      );
      expect(sentSignals, isEmpty);

      // 3. Same PGID as Pulse X or invalid PID <= 1 -> refuses to signal.
      sentSignals.clear();
      expect(
        terminateLinuxProcessGroupIfOwned(
          1000,
          isLinuxOverride: true,
          getpgidOverride: (pid) => 1000,
          lastErrnoOverride: () => 0,
          killOverride: fakeKill,
        ),
        isFalse,
      );
      expect(
        terminateLinuxProcessGroupIfOwned(
          1,
          isLinuxOverride: true,
          getpgidOverride: (pid) => pid == 0 ? 1000 : 1,
          lastErrnoOverride: () => 0,
          killOverride: fakeKill,
        ),
        isFalse,
      );
      expect(sentSignals, isEmpty);

      // 4. getpgid returns -1 with EPERM (1), EINVAL (22), EACCES (13), or 0 -> refuses even with leaderExitedWithOpenPipes=true.
      for (final err in const <int>[1, 22, 0, 13]) {
        sentSignals.clear();
        expect(
          terminateLinuxProcessGroupIfOwned(
            4200,
            leaderExitedWithOpenPipes: true,
            isLinuxOverride: true,
            getpgidOverride: (pid) => pid == 0 ? 1000 : -1,
            lastErrnoOverride: () => err,
            killOverride: fakeKill,
          ),
          isFalse,
          reason: 'Must refuse ambiguous errno=$err on getpgid failure',
        );
        expect(sentSignals, isEmpty);
      }

      // 5. getpgid returns 0 or < -1 -> ambiguous, refuses to signal.
      for (final weird in const <int>[0, -2]) {
        sentSignals.clear();
        expect(
          terminateLinuxProcessGroupIfOwned(
            4200,
            leaderExitedWithOpenPipes: true,
            isLinuxOverride: true,
            getpgidOverride: (pid) => pid == 0 ? 1000 : weird,
            lastErrnoOverride: () => linuxErrnoEsrch,
            killOverride: fakeKill,
          ),
          isFalse,
        );
        expect(sentSignals, isEmpty);
      }

      // 6. getpgid returns -1 with ESRCH (3) WITHOUT leaderExitedWithOpenPipes -> refuses to signal.
      sentSignals.clear();
      expect(
        terminateLinuxProcessGroupIfOwned(
          4200,
          leaderExitedWithOpenPipes: false,
          isLinuxOverride: true,
          getpgidOverride: (pid) => pid == 0 ? 1000 : -1,
          lastErrnoOverride: () => linuxErrnoEsrch,
          killOverride: fakeKill,
        ),
        isFalse,
      );
      expect(sentSignals, isEmpty);

      // 7. getpgid returns -1 with ESRCH (3) WITH leaderExitedWithOpenPipes=true -> controlled post-exit cleanup.
      sentSignals.clear();
      expect(
        terminateLinuxProcessGroupIfOwned(
          4200,
          leaderExitedWithOpenPipes: true,
          isLinuxOverride: true,
          getpgidOverride: (pid) => pid == 0 ? 1000 : -1,
          lastErrnoOverride: () => linuxErrnoEsrch,
          killOverride: fakeKill,
        ),
        isTrue,
      );
      expect(sentSignals, <(int, int)>[(-4200, 9)]);
    });

    test('handles missing binary, non-executable file, and repeated timeouts with stable FDs', () async {
      final tmpDir = await Directory.systemTemp.createTemp('pulse_x_sec003_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final nonExec = File('${tmpDir.path}/not_exec');
      await nonExec.writeAsString('#!/bin/sh\necho hi\n');
      await Process.run('/bin/chmod', <String>['0644', nonExec.path]);

      final runner = const IoCommandRunner();

      final missing = await runner.run(
        '/nonexistent_pulse_x_binary_xyz',
        const <String>[],
      );
      expect(missing.executableNotFound, isTrue);

      final denied = await runner.run(nonExec.path, const <String>[]);
      expect(denied.permissionDenied, isTrue);

      int countFds() => Directory('/proc/self/fd').listSync().length;
      final beforeFds = countFds();
      for (var i = 0; i < 4; i++) {
        final r = await runner.run('/bin/sleep', const <String>[
          '2',
        ], timeout: const Duration(milliseconds: 60));
        expect(r.timedOut, isTrue);
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final afterFds = countFds();
      expect(
        afterFds - beforeFds,
        lessThanOrEqualTo(4),
        reason: 'Repeated timeouts must not leak file descriptors',
      );
    });
  });

  group('PX-SEC-006: Hardened executable resolution', () {
    test('ignores relative PATH, skips non-executable, prefers trusted paths for core tools, and detects removal', () async {
      final tmpDir = await Directory.systemTemp.createTemp('pulse_x_sec006_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final dirA = Directory('${tmpDir.path}/dirA')..createSync();
      final dirB = Directory('${tmpDir.path}/dirB')..createSync();

      // Non-executable stub in dirA, valid executable in dirB.
      final badCli = File('${dirA.path}/custom_cli_px')
        ..writeAsStringSync('#!/bin/sh\necho bad\n');
      await Process.run('/bin/chmod', <String>['0644', badCli.path]);

      final goodCli = File('${dirB.path}/custom_cli_px')
        ..writeAsStringSync('#!/bin/sh\necho good\n');
      await Process.run('/bin/chmod', <String>['0755', goodCli.path]);

      // Fake `df` in dirB must NOT override system `/usr/bin/df` or `/bin/df`.
      final fakeDf = File('${dirB.path}/df')
        ..writeAsStringSync('#!/bin/sh\necho HIJACKED\n');
      await Process.run('/bin/chmod', <String>['0755', fakeDf.path]);

      final runner = IoCommandRunner(
        environmentOverride: <String, String>{
          'PATH': '.:${dirA.path}:${dirB.path}:/usr/bin:/bin',
          'HOME': tmpDir.path,
        },
      );

      // Should skip relative '.' and non-executable dirA, selecting dirB.
      final resolvedCli = await runner.findExecutable('custom_cli_px');
      expect(resolvedCli, goodCli.path);
      final res = await runner.run('custom_cli_px', const <String>[]);
      expect(res.isSuccess, isTrue);
      expect(res.stdout.trim(), 'good');

      // Removing the binary between samples must be noticed immediately (no stale cache).
      await goodCli.delete();
      final afterRemoval = await runner.findExecutable('custom_cli_px');
      expect(afterRemoval, isNull);

      // Core tool `df` must resolve from trusted system directories, NOT dirB.
      final resolvedDf = await runner.findExecutable('df');
      expect(resolvedDf, isNotNull);
      expect(resolvedDf, isNot(fakeDf.path));
    });
  });

  group('PX-REL-002: Hung polls transition old values to stale without blocking core', () {
    test('ages hung GPU/service reading to stale while core continues, and recovers cleanly', () async {
      final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
      var gpuHang = false;
      final hungGpuCompleter = Completer<GpuSample>();
      var gpuCalls = 0;

      final files = FakeFileReader(<String, String>{
        '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
        '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 0 kB\nSwapFree: 0 kB\n',
        '/etc/os-release': 'PRETTY_NAME="Test Linux"\n',
        '/proc/uptime': '100.0 0.0\n',
      });

      final linuxSet = TelemetryProviderFactory.create(
        operatingSystemOverride: 'linux',
        clock: clock,
        fileReader: files,
        commandRunner: FakeCommandRunner(
          (_, _) async =>
              const CommandResult(exitCode: 0, stdout: '', stderr: ''),
        ),
      );

      final customProviders = TelemetryProviderSet(
        platformName: 'linux',
        isSupported: true,
        cpu: linuxSet.cpu,
        memory: linuxSet.memory,
        gpu: _ControllableGpuProvider(() {
          gpuCalls++;
          if (gpuHang) return hungGpuCompleter.future;
          return Future<GpuSample>.value(
            GpuSample(
              devices: <GpuDeviceSample>[
                GpuDeviceSample(
                  id: 'card0',
                  name: 'Test GPU',
                  vendor: 'AMD',
                  driver: 'amdgpu',
                  isIntegrated: false,
                  utilization: Measurement<double>.valid(
                    value: 42.0,
                    unit: '%',
                    source: 'sysfs',
                    observedAt: clock.now(),
                  ),
                  temperatureCelsius: Measurement<double>.unavailable(
                    unit: '°C',
                    source: 'sysfs',
                    observedAt: clock.now(),
                  ),
                  vramUsedBytes: null,
                  vramTotalBytes: null,
                  vramPercent: null,
                  vramLabel: 'Dedicated VRAM',
                  source: 'sysfs',
                  observedAt: clock.now(),
                  status: MetricStatus.valid,
                ),
              ],
              selectedDeviceId: 'card0',
              source: 'sysfs',
              observedAt: clock.now(),
              status: MetricStatus.valid,
            ),
          );
        }),
        storage: linuxSet.storage,
        diskIo: linuxSet.diskIo,
        network: linuxSet.network,
        systemInfo: linuxSet.systemInfo,
      );

      final coordinator = SamplingCoordinator(
        providers: customProviders,
        clock: clock,
        coreInterval: const Duration(seconds: 1),
        hardwareInterval: const Duration(seconds: 2),
      );
      addTearDown(coordinator.dispose);

      // First valid sample.
      await coordinator.sampleHardwareNow();
      expect(coordinator.snapshot.value.gpu.status, MetricStatus.valid);
      expect(gpuCalls, 1);

      // Next poll hangs indefinitely.
      gpuHang = true;
      final hungPoll = coordinator.sampleHardwareNow();
      expect(gpuCalls, 2);

      // Advance clock past multiple hardware intervals (e.g. 10s > 3*2s).
      clock.advance(const Duration(seconds: 10));
      // Core updates continue uninterrupted AND subsequent hardware tick marks GPU stale!
      await coordinator.sampleCoreNow();
      await coordinator.sampleHardwareNow();

      expect(coordinator.snapshot.value.memory.status, MetricStatus.valid);
      expect(
        coordinator.snapshot.value.gpu.status,
        MetricStatus.stale,
        reason: 'Hung GPU collector must age previous valid sample to stale',
      );
      expect(gpuCalls, 2, reason: 'Must not spawn overlapping hung GPU polls');

      // Recovery: hung poll completes -> returns to valid without overlap.
      gpuHang = false;
      hungGpuCompleter.complete(
        GpuSample(
          devices: <GpuDeviceSample>[
            GpuDeviceSample(
              id: 'card0',
              name: 'Test GPU',
              vendor: 'AMD',
              driver: 'amdgpu',
              isIntegrated: false,
              utilization: Measurement<double>.valid(
                value: 55.0,
                unit: '%',
                source: 'sysfs',
                observedAt: clock.now(),
              ),
              temperatureCelsius: Measurement<double>.unavailable(
                unit: '°C',
                source: 'sysfs',
                observedAt: clock.now(),
              ),
              vramUsedBytes: null,
              vramTotalBytes: null,
              vramPercent: null,
              vramLabel: 'Dedicated VRAM',
              source: 'sysfs',
              observedAt: clock.now(),
              status: MetricStatus.valid,
            ),
          ],
          selectedDeviceId: 'card0',
          source: 'sysfs',
          observedAt: clock.now(),
          status: MetricStatus.valid,
        ),
      );
      await hungPoll;
      await Future<void>.delayed(Duration.zero);
      expect(coordinator.snapshot.value.gpu.status, MetricStatus.valid);
      expect(
        coordinator.snapshot.value.gpu.selectedDevice?.utilization.value,
        55.0,
      );
    });
  });

  group(
    'PX-REL-003: Swap baseline resets on suspend/resume and vmstat gaps',
    () {
      test('resets swap rate baseline after wall-clock suspend jump so first sample warms up', () async {
        final clock = FakeClock(DateTime.utc(2026, 12, 14, 12, 0, 0));
        final files = FakeFileReader(<String, String>{
          '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
          '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1000000 kB\n',
          '/proc/vmstat': 'pswpin 100\npswpout 200\n',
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

        // Establish baseline and valid swap rate.
        await coordinator.sampleCoreNow();
        clock.advance(const Duration(seconds: 1));
        files.files['/proc/vmstat'] = 'pswpin 110\npswpout 220\n';
        await coordinator.sampleCoreNow();
        expect(
          coordinator.snapshot.value.memory.swapInPagesPerSec?.status,
          MetricStatus.valid,
        );

        // Simulate suspend/resume: wall clock jumps +120s while monotonic advances 1s.
        clock.currentNow = clock.currentNow.add(const Duration(seconds: 120));
        clock.elapsed += const Duration(seconds: 1);
        files.files['/proc/vmstat'] = 'pswpin 5000\npswpout 9000\n';

        await coordinator.sampleCoreNow();
        expect(
          coordinator.snapshot.value.memory.swapInPagesPerSec?.status,
          MetricStatus.warmingUp,
          reason: 'Swap rate must reset and rewarm after suspend/resume gap',
        );
      });
    },
  );
}

class _ControllableGpuProvider implements GpuTelemetryProvider {
  _ControllableGpuProvider(this._fn);
  final Future<GpuSample> Function() _fn;
  @override
  bool get isSupported => true;
  @override
  void selectDevice(String? deviceId) {}
  @override
  Future<GpuSample> sample() => _fn();
  @override
  void dispose() {}
}

class _RecordingFakeProcess implements Process {
  final Completer<int> _exitCompleter = Completer<int>();
  final List<ProcessSignal> killSignals = <ProcessSignal>[];
  bool stdinClosed = false;
  bool exitCodeObserved = false;

  @override
  Future<int> get exitCode {
    exitCodeObserved = true;
    return _exitCompleter.future;
  }

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killSignals.add(signal);
    if (!_exitCompleter.isCompleted) {
      _exitCompleter.complete(-9);
    }
    return true;
  }

  @override
  int get pid => 999999;

  @override
  IOSink get stdin => _RecordingNullSink(() => stdinClosed = true);

  @override
  Stream<List<int>> get stderr => const Stream<List<int>>.empty();

  @override
  Stream<List<int>> get stdout => const Stream<List<int>>.empty();
}

class _RecordingNullSink implements IOSink {
  _RecordingNullSink(this._onClose);
  final void Function() _onClose;

  @override
  Future<void> close() async => _onClose();

  @override
  Future<void> get done => Future<void>.value();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

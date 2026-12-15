import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/core/models/metric_status.dart';
import 'package:pulse_x/core/models/telemetry_models.dart';
import 'package:pulse_x/core/providers/telemetry_providers.dart';
import 'package:pulse_x/core/sampling/sampling_coordinator.dart';

import '../helpers/fakes.dart';

class _SlowCpuProvider implements CpuTelemetryProvider {
  _SlowCpuProvider(this._onSample);
  final Future<CpuSample> Function() _onSample;
  int callCount = 0;
  bool disposed = false;

  @override
  bool get isSupported => true;

  @override
  void setSensorRefreshInterval(Duration interval) {}

  @override
  Future<CpuSample> sample() {
    callCount++;
    return _onSample();
  }

  @override
  void resetBaseline() {}

  @override
  void dispose() => disposed = true;
}

class _SimpleMemoryProvider implements MemoryTelemetryProvider {
  _SimpleMemoryProvider(this._sample);
  final MemorySample Function() _sample;
  bool disposed = false;

  @override
  bool get isSupported => true;

  @override
  Future<MemorySample> sample() async => _sample();

  @override
  void resetBaseline() {}

  @override
  void dispose() => disposed = true;
}

class _SimpleStorageProvider implements StorageTelemetryProvider {
  _SimpleStorageProvider(this._sample);
  final StorageSample Function() _sample;
  bool _includeEfi = false;
  bool disposed = false;

  @override
  bool get isSupported => true;

  @override
  bool get includeEfiPartitions => _includeEfi;

  @override
  void setIncludeEfiPartitions(bool include) => _includeEfi = include;

  @override
  Future<StorageSample> sample() async => _sample();

  @override
  void dispose() => disposed = true;
}

class _SimpleGpuProvider implements GpuTelemetryProvider {
  _SimpleGpuProvider(this._clock);
  final FakeClock _clock;
  bool disposed = false;

  @override
  bool get isSupported => true;

  @override
  void selectDevice(String? deviceId) {}

  @override
  Future<GpuSample> sample() async =>
      GpuSample.initial(_clock.now(), source: 'test');

  @override
  void dispose() => disposed = true;
}

class _SimpleDiskIoProvider implements DiskIoTelemetryProvider {
  _SimpleDiskIoProvider(this._clock);
  final FakeClock _clock;
  bool disposed = false;

  @override
  bool get isSupported => true;

  @override
  Future<DiskIoSample> sample() async =>
      DiskIoSample.initial(_clock.now(), source: 'test');

  @override
  void resetBaseline() {}

  @override
  void dispose() => disposed = true;
}

class _SimpleNetworkProvider implements NetworkTelemetryProvider {
  _SimpleNetworkProvider(this._clock);
  final FakeClock _clock;
  bool disposed = false;

  @override
  bool get isSupported => true;

  @override
  void selectInterface(String? interfaceName) {}

  @override
  Future<NetworkSample> sample() async =>
      NetworkSample.initial(_clock.now(), source: 'test');

  @override
  void resetBaseline() {}

  @override
  void dispose() => disposed = true;
}

class _SimpleSystemInfoProvider implements SystemInfoProvider {
  _SimpleSystemInfoProvider(this._sample);
  final SystemInfoSample Function() _sample;
  bool disposed = false;

  @override
  bool get isSupported => true;

  @override
  Future<SystemInfoSample> sample() async => _sample();

  @override
  void dispose() => disposed = true;
}

void main() {
  group('T07: SamplingCoordinator', () {
    test('enforces in-flight guard and isolates collector failures', () async {
      final clock = FakeClock(DateTime(2026, 12, 12, 12, 0, 0));
      final cpuCompleter = Completer<CpuSample>();

      final cpuProvider = _SlowCpuProvider(() => cpuCompleter.future);
      final memoryProvider = _SimpleMemoryProvider(() {
        return MemorySample(
          totalBytes: 1000,
          usedBytes: 400,
          availableBytes: 600,
          usedPercent: Measurement<double>.valid(
            value: 40.0,
            unit: '%',
            source: 'test',
            observedAt: clock.now(),
          ),
          swapTotalBytes: 0,
          swapUsedBytes: 0,
          swapPercent: null,
          source: 'test',
          observedAt: clock.now(),
          status: MetricStatus.valid,
        );
      });
      final storageProvider = _SimpleStorageProvider(() {
        throw StateError('Simulated storage failure');
      });
      final sysProvider = _SimpleSystemInfoProvider(() {
        return SystemInfoSample(
          osName: 'Test Linux',
          kernelVersion: '7.0.0',
          hostname: 'host',
          uptime: Measurement<Duration>.valid(
            value: const Duration(hours: 2),
            unit: 'duration',
            source: 'test',
            observedAt: clock.now(),
          ),
          source: 'test',
          observedAt: clock.now(),
          status: MetricStatus.valid,
        );
      });

      final gpuProvider = _SimpleGpuProvider(clock);
      final diskIoProvider = _SimpleDiskIoProvider(clock);
      final networkProvider = _SimpleNetworkProvider(clock);

      final coordinator = SamplingCoordinator(
        providers: TelemetryProviderSet(
          platformName: 'linux',
          isSupported: true,
          cpu: cpuProvider,
          memory: memoryProvider,
          gpu: gpuProvider,
          storage: storageProvider,
          diskIo: diskIoProvider,
          network: networkProvider,
          systemInfo: sysProvider,
        ),
        clock: clock,
      );

      // Start two overlapping core polls while CPU is still in-flight.
      final firstPoll = coordinator.sampleCoreNow();
      final secondPoll = coordinator.sampleCoreNow();
      expect(cpuProvider.callCount, 1);

      // Storage failure is isolated and does not crash or block memory/system.
      await coordinator.sampleStorageNow();
      expect(coordinator.snapshot.value.storage.status, MetricStatus.error);
      expect(coordinator.snapshot.value.memory.status, MetricStatus.valid);
      expect(coordinator.snapshot.value.systemInfo.status, MetricStatus.valid);

      cpuCompleter.complete(
        CpuSample(
          utilization: Measurement<double>.valid(
            value: 33.5,
            unit: '%',
            source: 'test',
            observedAt: clock.now(),
          ),
          logicalCores: 4,
          modelName: 'Test CPU',
          idleConvention: 'idle + iowait',
        ),
      );
      await Future.wait<void>(<Future<void>>[firstPoll, secondPoll]);

      expect(
        coordinator.snapshot.value.cpu.utilization.status,
        MetricStatus.valid,
      );
      expect(coordinator.snapshot.value.cpu.utilization.value, 33.5);

      coordinator.dispose();
      expect(coordinator.isDisposed, isTrue);
      expect(cpuProvider.disposed, isTrue);
      expect(memoryProvider.disposed, isTrue);
      expect(storageProvider.disposed, isTrue);
      expect(sysProvider.disposed, isTrue);
    });
  });
}

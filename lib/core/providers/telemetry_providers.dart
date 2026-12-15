import '../models/telemetry_models.dart';
import 'io_abstractions.dart';

/// Typed provider interface for CPU telemetry (utilization, sensors, clock).
abstract interface class CpuTelemetryProvider {
  bool get isSupported;
  void setSensorRefreshInterval(Duration interval);
  Future<CpuSample> sample();
  void resetBaseline();
  void dispose();
}

/// Typed provider interface for memory, swap capacity, and swap activity.
abstract interface class MemoryTelemetryProvider {
  bool get isSupported;
  Future<MemorySample> sample();
  void resetBaseline();
  void dispose();
}

/// Typed provider interface for GPU discovery and telemetry.
abstract interface class GpuTelemetryProvider {
  bool get isSupported;
  void selectDevice(String? deviceId);
  Future<GpuSample> sample();
  void dispose();
}

/// Typed provider interface for local filesystem capacity telemetry.
abstract interface class StorageTelemetryProvider {
  bool get isSupported;
  bool get includeEfiPartitions;
  void setIncludeEfiPartitions(bool include);
  Future<StorageSample> sample();
  void dispose();
}

/// Typed provider interface for physical disk read/write throughput.
abstract interface class DiskIoTelemetryProvider {
  bool get isSupported;
  Future<DiskIoSample> sample();
  void resetBaseline();
  void dispose();
}

/// Typed provider interface for network interface throughput.
abstract interface class NetworkTelemetryProvider {
  bool get isSupported;
  void selectInterface(String? interfaceName);
  Future<NetworkSample> sample();
  void resetBaseline();
  void dispose();
}

/// Typed provider interface for basic system identity and uptime.
abstract interface class SystemInfoProvider {
  bool get isSupported;
  Future<SystemInfoSample> sample();
  void dispose();
}

/// Platform telemetry bundle split by collector responsibility.
class TelemetryProviderSet {
  const TelemetryProviderSet({
    required this.platformName,
    required this.isSupported,
    required this.cpu,
    required this.memory,
    required this.gpu,
    required this.storage,
    required this.diskIo,
    required this.network,
    required this.systemInfo,
  });

  final String platformName;
  final bool isSupported;
  final CpuTelemetryProvider cpu;
  final MemoryTelemetryProvider memory;
  final GpuTelemetryProvider gpu;
  final StorageTelemetryProvider storage;
  final DiskIoTelemetryProvider diskIo;
  final NetworkTelemetryProvider network;
  final SystemInfoProvider systemInfo;

  void dispose() {
    cpu.dispose();
    memory.dispose();
    gpu.dispose();
    storage.dispose();
    diskIo.dispose();
    network.dispose();
    systemInfo.dispose();
  }
}

/// Explicit unsupported provider set for platforms not yet implemented.
///
/// Never returns Linux data or synthetic numbers.
class UnsupportedTelemetryProviderSet extends TelemetryProviderSet {
  UnsupportedTelemetryProviderSet({
    required super.platformName,
    required Clock clock,
  }) : super(
         isSupported: false,
         cpu: _UnsupportedCpuProvider(platformName, clock),
         memory: _UnsupportedMemoryProvider(platformName, clock),
         gpu: _UnsupportedGpuProvider(platformName, clock),
         storage: _UnsupportedStorageProvider(platformName, clock),
         diskIo: _UnsupportedDiskIoProvider(platformName, clock),
         network: _UnsupportedNetworkProvider(platformName, clock),
         systemInfo: _UnsupportedSystemInfoProvider(platformName, clock),
       );
}

class _UnsupportedCpuProvider implements CpuTelemetryProvider {
  const _UnsupportedCpuProvider(this._platformName, this._clock);
  final String _platformName;
  final Clock _clock;

  @override
  bool get isSupported => false;

  @override
  void setSensorRefreshInterval(Duration interval) {}

  @override
  Future<CpuSample> sample() async =>
      CpuSample.unsupported(_clock.now(), platformName: _platformName);

  @override
  void resetBaseline() {}

  @override
  void dispose() {}
}

class _UnsupportedMemoryProvider implements MemoryTelemetryProvider {
  const _UnsupportedMemoryProvider(this._platformName, this._clock);
  final String _platformName;
  final Clock _clock;

  @override
  bool get isSupported => false;

  @override
  Future<MemorySample> sample() async =>
      MemorySample.unsupported(_clock.now(), platformName: _platformName);

  @override
  void resetBaseline() {}

  @override
  void dispose() {}
}

class _UnsupportedGpuProvider implements GpuTelemetryProvider {
  const _UnsupportedGpuProvider(this._platformName, this._clock);
  final String _platformName;
  final Clock _clock;

  @override
  bool get isSupported => false;

  @override
  void selectDevice(String? deviceId) {}

  @override
  Future<GpuSample> sample() async =>
      GpuSample.unsupported(_clock.now(), platformName: _platformName);

  @override
  void dispose() {}
}

class _UnsupportedStorageProvider implements StorageTelemetryProvider {
  _UnsupportedStorageProvider(this._platformName, this._clock);
  final String _platformName;
  final Clock _clock;
  bool _includeEfi = false;

  @override
  bool get isSupported => false;

  @override
  bool get includeEfiPartitions => _includeEfi;

  @override
  void setIncludeEfiPartitions(bool include) => _includeEfi = include;

  @override
  Future<StorageSample> sample() async =>
      StorageSample.unsupported(_clock.now(), platformName: _platformName);

  @override
  void dispose() {}
}

class _UnsupportedDiskIoProvider implements DiskIoTelemetryProvider {
  const _UnsupportedDiskIoProvider(this._platformName, this._clock);
  final String _platformName;
  final Clock _clock;

  @override
  bool get isSupported => false;

  @override
  Future<DiskIoSample> sample() async =>
      DiskIoSample.unsupported(_clock.now(), platformName: _platformName);

  @override
  void resetBaseline() {}

  @override
  void dispose() {}
}

class _UnsupportedNetworkProvider implements NetworkTelemetryProvider {
  const _UnsupportedNetworkProvider(this._platformName, this._clock);
  final String _platformName;
  final Clock _clock;

  @override
  bool get isSupported => false;

  @override
  void selectInterface(String? interfaceName) {}

  @override
  Future<NetworkSample> sample() async =>
      NetworkSample.unsupported(_clock.now(), platformName: _platformName);

  @override
  void resetBaseline() {}

  @override
  void dispose() {}
}

class _UnsupportedSystemInfoProvider implements SystemInfoProvider {
  const _UnsupportedSystemInfoProvider(this._platformName, this._clock);
  final String _platformName;
  final Clock _clock;

  @override
  bool get isSupported => false;

  @override
  Future<SystemInfoSample> sample() async =>
      SystemInfoSample.unsupported(_clock.now(), platformName: _platformName);

  @override
  void dispose() {}
}

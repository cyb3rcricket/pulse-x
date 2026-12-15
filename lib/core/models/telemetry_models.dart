import 'metric_status.dart';
import 'service_models.dart';

/// Normalized CPU telemetry sample.
///
/// Percentages are normalized to 0..100, temperatures to Celsius, frequencies
/// to Hz.
class CpuSample {
  const CpuSample({
    required this.utilization,
    required this.logicalCores,
    required this.modelName,
    required this.idleConvention,
    this.temperatureCelsius,
    this.temperatureSensorLabel,
    this.clockFrequencyHz,
    this.clockLabel,
  });

  factory CpuSample.initial(DateTime now, {String source = 'pending'}) {
    return CpuSample(
      utilization: Measurement<double>.warmingUp(
        unit: '%',
        source: source,
        observedAt: now,
        diagnostic: 'Waiting for baseline CPU sample',
      ),
      logicalCores: null,
      modelName: null,
      idleConvention: 'idle = idle + iowait; guest excluded',
      temperatureCelsius: Measurement<double>.warmingUp(
        unit: 'C',
        source: source,
        observedAt: now,
      ),
      clockFrequencyHz: Measurement<double>.warmingUp(
        unit: 'Hz',
        source: source,
        observedAt: now,
      ),
    );
  }

  factory CpuSample.unsupported(DateTime now, {required String platformName}) {
    return CpuSample(
      utilization: Measurement<double>.unsupported(
        unit: '%',
        source: 'platform:$platformName',
        observedAt: now,
        diagnostic: 'CPU telemetry is not implemented for $platformName',
      ),
      logicalCores: null,
      modelName: null,
      idleConvention: 'unsupported',
      temperatureCelsius: Measurement<double>.unsupported(
        unit: 'C',
        source: 'platform:$platformName',
        observedAt: now,
      ),
      clockFrequencyHz: Measurement<double>.unsupported(
        unit: 'Hz',
        source: 'platform:$platformName',
        observedAt: now,
      ),
    );
  }

  final Measurement<double> utilization;
  final int? logicalCores;
  final String? modelName;
  final String idleConvention;
  final Measurement<double>? temperatureCelsius;
  final String? temperatureSensorLabel;
  final Measurement<double>? clockFrequencyHz;
  final String? clockLabel;

  CpuSample markStale({required DateTime at, String? diagnostic}) {
    return CpuSample(
      utilization: utilization.markStale(at: at, diagnostic: diagnostic),
      logicalCores: logicalCores,
      modelName: modelName,
      idleConvention: idleConvention,
      temperatureCelsius: temperatureCelsius?.markStale(
        at: at,
        diagnostic: diagnostic,
      ),
      temperatureSensorLabel: temperatureSensorLabel,
      clockFrequencyHz: clockFrequencyHz?.markStale(
        at: at,
        diagnostic: diagnostic,
      ),
      clockLabel: clockLabel,
    );
  }
}

/// Normalized memory, swap capacity, and swap activity sample (bytes internally).
class MemorySample {
  const MemorySample({
    required this.totalBytes,
    required this.usedBytes,
    required this.availableBytes,
    required this.usedPercent,
    required this.swapTotalBytes,
    required this.swapUsedBytes,
    required this.swapPercent,
    required this.source,
    required this.observedAt,
    required this.status,
    this.swapInPagesPerSec,
    this.swapOutPagesPerSec,
    this.diagnostic,
  });

  factory MemorySample.initial(DateTime now, {String source = 'pending'}) {
    return MemorySample(
      totalBytes: null,
      usedBytes: null,
      availableBytes: null,
      usedPercent: Measurement<double>.warmingUp(
        unit: '%',
        source: source,
        observedAt: now,
        diagnostic: 'Waiting for memory sample',
      ),
      swapTotalBytes: null,
      swapUsedBytes: null,
      swapPercent: null,
      source: source,
      observedAt: now,
      status: MetricStatus.warmingUp,
      diagnostic: 'Waiting for memory sample',
    );
  }

  factory MemorySample.unsupported(
    DateTime now, {
    required String platformName,
  }) {
    return MemorySample(
      totalBytes: null,
      usedBytes: null,
      availableBytes: null,
      usedPercent: Measurement<double>.unsupported(
        unit: '%',
        source: 'platform:$platformName',
        observedAt: now,
        diagnostic: 'Memory telemetry is not implemented for $platformName',
      ),
      swapTotalBytes: null,
      swapUsedBytes: null,
      swapPercent: null,
      source: 'platform:$platformName',
      observedAt: now,
      status: MetricStatus.unsupported,
      diagnostic: 'Memory telemetry is not implemented for $platformName',
    );
  }

  final int? totalBytes;
  final int? usedBytes;
  final int? availableBytes;
  final Measurement<double> usedPercent;
  final int? swapTotalBytes;
  final int? swapUsedBytes;
  final double? swapPercent;
  final Measurement<double>? swapInPagesPerSec;
  final Measurement<double>? swapOutPagesPerSec;
  final String source;
  final DateTime observedAt;
  final MetricStatus status;
  final String? diagnostic;

  bool get swapDisabled => swapTotalBytes == 0;

  MemorySample markStale({required DateTime at, String? diagnostic}) {
    return MemorySample(
      totalBytes: totalBytes,
      usedBytes: usedBytes,
      availableBytes: availableBytes,
      usedPercent: usedPercent.markStale(at: at, diagnostic: diagnostic),
      swapTotalBytes: swapTotalBytes,
      swapUsedBytes: swapUsedBytes,
      swapPercent: swapPercent,
      swapInPagesPerSec: swapInPagesPerSec?.markStale(
        at: at,
        diagnostic: diagnostic,
      ),
      swapOutPagesPerSec: swapOutPagesPerSec?.markStale(
        at: at,
        diagnostic: diagnostic,
      ),
      source: source,
      observedAt: observedAt,
      status: status == MetricStatus.valid ? MetricStatus.stale : status,
      diagnostic: diagnostic ?? this.diagnostic,
    );
  }
}

/// Normalized telemetry for a single discovered GPU device.
class GpuDeviceSample {
  const GpuDeviceSample({
    required this.id,
    required this.name,
    required this.vendor,
    required this.driver,
    required this.isIntegrated,
    required this.utilization,
    required this.temperatureCelsius,
    required this.vramUsedBytes,
    required this.vramTotalBytes,
    required this.vramPercent,
    required this.vramLabel,
    required this.source,
    required this.observedAt,
    required this.status,
    this.temperatureLabel,
    this.diagnostic,
  });

  final String id;
  final String name;
  final String vendor;
  final String driver;
  final bool isIntegrated;
  final Measurement<double> utilization;
  final Measurement<double> temperatureCelsius;
  final String? temperatureLabel;
  final int? vramUsedBytes;
  final int? vramTotalBytes;
  final double? vramPercent;
  final String vramLabel;
  final String source;
  final DateTime observedAt;
  final MetricStatus status;
  final String? diagnostic;

  GpuDeviceSample markStale({required DateTime at, String? diagnostic}) {
    return GpuDeviceSample(
      id: id,
      name: name,
      vendor: vendor,
      driver: driver,
      isIntegrated: isIntegrated,
      utilization: utilization.markStale(at: at, diagnostic: diagnostic),
      temperatureCelsius: temperatureCelsius.markStale(
        at: at,
        diagnostic: diagnostic,
      ),
      temperatureLabel: temperatureLabel,
      vramUsedBytes: vramUsedBytes,
      vramTotalBytes: vramTotalBytes,
      vramPercent: vramPercent,
      vramLabel: vramLabel,
      source: source,
      observedAt: observedAt,
      status: status == MetricStatus.valid ? MetricStatus.stale : status,
      diagnostic: diagnostic ?? this.diagnostic,
    );
  }
}

/// Collection of discovered GPU devices and current selection.
class GpuSample {
  const GpuSample({
    required this.devices,
    required this.selectedDeviceId,
    required this.source,
    required this.observedAt,
    required this.status,
    this.diagnostic,
  });

  factory GpuSample.initial(DateTime now, {String source = 'pending'}) {
    return GpuSample(
      devices: const <GpuDeviceSample>[],
      selectedDeviceId: null,
      source: source,
      observedAt: now,
      status: MetricStatus.warmingUp,
      diagnostic: 'Discovering graphics devices',
    );
  }

  factory GpuSample.unsupported(DateTime now, {required String platformName}) {
    return GpuSample(
      devices: const <GpuDeviceSample>[],
      selectedDeviceId: null,
      source: 'platform:$platformName',
      observedAt: now,
      status: MetricStatus.unsupported,
      diagnostic: 'GPU telemetry is not implemented for $platformName',
    );
  }

  final List<GpuDeviceSample> devices;
  final String? selectedDeviceId;
  final String source;
  final DateTime observedAt;
  final MetricStatus status;
  final String? diagnostic;

  GpuDeviceSample? get selectedDevice {
    if (devices.isEmpty) return null;
    if (selectedDeviceId != null) {
      for (final d in devices) {
        if (d.id == selectedDeviceId) return d;
      }
    }
    return devices.first;
  }

  GpuSample markStale({required DateTime at, String? diagnostic}) {
    return GpuSample(
      devices: devices
          .map((d) => d.markStale(at: at, diagnostic: diagnostic))
          .toList(growable: false),
      selectedDeviceId: selectedDeviceId,
      source: source,
      observedAt: observedAt,
      status: status == MetricStatus.valid ? MetricStatus.stale : status,
      diagnostic: diagnostic ?? this.diagnostic,
    );
  }
}

/// Normalized network throughput sample (bytes/second internally).
class NetworkSample {
  const NetworkSample({
    required this.interfaceName,
    required this.availableInterfaces,
    required this.rxBytesPerSec,
    required this.txBytesPerSec,
    required this.source,
    required this.observedAt,
    required this.status,
    this.diagnostic,
  });

  factory NetworkSample.initial(DateTime now, {String source = 'pending'}) {
    return NetworkSample(
      interfaceName: null,
      availableInterfaces: const <String>[],
      rxBytesPerSec: Measurement<double>.warmingUp(
        unit: 'B/s',
        source: source,
        observedAt: now,
      ),
      txBytesPerSec: Measurement<double>.warmingUp(
        unit: 'B/s',
        source: source,
        observedAt: now,
      ),
      source: source,
      observedAt: now,
      status: MetricStatus.warmingUp,
      diagnostic: 'Waiting for baseline network sample',
    );
  }

  factory NetworkSample.unsupported(
    DateTime now, {
    required String platformName,
  }) {
    return NetworkSample(
      interfaceName: null,
      availableInterfaces: const <String>[],
      rxBytesPerSec: Measurement<double>.unsupported(
        unit: 'B/s',
        source: 'platform:$platformName',
        observedAt: now,
      ),
      txBytesPerSec: Measurement<double>.unsupported(
        unit: 'B/s',
        source: 'platform:$platformName',
        observedAt: now,
      ),
      source: 'platform:$platformName',
      observedAt: now,
      status: MetricStatus.unsupported,
      diagnostic: 'Network telemetry is not implemented for $platformName',
    );
  }

  final String? interfaceName;
  final List<String> availableInterfaces;
  final Measurement<double> rxBytesPerSec;
  final Measurement<double> txBytesPerSec;
  final String source;
  final DateTime observedAt;
  final MetricStatus status;
  final String? diagnostic;

  NetworkSample markStale({required DateTime at, String? diagnostic}) {
    return NetworkSample(
      interfaceName: interfaceName,
      availableInterfaces: availableInterfaces,
      rxBytesPerSec: rxBytesPerSec.markStale(at: at, diagnostic: diagnostic),
      txBytesPerSec: txBytesPerSec.markStale(at: at, diagnostic: diagnostic),
      source: source,
      observedAt: observedAt,
      status: status == MetricStatus.valid ? MetricStatus.stale : status,
      diagnostic: diagnostic ?? this.diagnostic,
    );
  }
}

/// Normalized physical disk I/O throughput sample (bytes/second internally).
class DiskIoSample {
  const DiskIoSample({
    required this.devices,
    required this.readBytesPerSec,
    required this.writeBytesPerSec,
    required this.isActive,
    required this.source,
    required this.observedAt,
    required this.status,
    this.diagnostic,
  });

  factory DiskIoSample.initial(DateTime now, {String source = 'pending'}) {
    return DiskIoSample(
      devices: const <String>[],
      readBytesPerSec: Measurement<double>.warmingUp(
        unit: 'B/s',
        source: source,
        observedAt: now,
      ),
      writeBytesPerSec: Measurement<double>.warmingUp(
        unit: 'B/s',
        source: source,
        observedAt: now,
      ),
      isActive: false,
      source: source,
      observedAt: now,
      status: MetricStatus.warmingUp,
      diagnostic: 'Waiting for baseline disk I/O sample',
    );
  }

  factory DiskIoSample.unsupported(
    DateTime now, {
    required String platformName,
  }) {
    return DiskIoSample(
      devices: const <String>[],
      readBytesPerSec: Measurement<double>.unsupported(
        unit: 'B/s',
        source: 'platform:$platformName',
        observedAt: now,
      ),
      writeBytesPerSec: Measurement<double>.unsupported(
        unit: 'B/s',
        source: 'platform:$platformName',
        observedAt: now,
      ),
      isActive: false,
      source: 'platform:$platformName',
      observedAt: now,
      status: MetricStatus.unsupported,
      diagnostic: 'Disk I/O telemetry is not implemented for $platformName',
    );
  }

  final List<String> devices;
  final Measurement<double> readBytesPerSec;
  final Measurement<double> writeBytesPerSec;
  final bool isActive;
  final String source;
  final DateTime observedAt;
  final MetricStatus status;
  final String? diagnostic;

  DiskIoSample markStale({required DateTime at, String? diagnostic}) {
    return DiskIoSample(
      devices: devices,
      readBytesPerSec: readBytesPerSec.markStale(
        at: at,
        diagnostic: diagnostic,
      ),
      writeBytesPerSec: writeBytesPerSec.markStale(
        at: at,
        diagnostic: diagnostic,
      ),
      isActive: false,
      source: source,
      observedAt: observedAt,
      status: status == MetricStatus.valid ? MetricStatus.stale : status,
      diagnostic: diagnostic ?? this.diagnostic,
    );
  }
}

/// Normalized storage volume measurement (bytes internally).
class StorageVolume {
  const StorageVolume({
    required this.device,
    required this.mountPoint,
    required this.filesystemType,
    required this.totalBytes,
    required this.usedBytes,
    required this.availableBytes,
    required this.usedPercent,
    required this.semanticsNote,
  });

  final String device;
  final String mountPoint;
  final String filesystemType;
  final int totalBytes;
  final int usedBytes;
  final int availableBytes;
  final double? usedPercent;
  final String semanticsNote;
}

/// Collection of discovered local storage volumes.
class StorageSample {
  const StorageSample({
    required this.volumes,
    required this.source,
    required this.observedAt,
    required this.status,
    this.includeEfiPartitions = false,
    this.diagnostic,
  });

  factory StorageSample.initial(DateTime now, {String source = 'pending'}) {
    return StorageSample(
      volumes: const <StorageVolume>[],
      source: source,
      observedAt: now,
      status: MetricStatus.warmingUp,
      diagnostic: 'Waiting for storage sample',
    );
  }

  factory StorageSample.unsupported(
    DateTime now, {
    required String platformName,
  }) {
    return StorageSample(
      volumes: const <StorageVolume>[],
      source: 'platform:$platformName',
      observedAt: now,
      status: MetricStatus.unsupported,
      diagnostic: 'Storage telemetry is not implemented for $platformName',
    );
  }

  final List<StorageVolume> volumes;
  final String source;
  final DateTime observedAt;
  final MetricStatus status;
  final bool includeEfiPartitions;
  final String? diagnostic;

  StorageSample markStale({required DateTime at, String? diagnostic}) {
    return StorageSample(
      volumes: volumes,
      source: source,
      observedAt: observedAt,
      status: status == MetricStatus.valid ? MetricStatus.stale : status,
      includeEfiPartitions: includeEfiPartitions,
      diagnostic: diagnostic ?? this.diagnostic,
    );
  }
}

/// Basic system identity and monotonic uptime sample.
class SystemInfoSample {
  const SystemInfoSample({
    required this.osName,
    required this.kernelVersion,
    required this.hostname,
    required this.uptime,
    required this.source,
    required this.observedAt,
    required this.status,
    this.diagnostic,
  });

  factory SystemInfoSample.initial(DateTime now, {String source = 'pending'}) {
    return SystemInfoSample(
      osName: null,
      kernelVersion: null,
      hostname: null,
      uptime: Measurement<Duration>.warmingUp(
        unit: 'duration',
        source: source,
        observedAt: now,
        diagnostic: 'Waiting for system info sample',
      ),
      source: source,
      observedAt: now,
      status: MetricStatus.warmingUp,
      diagnostic: 'Waiting for system info sample',
    );
  }

  factory SystemInfoSample.unsupported(
    DateTime now, {
    required String platformName,
  }) {
    return SystemInfoSample(
      osName: null,
      kernelVersion: null,
      hostname: null,
      uptime: Measurement<Duration>.unsupported(
        unit: 'duration',
        source: 'platform:$platformName',
        observedAt: now,
        diagnostic:
            'System info telemetry is not implemented for $platformName',
      ),
      source: 'platform:$platformName',
      observedAt: now,
      status: MetricStatus.unsupported,
      diagnostic: 'System info telemetry is not implemented for $platformName',
    );
  }

  final String? osName;
  final String? kernelVersion;
  final String? hostname;
  final Measurement<Duration> uptime;
  final String source;
  final DateTime observedAt;
  final MetricStatus status;
  final String? diagnostic;

  SystemInfoSample markStale({required DateTime at, String? diagnostic}) {
    return SystemInfoSample(
      osName: osName,
      kernelVersion: kernelVersion,
      hostname: hostname,
      uptime: uptime.markStale(at: at, diagnostic: diagnostic),
      source: source,
      observedAt: observedAt,
      status: status == MetricStatus.valid ? MetricStatus.stale : status,
      diagnostic: diagnostic ?? this.diagnostic,
    );
  }
}

/// Immutable snapshot published by the sampling coordinator to the UI.
class TelemetrySnapshot {
  const TelemetrySnapshot({
    required this.cpu,
    required this.memory,
    required this.gpu,
    required this.storage,
    required this.diskIo,
    required this.network,
    required this.systemInfo,
    required this.neural,
    required this.cpuHistory,
    required this.memoryHistory,
    required this.gpuHistory,
    required this.networkRxHistory,
    required this.networkTxHistory,
    required this.capturedAt,
    required this.platformName,
    required this.platformSupported,
  });

  factory TelemetrySnapshot.initial({
    required DateTime now,
    required String platformName,
    required bool platformSupported,
  }) {
    if (!platformSupported) {
      return TelemetrySnapshot(
        cpu: CpuSample.unsupported(now, platformName: platformName),
        memory: MemorySample.unsupported(now, platformName: platformName),
        gpu: GpuSample.unsupported(now, platformName: platformName),
        storage: StorageSample.unsupported(now, platformName: platformName),
        diskIo: DiskIoSample.unsupported(now, platformName: platformName),
        network: NetworkSample.unsupported(now, platformName: platformName),
        systemInfo: SystemInfoSample.unsupported(
          now,
          platformName: platformName,
        ),
        neural: NeuralSubsystemSnapshot.initial(now),
        cpuHistory: const <Measurement<double>>[],
        memoryHistory: const <Measurement<double>>[],
        gpuHistory: const <Measurement<double>>[],
        networkRxHistory: const <Measurement<double>>[],
        networkTxHistory: const <Measurement<double>>[],
        capturedAt: now,
        platformName: platformName,
        platformSupported: false,
      );
    }
    return TelemetrySnapshot(
      cpu: CpuSample.initial(now),
      memory: MemorySample.initial(now),
      gpu: GpuSample.initial(now),
      storage: StorageSample.initial(now),
      diskIo: DiskIoSample.initial(now),
      network: NetworkSample.initial(now),
      systemInfo: SystemInfoSample.initial(now),
      neural: NeuralSubsystemSnapshot.initial(now),
      cpuHistory: const <Measurement<double>>[],
      memoryHistory: const <Measurement<double>>[],
      gpuHistory: const <Measurement<double>>[],
      networkRxHistory: const <Measurement<double>>[],
      networkTxHistory: const <Measurement<double>>[],
      capturedAt: now,
      platformName: platformName,
      platformSupported: true,
    );
  }

  final CpuSample cpu;
  final MemorySample memory;
  final GpuSample gpu;
  final StorageSample storage;
  final DiskIoSample diskIo;
  final NetworkSample network;
  final SystemInfoSample systemInfo;
  final NeuralSubsystemSnapshot neural;
  final List<Measurement<double>> cpuHistory;
  final List<Measurement<double>> memoryHistory;
  final List<Measurement<double>> gpuHistory;
  final List<Measurement<double>> networkRxHistory;
  final List<Measurement<double>> networkTxHistory;
  final DateTime capturedAt;
  final String platformName;
  final bool platformSupported;

  TelemetrySnapshot copyWith({
    CpuSample? cpu,
    MemorySample? memory,
    GpuSample? gpu,
    StorageSample? storage,
    DiskIoSample? diskIo,
    NetworkSample? network,
    SystemInfoSample? systemInfo,
    NeuralSubsystemSnapshot? neural,
    List<Measurement<double>>? cpuHistory,
    List<Measurement<double>>? memoryHistory,
    List<Measurement<double>>? gpuHistory,
    List<Measurement<double>>? networkRxHistory,
    List<Measurement<double>>? networkTxHistory,
    DateTime? capturedAt,
  }) {
    return TelemetrySnapshot(
      cpu: cpu ?? this.cpu,
      memory: memory ?? this.memory,
      gpu: gpu ?? this.gpu,
      storage: storage ?? this.storage,
      diskIo: diskIo ?? this.diskIo,
      network: network ?? this.network,
      systemInfo: systemInfo ?? this.systemInfo,
      neural: neural ?? this.neural,
      cpuHistory: cpuHistory ?? this.cpuHistory,
      memoryHistory: memoryHistory ?? this.memoryHistory,
      gpuHistory: gpuHistory ?? this.gpuHistory,
      networkRxHistory: networkRxHistory ?? this.networkRxHistory,
      networkTxHistory: networkTxHistory ?? this.networkTxHistory,
      capturedAt: capturedAt ?? this.capturedAt,
      platformName: platformName,
      platformSupported: platformSupported,
    );
  }
}

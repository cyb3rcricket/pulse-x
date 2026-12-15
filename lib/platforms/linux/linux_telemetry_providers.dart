import '../../core/models/metric_status.dart';
import '../../core/models/telemetry_models.dart';
import '../../core/providers/io_abstractions.dart';
import '../../core/providers/telemetry_providers.dart';
import 'linux_hardware_parsers.dart';
import 'linux_hardware_providers.dart';
import 'linux_proc_parsers.dart';

/// Linux CPU telemetry collector reading `/proc/stat`, `/proc/cpuinfo`,
/// `/sys/class/hwmon` (temperature), and `cpufreq` (clock speed).
class LinuxCpuProvider implements CpuTelemetryProvider {
  LinuxCpuProvider({required this._fileReader, required this._clock});

  static const String _statPath = '/proc/stat';
  static const String _cpuInfoPath = '/proc/cpuinfo';
  static const String _hwmonRoot = '/sys/class/hwmon';
  static const String _cpuSysRoot = '/sys/devices/system/cpu';
  static const String _idleConvention = 'idle = idle + iowait; guest excluded';

  final FileReader _fileReader;
  final Clock _clock;

  Duration _sensorRefreshInterval = const Duration(seconds: 5);
  ProcStatCpuTotals? _previousTotals;
  bool _staticInfoLoaded = false;
  String? _modelName;
  int? _logicalCores;

  Duration? _lastSensorReadMono;
  Measurement<double>? _cachedTemp;
  String? _cachedTempLabel;
  Measurement<double>? _cachedClock;
  String? _cachedClockLabel;

  @override
  bool get isSupported => true;

  @override
  void setSensorRefreshInterval(Duration interval) {
    if (interval.inMilliseconds > 0) {
      _sensorRefreshInterval = interval;
    }
  }

  @override
  Future<CpuSample> sample() async {
    final now = _clock.now();
    await _ensureStaticInfoLoaded();
    await _refreshSensorsIfDue(now);

    final statText = await _fileReader.readAsStringIfExists(_statPath);
    if (statText == null) {
      _previousTotals = null;
      return CpuSample(
        utilization: Measurement<double>.unavailable(
          unit: '%',
          source: _statPath,
          observedAt: now,
          diagnostic: '/proc/stat is not readable',
        ),
        logicalCores: _logicalCores,
        modelName: _modelName,
        idleConvention: _idleConvention,
        temperatureCelsius: _cachedTemp,
        temperatureSensorLabel: _cachedTempLabel,
        clockFrequencyHz: _cachedClock,
        clockLabel: _cachedClockLabel,
      );
    }

    final current = parseProcStatCpu(statText);
    if (current == null) {
      _previousTotals = null;
      return CpuSample(
        utilization: Measurement<double>.error(
          unit: '%',
          source: _statPath,
          observedAt: now,
          diagnostic: 'Malformed aggregate cpu line in /proc/stat',
        ),
        logicalCores: _logicalCores,
        modelName: _modelName,
        idleConvention: _idleConvention,
        temperatureCelsius: _cachedTemp,
        temperatureSensorLabel: _cachedTempLabel,
        clockFrequencyHz: _cachedClock,
        clockLabel: _cachedClockLabel,
      );
    }

    final previous = _previousTotals;
    _previousTotals = current;

    if (previous == null) {
      return CpuSample(
        utilization: Measurement<double>.warmingUp(
          unit: '%',
          source: _statPath,
          observedAt: now,
          diagnostic: 'Baseline captured; waiting for next delta sample',
        ),
        logicalCores: _logicalCores,
        modelName: _modelName,
        idleConvention: _idleConvention,
        temperatureCelsius: _cachedTemp,
        temperatureSensorLabel: _cachedTempLabel,
        clockFrequencyHz: _cachedClock,
        clockLabel: _cachedClockLabel,
      );
    }

    final percent = computeCpuUtilizationPercent(previous, current);
    if (percent == null) {
      return CpuSample(
        utilization: Measurement<double>.unavailable(
          unit: '%',
          source: _statPath,
          observedAt: now,
          diagnostic:
              'Zero or reset CPU counter delta; baseline re-established',
        ),
        logicalCores: _logicalCores,
        modelName: _modelName,
        idleConvention: _idleConvention,
        temperatureCelsius: _cachedTemp,
        temperatureSensorLabel: _cachedTempLabel,
        clockFrequencyHz: _cachedClock,
        clockLabel: _cachedClockLabel,
      );
    }

    return CpuSample(
      utilization: Measurement<double>.valid(
        value: percent,
        unit: '%',
        source: _statPath,
        observedAt: now,
      ),
      logicalCores: _logicalCores,
      modelName: _modelName,
      idleConvention: _idleConvention,
      temperatureCelsius: _cachedTemp,
      temperatureSensorLabel: _cachedTempLabel,
      clockFrequencyHz: _cachedClock,
      clockLabel: _cachedClockLabel,
    );
  }

  Future<void> _ensureStaticInfoLoaded() async {
    if (_staticInfoLoaded) return;
    _staticInfoLoaded = true;
    final cpuInfo = await _fileReader.readAsStringIfExists(_cpuInfoPath);
    if (cpuInfo != null) {
      final parsed = parseProcCpuInfo(cpuInfo);
      _modelName = parsed.modelName;
      _logicalCores = parsed.logicalCores;
    }
  }

  Future<void> _refreshSensorsIfDue(DateTime now) async {
    final monoNow = _clock.monotonicElapsed();
    if (_lastSensorReadMono != null &&
        (monoNow - _lastSensorReadMono!) < _sensorRefreshInterval) {
      return;
    }
    _lastSensorReadMono = monoNow;

    await _readCpuTemperature(now);
    await _readCpuClock(now);
  }

  Future<void> _readCpuTemperature(DateTime now) async {
    const preferredDrivers = <String>[
      'k10temp',
      'zenpower',
      'coretemp',
      'cpu_thermal',
      'acpitz',
    ];
    final hwmonDirs = await _fileReader.listDirectory(_hwmonRoot);
    final byDriver = <String, String>{};

    for (final dir in hwmonDirs) {
      final name = (await _fileReader.readAsStringIfExists('$dir/name'))
          ?.trim()
          .toLowerCase();
      if (name != null && name.isNotEmpty) {
        byDriver.putIfAbsent(name, () => dir);
      }
    }

    for (final driver in preferredDrivers) {
      final dir = byDriver[driver];
      if (dir == null) continue;
      final raw = await _fileReader.readAsStringIfExists('$dir/temp1_input');
      if (raw == null) continue;
      final milliC = int.tryParse(raw.trim());
      if (milliC != null && milliC > 0) {
        final lbl = (await _fileReader.readAsStringIfExists('$dir/temp1_label'))
            ?.trim();
        _cachedTemp = Measurement<double>.valid(
          value: milliC / 1000.0,
          unit: 'C',
          source: '$dir/temp1_input',
          observedAt: now,
        );
        _cachedTempLabel = lbl != null && lbl.isNotEmpty
            ? '$driver ($lbl)'
            : driver;
        return;
      }
    }

    _cachedTemp = Measurement<double>.unavailable(
      unit: 'C',
      source: _hwmonRoot,
      observedAt: now,
      diagnostic: 'No supported CPU temperature sensor found',
    );
    _cachedTempLabel = null;
  }

  Future<void> _readCpuClock(DateTime now) async {
    final entries = await _fileReader.listDirectory(_cpuSysRoot);
    final cpuDirPattern = RegExp(r'/cpu\d+$');
    var sumKhz = 0.0;
    var count = 0;

    for (final entry in entries) {
      if (!cpuDirPattern.hasMatch(entry)) continue;
      final raw = await _fileReader.readAsStringIfExists(
        '$entry/cpufreq/scaling_cur_freq',
      );
      if (raw == null) continue;
      final khz = double.tryParse(raw.trim());
      if (khz != null && khz.isFinite && khz > 0) {
        sumKhz += khz;
        count++;
      }
    }

    if (count > 0) {
      _cachedClock = Measurement<double>.valid(
        value: (sumKhz / count) * 1000.0,
        unit: 'Hz',
        source: '$_cpuSysRoot/cpu*/cpufreq/scaling_cur_freq',
        observedAt: now,
      );
      _cachedClockLabel = 'avg scaling_cur_freq';
      return;
    }

    // Fallback to `/proc/cpuinfo` `cpu MHz` lines.
    final cpuInfo = await _fileReader.readAsStringIfExists(_cpuInfoPath);
    final fallbackHz = cpuInfo != null
        ? parseCpuInfoAverageFrequencyHz(cpuInfo)
        : null;
    if (fallbackHz != null) {
      _cachedClock = Measurement<double>.valid(
        value: fallbackHz,
        unit: 'Hz',
        source: _cpuInfoPath,
        observedAt: now,
      );
      _cachedClockLabel = 'avg cpu MHz';
      return;
    }

    _cachedClock = Measurement<double>.unavailable(
      unit: 'Hz',
      source: _cpuSysRoot,
      observedAt: now,
      diagnostic: 'CPU frequency not exposed',
    );
    _cachedClockLabel = null;
  }

  @override
  void resetBaseline() {
    _previousTotals = null;
    _lastSensorReadMono = null;
  }

  @override
  void dispose() {
    _previousTotals = null;
    _lastSensorReadMono = null;
  }
}

/// Linux memory, swap capacity, and swap activity collector reading
/// `/proc/meminfo` and `/proc/vmstat`.
class LinuxMemoryProvider implements MemoryTelemetryProvider {
  LinuxMemoryProvider({required this._fileReader, required this._clock});

  static const String _meminfoPath = '/proc/meminfo';
  static const String _vmstatPath = '/proc/vmstat';

  final FileReader _fileReader;
  final Clock _clock;

  ({int pswpin, int pswpout})? _previousSwapCounters;
  Duration? _previousSwapMono;

  @override
  bool get isSupported => true;

  @override
  Future<MemorySample> sample() async {
    final now = _clock.now();
    final content = await _fileReader.readAsStringIfExists(_meminfoPath);
    if (content == null) {
      return MemorySample(
        totalBytes: null,
        usedBytes: null,
        availableBytes: null,
        usedPercent: Measurement<double>.unavailable(
          unit: '%',
          source: _meminfoPath,
          observedAt: now,
          diagnostic: '/proc/meminfo is not readable',
        ),
        swapTotalBytes: null,
        swapUsedBytes: null,
        swapPercent: null,
        source: _meminfoPath,
        observedAt: now,
        status: MetricStatus.unavailable,
        diagnostic: '/proc/meminfo is not readable',
      );
    }

    final base = parseProcMeminfo(content, observedAt: now);

    // Optional swap activity from `/proc/vmstat` (pages/sec via monotonic clock).
    Measurement<double>? swapInRate;
    Measurement<double>? swapOutRate;
    final vmstat = await _fileReader.readAsStringIfExists(_vmstatPath);
    if (vmstat != null) {
      final current = parseProcVmstatSwap(vmstat);
      final monoNow = _clock.monotonicElapsed();
      if (current != null) {
        final prev = _previousSwapCounters;
        final prevMono = _previousSwapMono;
        _previousSwapCounters = current;
        _previousSwapMono = monoNow;

        if (prev == null || prevMono == null) {
          swapInRate = Measurement<double>.warmingUp(
            unit: 'pages/s',
            source: _vmstatPath,
            observedAt: now,
          );
          swapOutRate = Measurement<double>.warmingUp(
            unit: 'pages/s',
            source: _vmstatPath,
            observedAt: now,
          );
        } else {
          final elapsed = monoNow - prevMono;
          final inRate = computeCounterRatePerSec(
            previous: prev.pswpin,
            current: current.pswpin,
            elapsed: elapsed,
          );
          final outRate = computeCounterRatePerSec(
            previous: prev.pswpout,
            current: current.pswpout,
            elapsed: elapsed,
          );
          if (inRate != null && outRate != null) {
            swapInRate = Measurement<double>.valid(
              value: inRate,
              unit: 'pages/s',
              source: _vmstatPath,
              observedAt: now,
            );
            swapOutRate = Measurement<double>.valid(
              value: outRate,
              unit: 'pages/s',
              source: _vmstatPath,
              observedAt: now,
            );
          }
        }
      }
    }

    return MemorySample(
      totalBytes: base.totalBytes,
      usedBytes: base.usedBytes,
      availableBytes: base.availableBytes,
      usedPercent: base.usedPercent,
      swapTotalBytes: base.swapTotalBytes,
      swapUsedBytes: base.swapUsedBytes,
      swapPercent: base.swapPercent,
      swapInPagesPerSec: swapInRate,
      swapOutPagesPerSec: swapOutRate,
      source: base.source,
      observedAt: base.observedAt,
      status: base.status,
      diagnostic: base.diagnostic,
    );
  }

  @override
  void dispose() {
    _previousSwapCounters = null;
    _previousSwapMono = null;
  }
}

/// Linux local filesystem capacity collector backed by read-only `df -B1 -P -T`.
///
/// Excludes EFI boot partitions (`/boot/efi`, `/efi`) by default while keeping
/// them selectable via [setIncludeEfiPartitions].
class LinuxStorageProvider implements StorageTelemetryProvider {
  LinuxStorageProvider({
    required this._commandRunner,
    required this._clock,
    this._includeEfiPartitions = false,
  });

  static const String _source = 'df -B1 -P -T';

  final CommandRunner _commandRunner;
  final Clock _clock;
  bool _includeEfiPartitions;

  @override
  bool get isSupported => true;

  @override
  bool get includeEfiPartitions => _includeEfiPartitions;

  @override
  void setIncludeEfiPartitions(bool include) {
    _includeEfiPartitions = include;
  }

  @override
  Future<StorageSample> sample() async {
    final now = _clock.now();
    final result = await _commandRunner.run('df', const <String>[
      '-B1',
      '-P',
      '-T',
    ], timeout: const Duration(seconds: 3));

    if (result.timedOut) {
      return StorageSample(
        volumes: const <StorageVolume>[],
        source: _source,
        observedAt: now,
        status: MetricStatus.error,
        includeEfiPartitions: _includeEfiPartitions,
        diagnostic: 'Storage capacity query timed out',
      );
    }

    if (!result.isSuccess && result.stdout.trim().isEmpty) {
      return StorageSample(
        volumes: const <StorageVolume>[],
        source: _source,
        observedAt: now,
        status: MetricStatus.error,
        includeEfiPartitions: _includeEfiPartitions,
        diagnostic: result.stderr.trim().isEmpty
            ? 'df exited with code ${result.exitCode}'
            : result.stderr.trim(),
      );
    }

    final volumes = parseDfOutput(
      result.stdout,
      includeEfiPartitions: _includeEfiPartitions,
    );
    if (volumes.isEmpty) {
      return StorageSample(
        volumes: const <StorageVolume>[],
        source: _source,
        observedAt: now,
        status: MetricStatus.unavailable,
        includeEfiPartitions: _includeEfiPartitions,
        diagnostic: 'No local mounted filesystems discovered',
      );
    }

    return StorageSample(
      volumes: volumes,
      source: _source,
      observedAt: now,
      status: MetricStatus.valid,
      includeEfiPartitions: _includeEfiPartitions,
    );
  }

  @override
  void dispose() {}
}

/// Linux OS identity and monotonic uptime collector.
class LinuxSystemInfoProvider implements SystemInfoProvider {
  LinuxSystemInfoProvider({required this._fileReader, required this._clock});

  static const String _osReleasePath = '/etc/os-release';
  static const String _kernelPath = '/proc/sys/kernel/osrelease';
  static const String _hostnamePath = '/proc/sys/kernel/hostname';
  static const String _uptimePath = '/proc/uptime';

  final FileReader _fileReader;
  final Clock _clock;

  bool _identityLoaded = false;
  String? _osName;
  String? _kernelVersion;
  String? _hostname;

  @override
  bool get isSupported => true;

  @override
  Future<SystemInfoSample> sample() async {
    final now = _clock.now();
    await _ensureIdentityLoaded();

    final uptimeText = await _fileReader.readAsStringIfExists(_uptimePath);
    if (uptimeText == null) {
      return SystemInfoSample(
        osName: _osName,
        kernelVersion: _kernelVersion,
        hostname: _hostname,
        uptime: Measurement<Duration>.unavailable(
          unit: 'duration',
          source: _uptimePath,
          observedAt: now,
          diagnostic: '/proc/uptime is not readable',
        ),
        source: _uptimePath,
        observedAt: now,
        status: MetricStatus.unavailable,
        diagnostic: '/proc/uptime is not readable',
      );
    }

    final parsedUptime = parseProcUptime(uptimeText);
    if (parsedUptime == null) {
      return SystemInfoSample(
        osName: _osName,
        kernelVersion: _kernelVersion,
        hostname: _hostname,
        uptime: Measurement<Duration>.error(
          unit: 'duration',
          source: _uptimePath,
          observedAt: now,
          diagnostic: 'Malformed /proc/uptime output',
        ),
        source: _uptimePath,
        observedAt: now,
        status: MetricStatus.error,
        diagnostic: 'Malformed /proc/uptime output',
      );
    }

    return SystemInfoSample(
      osName: _osName,
      kernelVersion: _kernelVersion,
      hostname: _hostname,
      uptime: Measurement<Duration>.valid(
        value: parsedUptime,
        unit: 'duration',
        source: _uptimePath,
        observedAt: now,
      ),
      source: _uptimePath,
      observedAt: now,
      status: MetricStatus.valid,
    );
  }

  Future<void> _ensureIdentityLoaded() async {
    if (_identityLoaded) return;
    _identityLoaded = true;

    final osRelease = await _fileReader.readAsStringIfExists(_osReleasePath);
    if (osRelease != null) {
      _osName = parseOsRelease(osRelease);
    }

    final kernel = await _fileReader.readAsStringIfExists(_kernelPath);
    if (kernel != null && kernel.trim().isNotEmpty) {
      _kernelVersion = kernel.trim();
    }

    final host = await _fileReader.readAsStringIfExists(_hostnamePath);
    if (host != null && host.trim().isNotEmpty) {
      _hostname = host.trim();
    }
  }

  @override
  void dispose() {}
}

/// Bundles all Linux telemetry providers.
TelemetryProviderSet createLinuxProviderSet({
  required FileReader fileReader,
  required CommandRunner commandRunner,
  required Clock clock,
}) {
  return TelemetryProviderSet(
    platformName: 'linux',
    isSupported: true,
    cpu: LinuxCpuProvider(fileReader: fileReader, clock: clock),
    memory: LinuxMemoryProvider(fileReader: fileReader, clock: clock),
    gpu: LinuxGpuProvider(
      fileReader: fileReader,
      commandRunner: commandRunner,
      clock: clock,
    ),
    storage: LinuxStorageProvider(commandRunner: commandRunner, clock: clock),
    diskIo: LinuxDiskIoProvider(fileReader: fileReader, clock: clock),
    network: LinuxNetworkProvider(fileReader: fileReader, clock: clock),
    systemInfo: LinuxSystemInfoProvider(fileReader: fileReader, clock: clock),
  );
}

import '../../core/models/metric_status.dart';
import '../../core/models/telemetry_models.dart';
import '../../core/providers/io_abstractions.dart';
import '../../core/providers/telemetry_providers.dart';
import 'linux_hardware_parsers.dart';

/// Linux multi-GPU discovery and telemetry collector.
///
/// Discovers all DRM cards in `/sys/class/drm/card*` (AMD/Intel sysfs + hwmon)
/// and queries `nvidia-smi` when present for NVIDIA devices. Never assumes
/// integrated graphics is the only GPU present.
class LinuxGpuProvider implements GpuTelemetryProvider {
  LinuxGpuProvider({
    required this._fileReader,
    required this._commandRunner,
    required this._clock,
  });

  static const String _drmRoot = '/sys/class/drm';

  final FileReader _fileReader;
  final CommandRunner _commandRunner;
  final Clock _clock;

  final Map<String, String> _resolvedNames = <String, String>{};
  bool _nvidiaSmiMissing = false;
  String? _selectedDeviceId;

  @override
  bool get isSupported => true;

  @override
  void selectDevice(String? deviceId) {
    _selectedDeviceId = deviceId;
  }

  @override
  Future<GpuSample> sample() async {
    final now = _clock.now();
    final devices = <GpuDeviceSample>[];

    final drmEntries = await _fileReader.listDirectory(_drmRoot);
    final cardPattern = RegExp(r'/card\d+$');
    final cardPaths = drmEntries.where((p) => cardPattern.hasMatch(p)).toList()
      ..sort();

    var sawNvidiaVendor = false;

    for (final cardPath in cardPaths) {
      final cardId = cardPath.split('/').last;
      final deviceDir = '$cardPath/device';
      final vendorHex = (await _fileReader.readAsStringIfExists(
        '$deviceDir/vendor',
      ))?.trim();
      final deviceHex = (await _fileReader.readAsStringIfExists(
        '$deviceDir/device',
      ))?.trim();
      if (vendorHex == null && deviceHex == null) {
        continue;
      }

      if (vendorHex?.toLowerCase() == '0x10de') {
        sawNvidiaVendor = true;
      }

      final driverLink = await _fileReader.resolveSymbolicLink(
        '$deviceDir/driver',
      );
      final driver = driverLink?.split('/').last ?? 'unknown';
      final bootVga = (await _fileReader.readAsStringIfExists(
        '$deviceDir/boot_vga',
      ))?.trim();

      final busyText = await _fileReader.readAsStringIfExists(
        '$deviceDir/gpu_busy_percent',
      );
      final busyVal = busyText != null
          ? double.tryParse(busyText.trim())
          : null;

      final vramUsedText = await _fileReader.readAsStringIfExists(
        '$deviceDir/mem_info_vram_used',
      );
      final vramTotalText = await _fileReader.readAsStringIfExists(
        '$deviceDir/mem_info_vram_total',
      );
      final vramUsed = vramUsedText != null
          ? int.tryParse(vramUsedText.trim())
          : null;
      final vramTotal = vramTotalText != null
          ? int.tryParse(vramTotalText.trim())
          : null;

      // Read first valid temperature from card's hwmon directory
      double? tempC;
      String? tempLabel;
      final hwmonDirs = await _fileReader.listDirectory('$deviceDir/hwmon');
      for (final hDir in hwmonDirs) {
        final rawTemp = await _fileReader.readAsStringIfExists(
          '$hDir/temp1_input',
        );
        if (rawTemp != null) {
          final milliC = int.tryParse(rawTemp.trim());
          if (milliC != null && milliC > 0) {
            tempC = milliC / 1000.0;
            tempLabel = (await _fileReader.readAsStringIfExists(
              '$hDir/temp1_label',
            ))?.trim();
            break;
          }
        }
      }

      final vendor = pciVendorName(vendorHex);
      final name = await _resolveCardName(
        cardId: cardId,
        deviceDir: deviceDir,
        vendor: vendor,
        vendorHex: vendorHex,
        deviceHex: deviceHex,
      );

      // Heuristic for integrated/APU vs discrete:
      // Dedicated VRAM >= 1 GiB indicates discrete; carved-out <= 512 MiB UMA
      // or explicit IGD/Vega APU name indicates integrated/shared memory.
      final lowerName = name.toLowerCase();
      final isIntegrated =
          (vramTotal != null &&
              vramTotal > 0 &&
              vramTotal <= 768 * 1024 * 1024) ||
          lowerName.contains('cezanne') ||
          lowerName.contains('renoir') ||
          lowerName.contains('raphael') ||
          lowerName.contains('uhd graphics') ||
          lowerName.contains('iris');

      final double? vramPct =
          (vramUsed != null && vramTotal != null && vramTotal > 0)
          ? ((vramUsed / vramTotal) * 100.0).clamp(0.0, 100.0)
          : null;

      final source = '$deviceDir ($driver)';
      final hasAnyMetric =
          busyVal != null || tempC != null || vramTotal != null;

      devices.add(
        GpuDeviceSample(
          id: 'drm:$cardId',
          name: name,
          vendor: vendor,
          driver: driver,
          isIntegrated: isIntegrated,
          utilization: busyVal != null && busyVal.isFinite
              ? Measurement<double>.valid(
                  value: busyVal.clamp(0.0, 100.0),
                  unit: '%',
                  source: '$deviceDir/gpu_busy_percent',
                  observedAt: now,
                )
              : Measurement<double>.unavailable(
                  unit: '%',
                  source: source,
                  observedAt: now,
                  diagnostic: 'GPU busy counter not exposed by driver',
                ),
          temperatureCelsius: tempC != null
              ? Measurement<double>.valid(
                  value: tempC,
                  unit: 'C',
                  source: '$deviceDir/hwmon',
                  observedAt: now,
                )
              : Measurement<double>.unavailable(
                  unit: 'C',
                  source: source,
                  observedAt: now,
                ),
          temperatureLabel: tempLabel,
          vramUsedBytes: vramUsed,
          vramTotalBytes: vramTotal,
          vramPercent: vramPct,
          vramLabel: isIntegrated ? 'Shared / UMA' : 'Dedicated VRAM',
          source: source,
          observedAt: now,
          status: hasAnyMetric ? MetricStatus.valid : MetricStatus.unavailable,
          diagnostic: bootVga == '1' ? 'Primary boot GPU' : null,
        ),
      );
    }

    // Query nvidia-smi if an NVIDIA card was seen (or no DRM cards found)
    if ((sawNvidiaVendor || devices.isEmpty) && !_nvidiaSmiMissing) {
      final smi = await _commandRunner.run('nvidia-smi', const <String>[
        '--query-gpu=index,name,utilization.gpu,temperature.gpu,memory.used,memory.total',
        '--format=csv,noheader,nounits',
      ], timeout: const Duration(seconds: 2));
      if (smi.isSuccess && smi.stdout.trim().isNotEmpty) {
        final nvDevices = parseNvidiaSmiCsv(smi.stdout, observedAt: now);
        if (nvDevices.isNotEmpty) {
          // Replace bare DRM NVIDIA stubs with richer nvidia-smi telemetry.
          devices.removeWhere((d) => d.vendor == 'NVIDIA');
          devices.addAll(nvDevices);
        }
      } else if (!smi.timedOut && smi.exitCode == -1) {
        _nvidiaSmiMissing = true;
      }
    }

    // Prefer discrete GPUs first, then primary boot GPU, then device ID.
    devices.sort((a, b) {
      if (a.isIntegrated != b.isIntegrated) {
        return a.isIntegrated ? 1 : -1;
      }
      final aPrimary = a.diagnostic == 'Primary boot GPU';
      final bPrimary = b.diagnostic == 'Primary boot GPU';
      if (aPrimary != bPrimary) return aPrimary ? -1 : 1;
      return a.id.compareTo(b.id);
    });

    if (devices.isEmpty) {
      return GpuSample(
        devices: const <GpuDeviceSample>[],
        selectedDeviceId: null,
        source: _drmRoot,
        observedAt: now,
        status: MetricStatus.unavailable,
        diagnostic: 'No supported GPU telemetry interfaces discovered',
      );
    }

    final effectiveSelected =
        (_selectedDeviceId != null &&
            devices.any((d) => d.id == _selectedDeviceId))
        ? _selectedDeviceId
        : devices.first.id;
    _selectedDeviceId = effectiveSelected;

    return GpuSample(
      devices: List<GpuDeviceSample>.unmodifiable(devices),
      selectedDeviceId: effectiveSelected,
      source: _drmRoot,
      observedAt: now,
      status: MetricStatus.valid,
    );
  }

  Future<String> _resolveCardName({
    required String cardId,
    required String deviceDir,
    required String vendor,
    required String? vendorHex,
    required String? deviceHex,
  }) async {
    final cached = _resolvedNames[cardId];
    if (cached != null) return cached;

    String? resolved;
    final uevent = await _fileReader.readAsStringIfExists('$deviceDir/uevent');
    if (uevent != null) {
      for (final line in uevent.split('\n')) {
        if (line.startsWith('PCI_SLOT_NAME=')) {
          final slot = line.substring('PCI_SLOT_NAME='.length).trim();
          if (slot.isNotEmpty) {
            final res = await _commandRunner.run('lspci', <String>[
              '-s',
              slot,
            ], timeout: const Duration(seconds: 2));
            if (res.isSuccess) {
              resolved = parseLspciGpuName(res.stdout);
            }
          }
          break;
        }
      }
    }

    final fallback = deviceHex != null
        ? '$vendor GPU ($deviceHex)'
        : '$vendor GPU ($cardId)';
    final finalName = resolved ?? fallback;
    _resolvedNames[cardId] = finalName;
    return finalName;
  }

  @override
  void dispose() {
    _resolvedNames.clear();
  }
}

/// Linux network interface throughput collector reading `/proc/net/dev` and
/// `/sys/class/net/<iface>/operstate`.
class LinuxNetworkProvider implements NetworkTelemetryProvider {
  LinuxNetworkProvider({required this._fileReader, required this._clock});

  static const String _netDevPath = '/proc/net/dev';

  final FileReader _fileReader;
  final Clock _clock;

  String? _selectedInterface;
  String? _baselineInterface;
  NetDevCounters? _previousCounters;
  Duration? _previousMonotonic;

  @override
  bool get isSupported => true;

  @override
  void selectInterface(String? interfaceName) {
    if (_selectedInterface != interfaceName) {
      _selectedInterface = interfaceName;
      resetBaseline();
    }
  }

  @override
  Future<NetworkSample> sample() async {
    final now = _clock.now();
    final monoNow = _clock.monotonicElapsed();

    final content = await _fileReader.readAsStringIfExists(_netDevPath);
    if (content == null) {
      resetBaseline();
      return NetworkSample(
        interfaceName: _selectedInterface,
        availableInterfaces: const <String>[],
        rxBytesPerSec: Measurement<double>.unavailable(
          unit: 'B/s',
          source: _netDevPath,
          observedAt: now,
          diagnostic: '/proc/net/dev is not readable',
        ),
        txBytesPerSec: Measurement<double>.unavailable(
          unit: 'B/s',
          source: _netDevPath,
          observedAt: now,
        ),
        source: _netDevPath,
        observedAt: now,
        status: MetricStatus.unavailable,
        diagnostic: '/proc/net/dev is not readable',
      );
    }

    final parsed = parseProcNetDev(content);
    final available = parsed.keys.toList()..sort();
    if (available.isEmpty) {
      resetBaseline();
      return NetworkSample(
        interfaceName: null,
        availableInterfaces: const <String>[],
        rxBytesPerSec: Measurement<double>.unavailable(
          unit: 'B/s',
          source: _netDevPath,
          observedAt: now,
          diagnostic: 'No physical network interfaces discovered',
        ),
        txBytesPerSec: Measurement<double>.unavailable(
          unit: 'B/s',
          source: _netDevPath,
          observedAt: now,
        ),
        source: _netDevPath,
        observedAt: now,
        status: MetricStatus.unavailable,
        diagnostic: 'No physical network interfaces discovered',
      );
    }

    final activeIface = await _chooseInterface(available, parsed);
    final current = parsed[activeIface]!;

    // Reset baseline if interface changed or no prior sample exists.
    if (_baselineInterface != activeIface ||
        _previousCounters == null ||
        _previousMonotonic == null) {
      _baselineInterface = activeIface;
      _previousCounters = current;
      _previousMonotonic = monoNow;
      return NetworkSample(
        interfaceName: activeIface,
        availableInterfaces: List<String>.unmodifiable(available),
        rxBytesPerSec: Measurement<double>.warmingUp(
          unit: 'B/s',
          source: '$_netDevPath ($activeIface)',
          observedAt: now,
          diagnostic: 'Baseline captured for $activeIface',
        ),
        txBytesPerSec: Measurement<double>.warmingUp(
          unit: 'B/s',
          source: '$_netDevPath ($activeIface)',
          observedAt: now,
        ),
        source: '$_netDevPath ($activeIface)',
        observedAt: now,
        status: MetricStatus.warmingUp,
        diagnostic: 'Baseline captured for $activeIface',
      );
    }

    final elapsed = monoNow - _previousMonotonic!;
    final rxRate = computeCounterRatePerSec(
      previous: _previousCounters!.rxBytes,
      current: current.rxBytes,
      elapsed: elapsed,
    );
    final txRate = computeCounterRatePerSec(
      previous: _previousCounters!.txBytes,
      current: current.txBytes,
      elapsed: elapsed,
    );

    _previousCounters = current;
    _previousMonotonic = monoNow;

    if (rxRate == null || txRate == null) {
      return NetworkSample(
        interfaceName: activeIface,
        availableInterfaces: List<String>.unmodifiable(available),
        rxBytesPerSec: Measurement<double>.unavailable(
          unit: 'B/s',
          source: '$_netDevPath ($activeIface)',
          observedAt: now,
          diagnostic: 'Counter reset or zero elapsed time; baseline refreshed',
        ),
        txBytesPerSec: Measurement<double>.unavailable(
          unit: 'B/s',
          source: '$_netDevPath ($activeIface)',
          observedAt: now,
        ),
        source: '$_netDevPath ($activeIface)',
        observedAt: now,
        status: MetricStatus.unavailable,
        diagnostic: 'Counter reset or zero elapsed time; baseline refreshed',
      );
    }

    return NetworkSample(
      interfaceName: activeIface,
      availableInterfaces: List<String>.unmodifiable(available),
      rxBytesPerSec: Measurement<double>.valid(
        value: rxRate,
        unit: 'B/s',
        source: '$_netDevPath ($activeIface)',
        observedAt: now,
      ),
      txBytesPerSec: Measurement<double>.valid(
        value: txRate,
        unit: 'B/s',
        source: '$_netDevPath ($activeIface)',
        observedAt: now,
      ),
      source: '$_netDevPath ($activeIface)',
      observedAt: now,
      status: MetricStatus.valid,
    );
  }

  Future<String> _chooseInterface(
    List<String> available,
    Map<String, NetDevCounters> parsed,
  ) async {
    if (_selectedInterface != null && parsed.containsKey(_selectedInterface)) {
      return _selectedInterface!;
    }

    // Prefer an interface whose operstate is 'up', then highest traffic.
    final upInterfaces = <String>[];
    for (final iface in available) {
      final state = (await _fileReader.readAsStringIfExists(
        '/sys/class/net/$iface/operstate',
      ))?.trim().toLowerCase();
      if (state == 'up') {
        upInterfaces.add(iface);
      }
    }

    final candidates = upInterfaces.isNotEmpty ? upInterfaces : available;
    candidates.sort((a, b) {
      final aTotal = parsed[a]!.rxBytes + parsed[a]!.txBytes;
      final bTotal = parsed[b]!.rxBytes + parsed[b]!.txBytes;
      return bTotal.compareTo(aTotal);
    });
    return candidates.first;
  }

  @override
  void resetBaseline() {
    _baselineInterface = null;
    _previousCounters = null;
    _previousMonotonic = null;
  }

  @override
  void dispose() => resetBaseline();
}

/// Linux physical disk I/O throughput collector reading `/proc/diskstats`.
class LinuxDiskIoProvider implements DiskIoTelemetryProvider {
  LinuxDiskIoProvider({required this._fileReader, required this._clock});

  static const String _diskstatsPath = '/proc/diskstats';
  static const int _sectorBytes = 512;

  final FileReader _fileReader;
  final Clock _clock;

  Map<String, DiskStatsCounters>? _previousByDevice;
  Duration? _previousMonotonic;

  @override
  bool get isSupported => true;

  @override
  Future<DiskIoSample> sample() async {
    final now = _clock.now();
    final monoNow = _clock.monotonicElapsed();

    final content = await _fileReader.readAsStringIfExists(_diskstatsPath);
    if (content == null) {
      resetBaseline();
      return DiskIoSample(
        devices: const <String>[],
        readBytesPerSec: Measurement<double>.unavailable(
          unit: 'B/s',
          source: _diskstatsPath,
          observedAt: now,
          diagnostic: '/proc/diskstats is not readable',
        ),
        writeBytesPerSec: Measurement<double>.unavailable(
          unit: 'B/s',
          source: _diskstatsPath,
          observedAt: now,
        ),
        isActive: false,
        source: _diskstatsPath,
        observedAt: now,
        status: MetricStatus.unavailable,
        diagnostic: '/proc/diskstats is not readable',
      );
    }

    final current = parseProcDiskstats(content);
    final deviceNames = current.keys.toList()..sort();
    if (deviceNames.isEmpty) {
      resetBaseline();
      return DiskIoSample(
        devices: const <String>[],
        readBytesPerSec: Measurement<double>.unavailable(
          unit: 'B/s',
          source: _diskstatsPath,
          observedAt: now,
          diagnostic: 'No physical block devices found in /proc/diskstats',
        ),
        writeBytesPerSec: Measurement<double>.unavailable(
          unit: 'B/s',
          source: _diskstatsPath,
          observedAt: now,
        ),
        isActive: false,
        source: _diskstatsPath,
        observedAt: now,
        status: MetricStatus.unavailable,
        diagnostic: 'No physical block devices found in /proc/diskstats',
      );
    }

    final previous = _previousByDevice;
    final prevMono = _previousMonotonic;
    _previousByDevice = current;
    _previousMonotonic = monoNow;

    if (previous == null || prevMono == null) {
      return DiskIoSample(
        devices: List<String>.unmodifiable(deviceNames),
        readBytesPerSec: Measurement<double>.warmingUp(
          unit: 'B/s',
          source: _diskstatsPath,
          observedAt: now,
          diagnostic: 'Disk I/O baseline captured',
        ),
        writeBytesPerSec: Measurement<double>.warmingUp(
          unit: 'B/s',
          source: _diskstatsPath,
          observedAt: now,
        ),
        isActive: current.values.any((d) => d.ioInProgress > 0),
        source: _diskstatsPath,
        observedAt: now,
        status: MetricStatus.warmingUp,
        diagnostic: 'Disk I/O baseline captured',
      );
    }

    final elapsed = monoNow - prevMono;
    var totalReadBps = 0.0;
    var totalWriteBps = 0.0;
    var validPairs = 0;

    for (final entry in current.entries) {
      final prev = previous[entry.key];
      if (prev == null) continue;
      final readSectorsPerSec = computeCounterRatePerSec(
        previous: prev.sectorsRead,
        current: entry.value.sectorsRead,
        elapsed: elapsed,
      );
      final writeSectorsPerSec = computeCounterRatePerSec(
        previous: prev.sectorsWritten,
        current: entry.value.sectorsWritten,
        elapsed: elapsed,
      );
      if (readSectorsPerSec != null && writeSectorsPerSec != null) {
        totalReadBps += readSectorsPerSec * _sectorBytes;
        totalWriteBps += writeSectorsPerSec * _sectorBytes;
        validPairs++;
      }
    }

    if (validPairs == 0) {
      return DiskIoSample(
        devices: List<String>.unmodifiable(deviceNames),
        readBytesPerSec: Measurement<double>.unavailable(
          unit: 'B/s',
          source: _diskstatsPath,
          observedAt: now,
          diagnostic: 'Disk counter reset or device change; baseline refreshed',
        ),
        writeBytesPerSec: Measurement<double>.unavailable(
          unit: 'B/s',
          source: _diskstatsPath,
          observedAt: now,
        ),
        isActive: false,
        source: _diskstatsPath,
        observedAt: now,
        status: MetricStatus.unavailable,
        diagnostic: 'Disk counter reset or device change; baseline refreshed',
      );
    }

    final active =
        totalReadBps >= 1024 ||
        totalWriteBps >= 1024 ||
        current.values.any((d) => d.ioInProgress > 0);

    return DiskIoSample(
      devices: List<String>.unmodifiable(deviceNames),
      readBytesPerSec: Measurement<double>.valid(
        value: totalReadBps,
        unit: 'B/s',
        source: _diskstatsPath,
        observedAt: now,
      ),
      writeBytesPerSec: Measurement<double>.valid(
        value: totalWriteBps,
        unit: 'B/s',
        source: _diskstatsPath,
        observedAt: now,
      ),
      isActive: active,
      source: _diskstatsPath,
      observedAt: now,
      status: MetricStatus.valid,
    );
  }

  @override
  void resetBaseline() {
    _previousByDevice = null;
    _previousMonotonic = null;
  }

  @override
  void dispose() => resetBaseline();
}

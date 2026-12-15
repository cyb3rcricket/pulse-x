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
  Duration? _nvidiaSmiMissingSince;
  static const Duration _nvidiaSmiRetryTtl = Duration(seconds: 60);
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

      // Read card PCI slot from uevent first for stable device identity across
      // DRM card index renumbering / hotplug.
      final uevent = await _fileReader.readAsStringIfExists(
        '$deviceDir/uevent',
      );
      String? pciSlot;
      if (uevent != null) {
        for (final line in uevent.split('\n')) {
          if (line.startsWith('PCI_SLOT_NAME=')) {
            final slot = line.substring('PCI_SLOT_NAME='.length).trim();
            if (slot.isNotEmpty) {
              pciSlot = slot;
            }
            break;
          }
        }
      }
      final deviceId = pciSlot != null ? 'pci:$pciSlot' : 'drm:$cardId';

      // Scan all tempN_input sensors in card hwmon directories, preferring
      // edge / junction / gpu labeled readings over arbitrary first file.
      double? tempC;
      String? tempLabel;
      final hwmonDirs = await _fileReader.listDirectory('$deviceDir/hwmon');
      final tempInputPattern = RegExp(r'/temp(\d+)_input$');
      for (final hDir in hwmonDirs) {
        final entries = await _fileReader.listDirectory(hDir);
        final tempFiles = <String>[
          for (final entry in entries)
            if (tempInputPattern.hasMatch(entry)) entry,
        ];
        // Backward compatibility with fixtures that omit directory listings of hwmonN.
        if (tempFiles.isEmpty) {
          tempFiles.add('$hDir/temp1_input');
        }
        double? fallbackTemp;
        String? fallbackLabel;
        for (final tempFile in tempFiles) {
          final rawTemp = await _fileReader.readAsStringIfExists(tempFile);
          if (rawTemp == null) continue;
          final milliC = int.tryParse(rawTemp.trim());
          if (milliC == null || milliC <= 0) continue;
          final labelPath = tempFile.replaceFirst('_input', '_label');
          final lbl = (await _fileReader.readAsStringIfExists(labelPath))
              ?.trim();
          final lblLower = lbl?.toLowerCase() ?? '';
          if (lblLower == 'edge' ||
              lblLower == 'junction' ||
              lblLower == 'gpu' ||
              lblLower == 'tctl') {
            tempC = milliC / 1000.0;
            tempLabel = lbl;
            break;
          }
          fallbackTemp ??= milliC / 1000.0;
          fallbackLabel ??= lbl;
        }
        if (tempC != null) break;
        if (fallbackTemp != null) {
          tempC = fallbackTemp;
          tempLabel = fallbackLabel;
          break;
        }
      }

      final vendor = pciVendorName(vendorHex);
      final name = await _resolveCardName(
        cacheKey: '$deviceId|${vendorHex ?? ''}|${deviceHex ?? ''}',
        cardId: cardId,
        pciSlot: pciSlot,
        vendor: vendor,
        deviceHex: deviceHex,
      );

      // Classify integrated/APU vs discrete conservatively so ambiguous memory
      // configurations are explicitly labeled as unclassified instead of guessed.
      final lowerName = name.toLowerCase();
      final explicitlyIntegrated =
          lowerName.contains('cezanne') ||
          lowerName.contains('renoir') ||
          lowerName.contains('raphael') ||
          lowerName.contains('phoenix') ||
          lowerName.contains('rembrandt') ||
          lowerName.contains('picasso') ||
          lowerName.contains('raven') ||
          lowerName.contains('vega series') ||
          lowerName.contains('uhd graphics') ||
          lowerName.contains('hd graphics') ||
          lowerName.contains('iris');
      final explicitlyDiscrete =
          !explicitlyIntegrated &&
          (lowerName.contains('radeon rx') ||
              lowerName.contains('radeon pro') ||
              lowerName.contains('geforce') ||
              lowerName.contains('rtx') ||
              lowerName.contains('gtx') ||
              lowerName.contains('quadro') ||
              lowerName.contains('arc a') ||
              (vramTotal != null && vramTotal >= 1024 * 1024 * 1024));

      final isIntegrated = explicitlyIntegrated;
      final String vramLabel;
      if (explicitlyIntegrated) {
        vramLabel = 'Shared / UMA';
      } else if (explicitlyDiscrete) {
        vramLabel = 'Dedicated VRAM';
      } else {
        vramLabel = 'GPU Memory (unclassified)';
      }

      final double? vramPct =
          (vramUsed != null && vramTotal != null && vramTotal > 0)
          ? ((vramUsed / vramTotal) * 100.0).clamp(0.0, 100.0)
          : null;

      final source = '$deviceDir ($driver)';
      final hasAnyMetric =
          busyVal != null || tempC != null || vramTotal != null;

      devices.add(
        GpuDeviceSample(
          id: deviceId,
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
          vramLabel: vramLabel,
          source: source,
          observedAt: now,
          status: hasAnyMetric ? MetricStatus.valid : MetricStatus.unavailable,
          diagnostic: bootVga == '1' ? 'Primary boot GPU' : null,
        ),
      );
    }

    // Query nvidia-smi if an NVIDIA card was seen (or no DRM cards found),
    // re-probing after TTL if previously missing so hot-installed drivers work.
    final monoNow = _clock.monotonicElapsed();
    final nvidiaSmiDue =
        _nvidiaSmiMissingSince == null ||
        (monoNow - _nvidiaSmiMissingSince!) >= _nvidiaSmiRetryTtl;
    if ((sawNvidiaVendor || devices.isEmpty) && nvidiaSmiDue) {
      final smi = await _commandRunner.run('nvidia-smi', const <String>[
        '--query-gpu=index,name,utilization.gpu,temperature.gpu,memory.used,memory.total',
        '--format=csv,noheader,nounits',
      ], timeout: const Duration(seconds: 2));
      if (smi.isSuccess && smi.stdout.trim().isNotEmpty) {
        _nvidiaSmiMissingSince = null;
        final nvDevices = parseNvidiaSmiCsv(smi.stdout, observedAt: now);
        if (nvDevices.isNotEmpty) {
          // Replace bare DRM NVIDIA stubs with richer nvidia-smi telemetry.
          devices.removeWhere((d) => d.vendor == 'NVIDIA');
          devices.addAll(nvDevices);
        }
      } else if (smi.executableNotFound) {
        _nvidiaSmiMissingSince = monoNow;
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
    required String cacheKey,
    required String cardId,
    required String? pciSlot,
    required String vendor,
    required String? deviceHex,
  }) async {
    final cached = _resolvedNames[cacheKey];
    if (cached != null) return cached;

    String? resolved;
    if (pciSlot != null && pciSlot.isNotEmpty) {
      final res = await _commandRunner.run('lspci', <String>[
        '-s',
        pciSlot,
      ], timeout: const Duration(seconds: 2));
      if (res.isSuccess) {
        resolved = parseLspciGpuName(res.stdout);
      }
    }

    final fallback = deviceHex != null
        ? '$vendor GPU ($deviceHex)'
        : '$vendor GPU ($cardId)';
    final finalName = resolved ?? fallback;
    _resolvedNames[cacheKey] = finalName;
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
  static const String _netRoutePath = '/proc/net/route';

  final FileReader _fileReader;
  final Clock _clock;

  String? _selectedInterface;
  String? _baselineInterface;
  NetDevCounters? _previousCounters;
  Duration? _previousMonotonic;
  final Map<String, int> _previousTotalsByInterface = <String, int>{};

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

    final selection = await _chooseInterface(available, parsed);
    final activeIface = selection.interfaceName;
    final linkDown = selection.linkDown;
    final current = parsed[activeIface]!;

    // Update per-interface lifetime totals snapshot for delta-aware selection.
    _previousTotalsByInterface
      ..clear()
      ..addEntries(
        parsed.entries.map(
          (e) =>
              MapEntry<String, int>(e.key, e.value.rxBytes + e.value.txBytes),
        ),
      );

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
          diagnostic: linkDown
              ? 'Link down ($activeIface)'
              : 'Baseline captured for $activeIface',
        ),
        txBytesPerSec: Measurement<double>.warmingUp(
          unit: 'B/s',
          source: '$_netDevPath ($activeIface)',
          observedAt: now,
        ),
        source: '$_netDevPath ($activeIface)',
        observedAt: now,
        status: MetricStatus.warmingUp,
        diagnostic: linkDown
            ? 'Link down ($activeIface)'
            : 'Baseline captured for $activeIface',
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
      diagnostic: linkDown ? 'Link down ($activeIface)' : null,
    );
  }

  Future<String?> _findDefaultRouteInterface(Set<String> allowed) async {
    final routeRaw = await _fileReader.readAsStringIfExists(_netRoutePath);
    if (routeRaw == null) return null;
    String? bestIface;
    int? bestMetric;
    for (final line in routeRaw.split('\n').skip(1)) {
      final cols = line.trim().split(RegExp(r'\s+'));
      if (cols.length < 7) continue;
      final iface = cols[0];
      if (!allowed.contains(iface)) continue;
      final dest = cols[1];
      final flags = int.tryParse(cols[3], radix: 16) ?? 0;
      final metric = int.tryParse(cols[6]) ?? 0;
      // Default route has Destination 00000000 and RTF_UP (0x1).
      if (dest == '00000000' && (flags & 0x1) != 0) {
        if (bestMetric == null || metric < bestMetric) {
          bestMetric = metric;
          bestIface = iface;
        }
      }
    }
    return bestIface;
  }

  Future<({String interfaceName, bool linkDown})> _chooseInterface(
    List<String> available,
    Map<String, NetDevCounters> parsed,
  ) async {
    final upInterfaces = <String>[];
    for (final iface in available) {
      final state = (await _fileReader.readAsStringIfExists(
        '/sys/class/net/$iface/operstate',
      ))?.trim().toLowerCase();
      if (state == 'up') {
        upInterfaces.add(iface);
      }
    }
    final upSet = upInterfaces.toSet();

    if (_selectedInterface != null && parsed.containsKey(_selectedInterface)) {
      return (
        interfaceName: _selectedInterface!,
        linkDown:
            upInterfaces.isNotEmpty && !upSet.contains(_selectedInterface),
      );
    }

    // 1. When multiple UP interfaces exist, prefer the one holding the IPv4
    //    default route.
    if (upSet.length > 1) {
      final defaultRouteIface = await _findDefaultRouteInterface(upSet);
      if (defaultRouteIface != null) {
        return (interfaceName: defaultRouteIface, linkDown: false);
      }
    }

    // 2. Otherwise prefer an UP interface with recent traffic delta over an
    //    idle interface with larger historical lifetime totals.
    final candidates = List<String>.from(
      upInterfaces.isNotEmpty ? upInterfaces : available,
    );
    int deltaFor(String iface) {
      final prev = _previousTotalsByInterface[iface];
      if (prev == null) return 0;
      final cur = parsed[iface]!.rxBytes + parsed[iface]!.txBytes;
      return cur > prev ? (cur - prev) : 0;
    }

    candidates.sort((a, b) {
      final dCmp = deltaFor(b).compareTo(deltaFor(a));
      if (dCmp != 0) return dCmp;
      final aTotal = parsed[a]!.rxBytes + parsed[a]!.txBytes;
      final bTotal = parsed[b]!.rxBytes + parsed[b]!.txBytes;
      return bTotal.compareTo(aTotal);
    });
    return (interfaceName: candidates.first, linkDown: upInterfaces.isEmpty);
  }

  @override
  void resetBaseline() {
    _baselineInterface = null;
    _previousCounters = null;
    _previousMonotonic = null;
    _previousTotalsByInterface.clear();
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

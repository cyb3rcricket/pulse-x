import '../../core/models/metric_status.dart';
import '../../core/models/telemetry_models.dart';

/// Computes a non-negative per-second rate from monotonic elapsed time and two
/// cumulative counter readings.
///
/// Returns null if [elapsed] is non-positive or [current] < [previous]
/// (counter rollover or device reset).
double? computeCounterRatePerSec({
  required int previous,
  required int current,
  required Duration elapsed,
}) {
  final elapsedMicros = elapsed.inMicroseconds;
  if (elapsedMicros <= 0) return null;
  final delta = current - previous;
  if (delta < 0) return null;
  final rate = delta / (elapsedMicros / 1000000.0);
  return rate.isFinite ? rate : null;
}

/// Parses cumulative `pswpin` and `pswpout` page counters from `/proc/vmstat`.
({int pswpin, int pswpout})? parseProcVmstatSwap(String content) {
  int? pswpin;
  int? pswpout;

  for (final rawLine in content.split('\n')) {
    final line = rawLine.trim();
    if (line.startsWith('pswpin ')) {
      pswpin = int.tryParse(line.substring(7).trim());
    } else if (line.startsWith('pswpout ')) {
      pswpout = int.tryParse(line.substring(8).trim());
    }
  }

  if (pswpin == null || pswpout == null || pswpin < 0 || pswpout < 0) {
    return null;
  }
  return (pswpin: pswpin, pswpout: pswpout);
}

/// Parses average CPU frequency (in Hz) from `/proc/cpuinfo` `cpu MHz` lines.
double? parseCpuInfoAverageFrequencyHz(String content) {
  var sumMhz = 0.0;
  var count = 0;

  for (final rawLine in content.split('\n')) {
    final line = rawLine.trim();
    if (!line.startsWith('cpu MHz')) continue;
    final sep = line.indexOf(':');
    if (sep <= 0) continue;
    final mhz = double.tryParse(line.substring(sep + 1).trim());
    if (mhz != null && mhz.isFinite && mhz > 0) {
      sumMhz += mhz;
      count++;
    }
  }
  if (count == 0) return null;
  return (sumMhz / count) * 1000000.0;
}

/// Parsed interface byte counters from `/proc/net/dev`.
class NetDevCounters {
  const NetDevCounters({
    required this.interfaceName,
    required this.rxBytes,
    required this.txBytes,
  });

  final String interfaceName;
  final int rxBytes;
  final int txBytes;
}

const List<String> _excludedNetPrefixes = <String>[
  'lo',
  'tailscale',
  'wg',
  'tun',
  'tap',
  'docker',
  'veth',
  'br-',
  'virbr',
  'podman',
  'cni',
];

bool isExcludedNetworkInterface(String name) {
  final lower = name.toLowerCase();
  for (final prefix in _excludedNetPrefixes) {
    if (lower == prefix || lower.startsWith(prefix)) {
      return true;
    }
  }
  return false;
}

/// Parses `/proc/net/dev` into per-interface cumulative RX/TX byte counters.
///
/// Excludes loopback, VPN, and virtual bridge interfaces by default so VPN
/// traffic is never summed with underlying physical links.
Map<String, NetDevCounters> parseProcNetDev(
  String content, {
  bool excludeVirtualAndVpn = true,
}) {
  final result = <String, NetDevCounters>{};
  final lines = content.split('\n');

  for (final rawLine in lines) {
    final colon = rawLine.indexOf(':');
    if (colon <= 0) continue;

    final iface = rawLine.substring(0, colon).trim();
    if (iface.isEmpty) continue;
    if (excludeVirtualAndVpn && isExcludedNetworkInterface(iface)) {
      continue;
    }

    final fields = rawLine.substring(colon + 1).trim().split(RegExp(r'\s+'));
    // Expected: rx_bytes (0) ... tx_bytes (8) ... (16 fields total)
    if (fields.length < 16) continue;

    final rxBytes = int.tryParse(fields[0]);
    final txBytes = int.tryParse(fields[8]);
    if (rxBytes == null || txBytes == null || rxBytes < 0 || txBytes < 0) {
      continue;
    }

    result[iface] = NetDevCounters(
      interfaceName: iface,
      rxBytes: rxBytes,
      txBytes: txBytes,
    );
  }
  return result;
}

/// Parsed cumulative physical disk counters from `/proc/diskstats`.
class DiskStatsCounters {
  const DiskStatsCounters({
    required this.deviceName,
    required this.sectorsRead,
    required this.sectorsWritten,
    required this.ioInProgress,
  });

  final String deviceName;
  final int sectorsRead;
  final int sectorsWritten;
  final int ioInProgress;
}

final RegExp _wholePhysicalDiskPattern = RegExp(
  r'^(sd[a-z]+|vd[a-z]+|hd[a-z]+|nvme\d+n\d+|mmcblk\d+)$',
);

/// Parses `/proc/diskstats` keeping only whole physical block devices so
/// partitions (`sda1`, `nvme0n1p1`) are never double-counted with whole disks.
Map<String, DiskStatsCounters> parseProcDiskstats(String content) {
  final result = <String, DiskStatsCounters>{};

  for (final rawLine in content.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    final parts = line.split(RegExp(r'\s+'));
    // major(0) minor(1) name(2) reads(3) r_merged(4) sectors_read(5) ...
    // writes(7) w_merged(8) sectors_written(9) ... io_in_progress(11)
    if (parts.length < 14) continue;

    final name = parts[2];
    if (!_wholePhysicalDiskPattern.hasMatch(name)) continue;

    final sectorsRead = int.tryParse(parts[5]);
    final sectorsWritten = int.tryParse(parts[9]);
    final ioInProgress = int.tryParse(parts[11]);
    if (sectorsRead == null ||
        sectorsWritten == null ||
        ioInProgress == null ||
        sectorsRead < 0 ||
        sectorsWritten < 0) {
      continue;
    }

    result[name] = DiskStatsCounters(
      deviceName: name,
      sectorsRead: sectorsRead,
      sectorsWritten: sectorsWritten,
      ioInProgress: ioInProgress,
    );
  }
  return result;
}

/// Parses `nvidia-smi --query-gpu=index,name,utilization.gpu,temperature.gpu,memory.used,memory.total --format=csv,noheader,nounits`.
List<GpuDeviceSample> parseNvidiaSmiCsv(
  String output, {
  required DateTime observedAt,
}) {
  const source = 'nvidia-smi';
  final devices = <GpuDeviceSample>[];

  for (final rawLine in output.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    final cols = line.split(',').map((s) => s.trim()).toList();
    if (cols.length < 6) continue;

    final index = cols[0];
    final name = cols[1].isEmpty ? 'NVIDIA GPU $index' : cols[1];
    final util = double.tryParse(cols[2]);
    final temp = double.tryParse(cols[3]);
    final vramUsedMiB = double.tryParse(cols[4]);
    final vramTotalMiB = double.tryParse(cols[5]);

    final int? vramUsed =
        vramUsedMiB != null && vramUsedMiB.isFinite && vramUsedMiB >= 0
        ? (vramUsedMiB * 1024 * 1024).round()
        : null;
    final int? vramTotal =
        vramTotalMiB != null && vramTotalMiB.isFinite && vramTotalMiB > 0
        ? (vramTotalMiB * 1024 * 1024).round()
        : null;
    final double? vramPct = (vramUsed != null && vramTotal != null)
        ? ((vramUsed / vramTotal) * 100.0).clamp(0.0, 100.0)
        : null;

    devices.add(
      GpuDeviceSample(
        id: 'nvidia:$index',
        name: name,
        vendor: 'NVIDIA',
        driver: 'nvidia',
        isIntegrated: false,
        utilization: util != null && util.isFinite
            ? Measurement<double>.valid(
                value: util.clamp(0.0, 100.0),
                unit: '%',
                source: source,
                observedAt: observedAt,
              )
            : Measurement<double>.unavailable(
                unit: '%',
                source: source,
                observedAt: observedAt,
              ),
        temperatureCelsius: temp != null && temp.isFinite
            ? Measurement<double>.valid(
                value: temp,
                unit: 'C',
                source: source,
                observedAt: observedAt,
              )
            : Measurement<double>.unavailable(
                unit: 'C',
                source: source,
                observedAt: observedAt,
              ),
        temperatureLabel: 'gpu',
        vramUsedBytes: vramUsed,
        vramTotalBytes: vramTotal,
        vramPercent: vramPct,
        vramLabel: 'Dedicated VRAM',
        source: source,
        observedAt: observedAt,
        status: util != null || temp != null || vramTotal != null
            ? MetricStatus.valid
            : MetricStatus.unavailable,
      ),
    );
  }
  return List<GpuDeviceSample>.unmodifiable(devices);
}

/// Extracts a concise GPU model name from a single `lspci -s <slot>` line.
String? parseLspciGpuName(String output) {
  final firstLine = output
      .split('\n')
      .map((l) => l.trim())
      .firstWhere((l) => l.isNotEmpty, orElse: () => '');
  if (firstLine.isEmpty) return null;

  final colon = firstLine.indexOf(': ');
  var desc = colon >= 0 ? firstLine.substring(colon + 2).trim() : firstLine;
  // Strip trailing "(rev XX)"
  desc = desc.replaceFirst(RegExp(r'\s*\(rev [0-9a-fA-F]+\)$'), '').trim();
  // Prefer bracketed product name when present (e.g. "[Radeon RX 5500/5500M ...]")
  final brackets = RegExp(r'\[([^\]]+)\]').allMatches(desc).toList();
  if (brackets.isNotEmpty) {
    final last = brackets.last.group(1)!.trim();
    if (last.isNotEmpty && last != 'AMD/ATI') {
      return last;
    }
  }
  return desc.isEmpty ? null : desc;
}

/// Maps common PCI vendor hex IDs to readable vendor names.
String pciVendorName(String? vendorHex) {
  return switch (vendorHex?.trim().toLowerCase()) {
    '0x1002' => 'AMD',
    '0x10de' => 'NVIDIA',
    '0x8086' => 'Intel',
    _ => vendorHex?.trim().isNotEmpty == true ? vendorHex!.trim() : 'Unknown',
  };
}

import '../../core/models/metric_status.dart';
import '../../core/models/telemetry_models.dart';

/// Parsed cumulative CPU jiffies from the aggregate `cpu ` line of `/proc/stat`.
///
/// Linux `/proc/stat` `user` already includes `guest`, and `nice` already
/// includes `guest_nice`, so guest fields are excluded from totals to prevent
/// double counting.
///
/// Convention:
/// - `idleTotal = idle + iowait`
/// - `active = user + nice + system + irq + softirq + steal`
/// - `total = active + idleTotal`
class ProcStatCpuTotals {
  const ProcStatCpuTotals({
    required this.user,
    required this.nice,
    required this.system,
    required this.idle,
    required this.iowait,
    required this.irq,
    required this.softirq,
    required this.steal,
  });

  final int user;
  final int nice;
  final int system;
  final int idle;
  final int iowait;
  final int irq;
  final int softirq;
  final int steal;

  int get idleTotal => idle + iowait;
  int get activeTotal => user + nice + system + irq + softirq + steal;
  int get total => activeTotal + idleTotal;
}

/// Parses the aggregate `cpu ` line from `/proc/stat`.
///
/// Returns null if the aggregate line is missing or malformed.
ProcStatCpuTotals? parseProcStatCpu(String content) {
  for (final rawLine in content.split('\n')) {
    final line = rawLine.trim();
    if (!line.startsWith('cpu ')) continue;
    final parts = line.split(RegExp(r'\s+'));
    // Expected: cpu user nice system idle [iowait irq softirq steal guest guest_nice]
    if (parts.length < 5) return null;

    int? parseAt(int index, {bool requiredField = false}) {
      if (index >= parts.length) {
        return requiredField ? null : 0;
      }
      final parsed = int.tryParse(parts[index]);
      if (parsed == null || parsed < 0) return null;
      return parsed;
    }

    final user = parseAt(1, requiredField: true);
    final nice = parseAt(2, requiredField: true);
    final system = parseAt(3, requiredField: true);
    final idle = parseAt(4, requiredField: true);
    final iowait = parseAt(5);
    final irq = parseAt(6);
    final softirq = parseAt(7);
    final steal = parseAt(8);

    if (user == null ||
        nice == null ||
        system == null ||
        idle == null ||
        iowait == null ||
        irq == null ||
        softirq == null ||
        steal == null) {
      return null;
    }

    // Intentionally ignore parts[9] (guest) and parts[10] (guest_nice).
    return ProcStatCpuTotals(
      user: user,
      nice: nice,
      system: system,
      idle: idle,
      iowait: iowait,
      irq: irq,
      softirq: softirq,
      steal: steal,
    );
  }
  return null;
}

/// Computes CPU utilization percentage (0..100) from two `/proc/stat` snapshots.
///
/// Returns null if the delta is zero, negative, or inconsistent (e.g. counter
/// reset or resume anomaly), signaling the caller to reset baseline instead of
/// emitting bogus values.
double? computeCpuUtilizationPercent(
  ProcStatCpuTotals previous,
  ProcStatCpuTotals current,
) {
  final totalDelta = current.total - previous.total;
  final activeDelta = current.activeTotal - previous.activeTotal;
  final idleDelta = current.idleTotal - previous.idleTotal;

  if (totalDelta <= 0 || activeDelta < 0 || idleDelta < 0) {
    return null;
  }

  final percent = (activeDelta / totalDelta) * 100.0;
  if (!percent.isFinite) return null;
  return percent.clamp(0.0, 100.0);
}

/// Extracts CPU model name and logical processor count from `/proc/cpuinfo`.
({String? modelName, int? logicalCores}) parseProcCpuInfo(String content) {
  String? modelName;
  var processorCount = 0;

  for (final rawLine in content.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    final sep = line.indexOf(':');
    if (sep <= 0) continue;
    final key = line.substring(0, sep).trim();
    final value = line.substring(sep + 1).trim();

    if (key == 'processor') {
      processorCount++;
    } else if (modelName == null &&
        (key == 'model name' || key == 'Model' || key == 'Hardware') &&
        value.isNotEmpty) {
      modelName = value;
    }
  }

  return (
    modelName: modelName,
    logicalCores: processorCount > 0 ? processorCount : null,
  );
}

/// Parses `/proc/meminfo` into a normalized [MemorySample].
///
/// Linux `used = MemTotal - MemAvailable`. `/proc/meminfo` reports KiB (`kB`),
/// converted explicitly to bytes (`* 1024`).
MemorySample parseProcMeminfo(String content, {required DateTime observedAt}) {
  const source = '/proc/meminfo';
  final valuesInBytes = <String, int>{};

  for (final rawLine in content.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    final sep = line.indexOf(':');
    if (sep <= 0) continue;

    final key = line.substring(0, sep).trim();
    final rest = line.substring(sep + 1).trim();
    final parts = rest.split(RegExp(r'\s+'));
    if (parts.isEmpty) continue;

    final amount = int.tryParse(parts[0]);
    if (amount == null || amount < 0) continue;

    final unit = parts.length > 1 ? parts[1].toLowerCase() : 'b';
    final multiplier = switch (unit) {
      'kb' => 1024,
      'mb' => 1024 * 1024,
      'gb' => 1024 * 1024 * 1024,
      _ => 1,
    };

    valuesInBytes[key] = amount * multiplier;
  }

  final memTotal = valuesInBytes['MemTotal'];
  final memAvailable = valuesInBytes['MemAvailable'];

  if (memTotal == null || memTotal <= 0) {
    return MemorySample(
      totalBytes: null,
      usedBytes: null,
      availableBytes: null,
      usedPercent: Measurement<double>.error(
        unit: '%',
        source: source,
        observedAt: observedAt,
        diagnostic: 'Missing or invalid MemTotal in /proc/meminfo',
      ),
      swapTotalBytes: null,
      swapUsedBytes: null,
      swapPercent: null,
      source: source,
      observedAt: observedAt,
      status: MetricStatus.error,
      diagnostic: 'Missing or invalid MemTotal in /proc/meminfo',
    );
  }

  if (memAvailable == null || memAvailable > memTotal) {
    return MemorySample(
      totalBytes: memTotal,
      usedBytes: null,
      availableBytes: memAvailable,
      usedPercent: Measurement<double>.unavailable(
        unit: '%',
        source: source,
        observedAt: observedAt,
        diagnostic: 'MemAvailable missing or exceeds MemTotal in /proc/meminfo',
      ),
      swapTotalBytes: null,
      swapUsedBytes: null,
      swapPercent: null,
      source: source,
      observedAt: observedAt,
      status: MetricStatus.unavailable,
      diagnostic: 'MemAvailable missing or exceeds MemTotal in /proc/meminfo',
    );
  }

  final usedBytes = memTotal - memAvailable;
  final usedPct = ((usedBytes / memTotal) * 100.0).clamp(0.0, 100.0);

  final swapTotal = valuesInBytes['SwapTotal'];
  final swapFree = valuesInBytes['SwapFree'];
  int? swapUsed;
  double? swapPct;

  if (swapTotal != null) {
    if (swapTotal == 0) {
      swapUsed = 0;
      swapPct = null; // Swap disabled: never divide by zero.
    } else if (swapFree != null && swapFree <= swapTotal) {
      swapUsed = swapTotal - swapFree;
      swapPct = ((swapUsed / swapTotal) * 100.0).clamp(0.0, 100.0);
    }
  }

  return MemorySample(
    totalBytes: memTotal,
    usedBytes: usedBytes,
    availableBytes: memAvailable,
    usedPercent: Measurement<double>.valid(
      value: usedPct,
      unit: '%',
      source: source,
      observedAt: observedAt,
      diagnostic: 'used = MemTotal - MemAvailable',
    ),
    swapTotalBytes: swapTotal,
    swapUsedBytes: swapUsed,
    swapPercent: swapPct,
    source: source,
    observedAt: observedAt,
    status: MetricStatus.valid,
  );
}

/// Parses monotonic system uptime in seconds from `/proc/uptime`.
Duration? parseProcUptime(String content) {
  final trimmed = content.trim();
  if (trimmed.isEmpty) return null;
  final firstToken = trimmed.split(RegExp(r'\s+')).first;
  final seconds = double.tryParse(firstToken);
  if (seconds == null || !seconds.isFinite || seconds < 0) return null;
  return Duration(milliseconds: (seconds * 1000).round());
}

/// Parses OS display name from `/etc/os-release`.
String? parseOsRelease(String content) {
  String? prettyName;
  String? name;
  String? versionId;

  for (final rawLine in content.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    final key = line.substring(0, eq).trim();
    var value = line.substring(eq + 1).trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1);
    }
    if (key == 'PRETTY_NAME' && value.isNotEmpty) {
      prettyName = value;
    } else if (key == 'NAME' && value.isNotEmpty) {
      name = value;
    } else if (key == 'VERSION_ID' && value.isNotEmpty) {
      versionId = value;
    }
  }

  if (prettyName != null) return prettyName;
  if (name != null && versionId != null) return '$name $versionId';
  return name;
}

const Set<String> _excludedFsTypes = <String>{
  'autofs',
  'bpf',
  'cgroup',
  'cgroup2',
  'cifs',
  'configfs',
  'davfs',
  'debugfs',
  'devpts',
  'devtmpfs',
  'efivarfs',
  'fuse.gvfsd-fuse',
  'fuse.portal',
  'fuse.snapfuse',
  'fuse.sshfs',
  'fusectl',
  'glusterfs',
  'hugetlbfs',
  'mqueue',
  'nfs',
  'nfs4',
  'nsfs',
  'overlay',
  'proc',
  'pstore',
  'ramfs',
  'rpc_pipefs',
  'securityfs',
  'smb3',
  'smbfs',
  'squashfs',
  'sshfs',
  'sysfs',
  'tmpfs',
  'tracefs',
};

const String _dfSemanticsNote =
    'POSIX df 1-byte blocks; used% = used / total (available excludes reserved blocks)';

/// Parses `df -B1 -P -T` output into deduplicated local [StorageVolume] entries.
///
/// Filters out pseudo, remote, and snap mounts; excludes EFI boot partitions
/// (`/boot/efi`, `/efi`) by default unless [includeEfiPartitions] is true;
/// deduplicates bind mounts of the same device (preferring `/` first, then
/// shortest mount path); handles zero denominators safely.
List<StorageVolume> parseDfOutput(
  String output, {
  bool includeEfiPartitions = false,
}) {
  final lines = output.split('\n');
  if (lines.length <= 1) return const <StorageVolume>[];

  final candidatesByDevice = <String, StorageVolume>{};
  final linePattern = RegExp(
    r'^(\S+)\s+(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(\S+)\s+(.+)$',
  );

  for (var i = 1; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.isEmpty) continue;

    final match = linePattern.firstMatch(line);
    if (match == null) continue;

    final device = match.group(1)!;
    final fsType = match.group(2)!.toLowerCase();
    final totalBytes = int.tryParse(match.group(3)!);
    final usedBytes = int.tryParse(match.group(4)!);
    final availableBytes = int.tryParse(match.group(5)!);
    final mountPoint = match.group(7)!.trim();

    if (totalBytes == null || usedBytes == null || availableBytes == null) {
      continue;
    }

    if (_excludedFsTypes.contains(fsType) ||
        fsType.startsWith('fuse.') ||
        mountPoint.startsWith('/snap/') ||
        mountPoint == '/snap') {
      continue;
    }

    if (!includeEfiPartitions && _isEfiMount(mountPoint, fsType)) {
      continue;
    }

    // Exclude remote network share syntax (host:/path or //host/share).
    if (device.contains(':/') || device.startsWith('//')) {
      continue;
    }

    // Exclude non-device pseudo mounts unless explicitly root.
    if (!device.startsWith('/dev/') && mountPoint != '/') {
      continue;
    }

    final double? usedPercent = totalBytes > 0
        ? ((usedBytes / totalBytes) * 100.0).clamp(0.0, 100.0)
        : null;

    final volume = StorageVolume(
      device: device,
      mountPoint: mountPoint,
      filesystemType: fsType,
      totalBytes: totalBytes,
      usedBytes: usedBytes,
      availableBytes: availableBytes,
      usedPercent: usedPercent,
      semanticsNote: _dfSemanticsNote,
    );

    final existing = candidatesByDevice[device];
    if (existing == null || _isPreferredMount(volume, existing)) {
      candidatesByDevice[device] = volume;
    }
  }

  final volumes = candidatesByDevice.values.toList()
    ..sort((a, b) {
      if (a.mountPoint == '/') return -1;
      if (b.mountPoint == '/') return 1;
      return a.mountPoint.compareTo(b.mountPoint);
    });

  return List<StorageVolume>.unmodifiable(volumes);
}

bool _isEfiMount(String mountPoint, String fsType) {
  final lower = mountPoint.toLowerCase();
  if (lower == '/boot/efi' || lower == '/efi') return true;
  if (fsType == 'vfat' && lower.endsWith('/efi')) return true;
  return false;
}

bool _isPreferredMount(StorageVolume candidate, StorageVolume existing) {
  if (candidate.mountPoint == '/') return true;
  if (existing.mountPoint == '/') return false;
  return candidate.mountPoint.length < existing.mountPoint.length;
}

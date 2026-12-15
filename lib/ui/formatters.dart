import '../core/models/metric_status.dart';
import '../core/models/service_models.dart';

/// Presentation-layer formatters for normalized telemetry values.
///
/// Internal values stay in bytes, 0..100 percentages, and [Duration].
class TelemetryFormatters {
  const TelemetryFormatters._();

  static const List<String> _iecUnits = <String>[
    'B',
    'KiB',
    'MiB',
    'GiB',
    'TiB',
    'PiB',
  ];

  /// Formats [bytes] using IEC binary units (1024 base).
  static String formatBytesIec(int? bytes) {
    if (bytes == null) return '—';
    if (bytes < 0) return 'Invalid';
    if (bytes < 1024) return '$bytes B';

    var value = bytes.toDouble();
    var unitIndex = 0;
    while (value >= 1024.0 && unitIndex < _iecUnits.length - 1) {
      value /= 1024.0;
      unitIndex++;
    }
    final decimals = value >= 100 ? 1 : 2;
    return '${value.toStringAsFixed(decimals)} ${_iecUnits[unitIndex]}';
  }

  /// Formats a normalized 0..100 percentage.
  static String formatPercent(double? percent) {
    if (percent == null || !percent.isFinite) return '—';
    return '${percent.toStringAsFixed(1)}%';
  }

  /// Formats temperature in Celsius.
  static String formatTemperatureC(double? celsius) {
    if (celsius == null || !celsius.isFinite) return '—';
    return '${celsius.toStringAsFixed(1)} °C';
  }

  /// Formats clock frequency from Hz into GHz or MHz.
  static String formatFrequencyHz(double? hz) {
    if (hz == null || !hz.isFinite || hz <= 0) return '—';
    if (hz >= 1000000000.0) {
      return '${(hz / 1000000000.0).toStringAsFixed(2)} GHz';
    }
    return '${(hz / 1000000.0).toStringAsFixed(0)} MHz';
  }

  /// Formats throughput rate in IEC bytes/second (`B/s`, `KiB/s`, `MiB/s`, `GiB/s`).
  static String formatRateBytesPerSec(double? bytesPerSec) {
    if (bytesPerSec == null || !bytesPerSec.isFinite || bytesPerSec < 0) {
      return '—';
    }
    if (bytesPerSec < 1024.0) {
      return '${bytesPerSec.toStringAsFixed(0)} B/s';
    }
    var value = bytesPerSec;
    var unitIndex = 0;
    while (value >= 1024.0 && unitIndex < _iecUnits.length - 1) {
      value /= 1024.0;
      unitIndex++;
    }
    final decimals = value >= 100 ? 1 : 2;
    return '${value.toStringAsFixed(decimals)} ${_iecUnits[unitIndex]}/s';
  }

  /// Formats monotonic uptime as `Xd Xh Xm Xs`.
  static String formatUptime(Duration? uptime) {
    if (uptime == null) return '—';
    final totalSeconds = uptime.inSeconds;
    if (totalSeconds < 0) return '—';

    final days = totalSeconds ~/ 86400;
    final hours = (totalSeconds % 86400) ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;

    final parts = <String>[];
    if (days > 0) parts.add('${days}d');
    if (days > 0 || hours > 0) parts.add('${hours}h');
    if (days > 0 || hours > 0 || minutes > 0) parts.add('${minutes}m');
    parts.add('${seconds}s');
    return parts.join(' ');
  }

  /// Formats wall-clock timestamp as `HH:MM:SS`.
  static String formatClockTime(DateTime time) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }

  /// Formats date and wall-clock time for the chassis footer.
  static String formatFullTimestamp(DateTime time) {
    const weekdays = <String>['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = <String>[
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final wd = weekdays[(time.weekday - 1).clamp(0, 6)];
    final mo = months[(time.month - 1).clamp(0, 11)];
    return '$wd, $mo ${time.day}, ${time.year}  ${formatClockTime(time)}';
  }

  /// Human-readable status label for [MetricStatus].
  static String statusLabel(MetricStatus status) {
    return switch (status) {
      MetricStatus.valid => 'LIVE',
      MetricStatus.warmingUp => 'WARMING UP',
      MetricStatus.unsupported => 'UNSUPPORTED',
      MetricStatus.unavailable => 'UNAVAILABLE',
      MetricStatus.stale => 'STALE',
      MetricStatus.error => 'ERROR',
    };
  }

  /// Human-readable label for optional local [ServiceState].
  static String serviceStateLabel(
    ServiceState state, {
    bool isHermes = false,
    bool isTailscale = false,
    bool isStale = false,
  }) {
    if (isStale) return 'STALE';
    return switch (state) {
      ServiceState.notInstalled => 'NOT INSTALLED',
      ServiceState.installedInactive => 'INACTIVE',
      ServiceState.running => isHermes ? 'RUNNING' : 'ONLINE',
      ServiceState.connected => 'CONNECTED',
      ServiceState.stopped => isTailscale ? 'DAEMON OFF' : 'STOPPED',
      ServiceState.disconnected => 'DISCONNECTED',
      ServiceState.unknown => 'UNKNOWN',
      ServiceState.unavailable => 'UNAVAILABLE',
      ServiceState.error => 'ERROR',
    };
  }

  /// Formats model context window token count concisely (e.g. `32K ctx`).
  static String formatContextLength(int? tokens) {
    if (tokens == null || tokens <= 0) return '—';
    if (tokens >= 1024 && tokens % 1024 == 0) {
      return '${tokens ~/ 1024}K ctx';
    }
    if (tokens >= 1000) {
      return '${(tokens / 1000).toStringAsFixed(1)}K ctx';
    }
    return '$tokens ctx';
  }

  /// Formats Ollama model residency expiration relative to [now].
  static String formatExpiration(DateTime? expiresAt, DateTime now) {
    if (expiresAt == null) return 'No expiry reported';
    final diff = expiresAt.toUtc().difference(now.toUtc());
    if (diff.isNegative) return 'Expiring';
    if (diff.inMinutes >= 60) {
      return 'Expires in ${diff.inHours}h ${diff.inMinutes % 60}m';
    }
    if (diff.inMinutes >= 1) {
      return 'Expires in ${diff.inMinutes}m ${diff.inSeconds % 60}s';
    }
    return 'Expires in ${diff.inSeconds}s';
  }
}

/// Explicit lifecycle/validity states for telemetry measurements.
///
/// Production code must never substitute synthetic numbers when data is
/// unavailable, unsupported, warming up, stale, or failed.
enum MetricStatus { valid, warmingUp, unsupported, unavailable, stale, error }

/// Immutable, normalized measurement wrapper with explicit status metadata.
class Measurement<T> {
  const Measurement({
    required this.value,
    required this.unit,
    required this.source,
    required this.observedAt,
    required this.status,
    this.diagnostic,
    this.staleSince,
  });

  const Measurement.valid({
    required T value,
    required String unit,
    required String source,
    required DateTime observedAt,
    String? diagnostic,
  }) : this(
         value: value,
         unit: unit,
         source: source,
         observedAt: observedAt,
         status: MetricStatus.valid,
         diagnostic: diagnostic,
       );

  const Measurement.warmingUp({
    required String unit,
    required String source,
    required DateTime observedAt,
    String? diagnostic,
  }) : this(
         value: null,
         unit: unit,
         source: source,
         observedAt: observedAt,
         status: MetricStatus.warmingUp,
         diagnostic: diagnostic,
       );

  const Measurement.unsupported({
    required String unit,
    required String source,
    required DateTime observedAt,
    String? diagnostic,
  }) : this(
         value: null,
         unit: unit,
         source: source,
         observedAt: observedAt,
         status: MetricStatus.unsupported,
         diagnostic: diagnostic,
       );

  const Measurement.unavailable({
    required String unit,
    required String source,
    required DateTime observedAt,
    String? diagnostic,
  }) : this(
         value: null,
         unit: unit,
         source: source,
         observedAt: observedAt,
         status: MetricStatus.unavailable,
         diagnostic: diagnostic,
       );

  const Measurement.error({
    required String unit,
    required String source,
    required DateTime observedAt,
    required String diagnostic,
  }) : this(
         value: null,
         unit: unit,
         source: source,
         observedAt: observedAt,
         status: MetricStatus.error,
         diagnostic: diagnostic,
       );

  final T? value;
  final String unit;
  final String source;
  final DateTime observedAt;
  final MetricStatus status;
  final String? diagnostic;
  final DateTime? staleSince;

  bool get hasValue =>
      value != null &&
      (status == MetricStatus.valid || status == MetricStatus.stale);

  /// Returns a stale copy preserving the last known value alongside a visible
  /// stale timestamp and reason.
  Measurement<T> markStale({required DateTime at, String? diagnostic}) {
    if (value == null) {
      return Measurement<T>.unavailable(
        unit: unit,
        source: source,
        observedAt: at,
        diagnostic: diagnostic ?? this.diagnostic,
      );
    }
    return Measurement<T>(
      value: value,
      unit: unit,
      source: source,
      observedAt: observedAt,
      status: MetricStatus.stale,
      diagnostic: diagnostic ?? this.diagnostic,
      staleSince: staleSince ?? observedAt,
    );
  }

  Duration? staleAge(DateTime now) {
    if (status != MetricStatus.stale) return null;
    final anchor = staleSince ?? observedAt;
    final delta = now.difference(anchor);
    return delta.isNegative ? Duration.zero : delta;
  }
}

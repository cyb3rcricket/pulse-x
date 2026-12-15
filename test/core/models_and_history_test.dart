import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/core/models/metric_status.dart';
import 'package:pulse_x/core/sampling/bounded_history.dart';
import 'package:pulse_x/platforms/linux/linux_proc_parsers.dart';
import 'package:pulse_x/ui/formatters.dart';

void main() {
  group('T08: Models, bounded history, stale age, and formatters', () {
    test('BoundedHistory enforces maxSamples and preserves invalid samples as gaps', () {
      final history = BoundedHistory<Measurement<double>>(maxSamples: 3);
      final t0 = DateTime(2026, 12, 12, 12, 0, 0);

      history.add(
        Measurement<double>.valid(
          value: 10.0,
          unit: '%',
          source: 'cpu',
          observedAt: t0,
        ),
      );
      history.add(
        Measurement<double>.unavailable(
          unit: '%',
          source: 'cpu',
          observedAt: t0.add(const Duration(seconds: 1)),
        ),
      );
      history.add(
        Measurement<double>.valid(
          value: 25.0,
          unit: '%',
          source: 'cpu',
          observedAt: t0.add(const Duration(seconds: 2)),
        ),
      );
      history.add(
        Measurement<double>.valid(
          value: 30.0,
          unit: '%',
          source: 'cpu',
          observedAt: t0.add(const Duration(seconds: 3)),
        ),
      );

      final items = history.toUnmodifiableList();
      expect(items.length, 3);
      // Oldest (10.0) dropped; unavailable gap preserved with null value (not 0).
      expect(items[0].status, MetricStatus.unavailable);
      expect(items[0].value, isNull);
      expect(items[1].value, 25.0);
      expect(items[2].value, 30.0);
    });

    test(
      'Measurement.markStale retains last known value and computes stale age',
      () {
        final t0 = DateTime(2026, 12, 12, 12, 0, 0);
        final valid = Measurement<double>.valid(
          value: 42.0,
          unit: '%',
          source: 'cpu',
          observedAt: t0,
        );
        final stale = valid.markStale(
          at: t0.add(const Duration(seconds: 5)),
          diagnostic: 'Collector paused',
        );
        expect(stale.status, MetricStatus.stale);
        expect(stale.hasValue, isTrue);
        expect(stale.value, 42.0);
        expect(
          stale.staleAge(t0.add(const Duration(seconds: 12))),
          const Duration(seconds: 12),
        );
      },
    );

    test('parses /proc/uptime and /etc/os-release and formats IEC units', () {
      expect(
        parseProcUptime('3661.50 1234.00'),
        const Duration(milliseconds: 3661500),
      );
      expect(parseProcUptime('invalid'), isNull);
      expect(
        parseOsRelease('NAME="Zorin OS"\nPRETTY_NAME="Zorin OS 18.2"\n'),
        'Zorin OS 18.2',
      );
      expect(TelemetryFormatters.formatBytesIec(1024), '1.00 KiB');
      expect(
        TelemetryFormatters.formatBytesIec(1024 * 1024 * 1024),
        '1.00 GiB',
      );
      expect(
        TelemetryFormatters.formatUptime(
          const Duration(days: 1, hours: 2, minutes: 3, seconds: 4),
        ),
        '1d 2h 3m 4s',
      );
    });
  });
}

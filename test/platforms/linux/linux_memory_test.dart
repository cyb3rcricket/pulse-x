import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/core/models/metric_status.dart';
import 'package:pulse_x/platforms/linux/linux_proc_parsers.dart';

void main() {
  group('T02: Linux /proc/meminfo parser', () {
    final now = DateTime(2026, 12, 12, 12, 0, 0);

    test(
      'computes used = MemTotal - MemAvailable in bytes and handles swap',
      () {
        const meminfo = '''
MemTotal:       16384000 kB
MemFree:         2000000 kB
MemAvailable:   12288000 kB
SwapTotal:       2097152 kB
SwapFree:        1048576 kB
''';
        final sample = parseProcMeminfo(meminfo, observedAt: now);
        expect(sample.status, MetricStatus.valid);
        expect(sample.totalBytes, 16384000 * 1024);
        expect(sample.availableBytes, 12288000 * 1024);
        expect(sample.usedBytes, (16384000 - 12288000) * 1024);
        expect(sample.usedPercent.value, closeTo(25.0, 0.0001));
        expect(sample.swapTotalBytes, 2097152 * 1024);
        expect(sample.swapUsedBytes, 1048576 * 1024);
        expect(sample.swapPercent, closeTo(50.0, 0.0001));
        expect(sample.swapDisabled, isFalse);
      },
    );

    test('handles disabled swap (SwapTotal == 0) without division by zero', () {
      const meminfo = '''
MemTotal:       8000000 kB
MemAvailable:   4000000 kB
SwapTotal:            0 kB
SwapFree:             0 kB
''';
      final sample = parseProcMeminfo(meminfo, observedAt: now);
      expect(sample.status, MetricStatus.valid);
      expect(sample.swapDisabled, isTrue);
      expect(sample.swapTotalBytes, 0);
      expect(sample.swapUsedBytes, 0);
      expect(sample.swapPercent, isNull);
    });

    test('returns error or unavailable on missing/inconsistent fields', () {
      final missingTotal = parseProcMeminfo(
        'MemAvailable: 1000 kB',
        observedAt: now,
      );
      expect(missingTotal.status, MetricStatus.error);
      expect(missingTotal.usedPercent.value, isNull);

      final missingAvail = parseProcMeminfo(
        'MemTotal: 1000 kB',
        observedAt: now,
      );
      expect(missingAvail.status, MetricStatus.unavailable);
      expect(missingAvail.usedPercent.value, isNull);

      final inconsistent = parseProcMeminfo(
        'MemTotal: 1000 kB\nMemAvailable: 2000 kB\n',
        observedAt: now,
      );
      expect(inconsistent.status, MetricStatus.unavailable);
      expect(inconsistent.usedPercent.value, isNull);
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/core/models/metric_status.dart';
import 'package:pulse_x/platforms/linux/linux_proc_parsers.dart';
import 'package:pulse_x/platforms/linux/linux_telemetry_providers.dart';

import '../../helpers/fakes.dart';

void main() {
  group('T01: Linux CPU parser and provider', () {
    test('excludes guest and guest_nice from totals and counts iowait as idle', () {
      // cpu user nice system idle iowait irq softirq steal guest guest_nice
      // T1: active = 100+0+50+0+0+0 = 150, idle = 800+50 = 850, total = 1000
      // guest=40, guest_nice=10 must NOT be added to total.
      const stat1 =
          'cpu  100 0 50 800 50 0 0 0 40 10\ncpu0 50 0 25 400 25 0 0 0 20 5\n';
      // T2: active = 150+0+75+5+0+0 = 230 (+80), idle = 900+70 = 970 (+120), total = 1200 (+200)
      // Utilization = 80 / 200 = 40.0%
      // Even though guest jumped by +999, utilization must stay 40.0%.
      const stat2 = 'cpu  150 0 75 900 70 5 0 0 1039 500\n';

      final t1 = parseProcStatCpu(stat1);
      final t2 = parseProcStatCpu(stat2);
      expect(t1, isNotNull);
      expect(t2, isNotNull);
      expect(t1!.total, 1000);
      expect(t1.idleTotal, 850);
      expect(t1.activeTotal, 150);

      final pct = computeCpuUtilizationPercent(t1, t2!);
      expect(pct, closeTo(40.0, 0.0001));
    });

    test('returns null on zero delta or negative/reset counter delta', () {
      final t1 = parseProcStatCpu('cpu  200 0 100 700 0 0 0 0 0 0')!;
      final same = parseProcStatCpu('cpu  200 0 100 700 0 0 0 0 0 0')!;
      final reset = parseProcStatCpu('cpu  10 0 5 50 0 0 0 0 0 0')!;

      expect(computeCpuUtilizationPercent(t1, same), isNull);
      expect(computeCpuUtilizationPercent(t1, reset), isNull);
    });

    test('provider reports warmingUp on first sample, valid on second, and resets cleanly', () async {
      final clock = FakeClock(DateTime(2026, 12, 12, 12, 0, 0));
      final files = FakeFileReader(<String, String>{
        '/proc/cpuinfo': 'processor\t: 0\nmodel name\t: Test Ryzen CPU\n\nprocessor\t: 1\nmodel name\t: Test Ryzen CPU\n',
        '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
      });
      final provider = LinuxCpuProvider(fileReader: files, clock: clock);

      final first = await provider.sample();
      expect(first.utilization.status, MetricStatus.warmingUp);
      expect(first.utilization.value, isNull);
      expect(first.logicalCores, 2);
      expect(first.modelName, 'Test Ryzen CPU');

      clock.advance(const Duration(seconds: 1));
      files.files['/proc/stat'] = 'cpu  150 0 150 900 0 0 0 0 0 0\n';
      final second = await provider.sample();
      expect(second.utilization.status, MetricStatus.valid);
      expect(second.utilization.value, closeTo(50.0, 0.001));

      // Counter reset -> unavailable, not negative/NaN, and re-establishes baseline.
      clock.advance(const Duration(seconds: 1));
      files.files['/proc/stat'] = 'cpu  10 0 10 80 0 0 0 0 0 0\n';
      final resetSample = await provider.sample();
      expect(resetSample.utilization.status, MetricStatus.unavailable);
      expect(resetSample.utilization.value, isNull);

      // Next sample after reset uses the new baseline.
      clock.advance(const Duration(seconds: 1));
      files.files['/proc/stat'] = 'cpu  35 0 10 155 0 0 0 0 0 0\n';
      final recovered = await provider.sample();
      expect(recovered.utilization.status, MetricStatus.valid);
      expect(recovered.utilization.value, closeTo(25.0, 0.001));

      // Explicit resetBaseline returns to warmingUp.
      provider.resetBaseline();
      final afterExplicitReset = await provider.sample();
      expect(afterExplicitReset.utilization.status, MetricStatus.warmingUp);
    });

    test('provider reports error on malformed /proc/stat', () async {
      final clock = FakeClock(DateTime(2026, 12, 12, 12, 0, 0));
      final files = FakeFileReader(<String, String>{
        '/proc/stat': 'not a valid stat file',
      });
      final provider = LinuxCpuProvider(fileReader: files, clock: clock);
      final sample = await provider.sample();
      expect(sample.utilization.status, MetricStatus.error);
      expect(sample.utilization.value, isNull);
    });
  });
}

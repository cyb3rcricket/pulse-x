import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/core/models/metric_status.dart';
import 'package:pulse_x/core/providers/telemetry_provider_factory.dart';
import 'package:pulse_x/platforms/linux/linux_telemetry_providers.dart';

import '../helpers/fakes.dart';

void main() {
  group('T11: TelemetryProviderFactory platform dispatch', () {
    test('returns Linux providers on linux', () {
      final providers = TelemetryProviderFactory.create(
        operatingSystemOverride: 'linux',
        clock: FakeClock(DateTime(2026, 12, 12, 12, 0, 0)),
        fileReader: FakeFileReader(),
        commandRunner: FakeCommandRunner(
          (_, _) async => throw UnimplementedError(),
        ),
      );

      expect(providers.platformName, 'linux');
      expect(providers.isSupported, isTrue);
      expect(providers.cpu, isA<LinuxCpuProvider>());
      expect(providers.memory, isA<LinuxMemoryProvider>());
      expect(providers.storage, isA<LinuxStorageProvider>());
      expect(providers.systemInfo, isA<LinuxSystemInfoProvider>());
      providers.dispose();
    });

    test(
      'returns explicit unsupported providers on unimplemented platforms',
      () async {
        for (final os in const <String>['windows', 'macos']) {
          final providers = TelemetryProviderFactory.create(
            operatingSystemOverride: os,
            clock: FakeClock(DateTime(2026, 12, 12, 12, 0, 0)),
          );

          expect(providers.platformName, os);
          expect(providers.isSupported, isFalse);

          final cpu = await providers.cpu.sample();
          final mem = await providers.memory.sample();
          final storage = await providers.storage.sample();
          final sys = await providers.systemInfo.sample();

          expect(cpu.utilization.status, MetricStatus.unsupported);
          expect(cpu.utilization.value, isNull);
          expect(mem.status, MetricStatus.unsupported);
          expect(storage.status, MetricStatus.unsupported);
          expect(sys.status, MetricStatus.unsupported);

          providers.dispose();
        }
      },
    );
  });
}

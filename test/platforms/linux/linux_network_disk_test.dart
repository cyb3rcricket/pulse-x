import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/core/models/metric_status.dart';
import 'package:pulse_x/platforms/linux/linux_hardware_parsers.dart';
import 'package:pulse_x/platforms/linux/linux_hardware_providers.dart';

import '../../helpers/fakes.dart';

void main() {
  group('T04: Linux network and disk I/O parsers and providers', () {
    test('parseProcNetDev excludes loopback, VPN, and virtual interfaces', () {
      const netDev = '''
Inter-|   Receive                                                |  Transmit
 face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed
    lo: 1000 10 0 0 0 0 0 0 1000 10 0 0 0 0 0 0
tailscale0: 5000 10 0 0 0 0 0 0 5000 10 0 0 0 0 0 0
docker0: 2000 10 0 0 0 0 0 0 2000 10 0 0 0 0 0 0
wlp12s0: 10000 50 0 0 0 0 0 0 4000 20 0 0 0 0 0 0
enp13s0: 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
''';
      final parsed = parseProcNetDev(netDev);
      expect(parsed.keys, unorderedEquals(<String>['wlp12s0', 'enp13s0']));
      expect(parsed['wlp12s0']!.rxBytes, 10000);
      expect(parsed['wlp12s0']!.txBytes, 4000);
    });

    test('LinuxNetworkProvider uses monotonic elapsed time, handles reset and interface switch', () async {
      final clock = FakeClock(DateTime(2026, 12, 12, 12, 0, 0));
      final files = FakeFileReader(<String, String>{
        '/sys/class/net/wlp12s0/operstate': 'up\n',
        '/sys/class/net/enp13s0/operstate': 'down\n',
        '/proc/net/dev': '''
Inter-| Receive | Transmit
 face |bytes packets errs drop fifo frame compressed multicast|bytes packets errs drop fifo colls carrier compressed
wlp12s0: 10000 1 0 0 0 0 0 0 2000 1 0 0 0 0 0 0
enp13s0: 500 1 0 0 0 0 0 0 100 1 0 0 0 0 0 0
''',
      });

      final provider = LinuxNetworkProvider(fileReader: files, clock: clock);

      // First sample: warming up baseline
      final s1 = await provider.sample();
      expect(s1.status, MetricStatus.warmingUp);
      expect(s1.interfaceName, 'wlp12s0');
      expect(s1.rxBytesPerSec.value, isNull);

      // Advance 2 seconds: +4096 RX, +2048 TX -> 2048 B/s RX, 1024 B/s TX
      clock.advance(const Duration(seconds: 2));
      files.files['/proc/net/dev'] = '''
Inter-| Receive | Transmit
 face |bytes packets errs drop fifo frame compressed multicast|bytes packets errs drop fifo colls carrier compressed
wlp12s0: 14096 2 0 0 0 0 0 0 4048 2 0 0 0 0 0 0
enp13s0: 500 1 0 0 0 0 0 0 100 1 0 0 0 0 0 0
''';
      final s2 = await provider.sample();
      expect(s2.status, MetricStatus.valid);
      expect(s2.rxBytesPerSec.value, closeTo(2048.0, 0.01));
      expect(s2.txBytesPerSec.value, closeTo(1024.0, 0.01));

      // Counter rollover / reset -> unavailable, not negative
      clock.advance(const Duration(seconds: 1));
      files.files['/proc/net/dev'] = '''
Inter-| Receive | Transmit
 face |bytes packets errs drop fifo frame compressed multicast|bytes packets errs drop fifo colls carrier compressed
wlp12s0: 100 1 0 0 0 0 0 0 50 1 0 0 0 0 0 0
enp13s0: 500 1 0 0 0 0 0 0 100 1 0 0 0 0 0 0
''';
      final s3 = await provider.sample();
      expect(s3.status, MetricStatus.unavailable);
      expect(s3.rxBytesPerSec.value, isNull);

      // Switching interface invalidates baseline -> warmingUp
      provider.selectInterface('enp13s0');
      clock.advance(const Duration(seconds: 1));
      final s4 = await provider.sample();
      expect(s4.interfaceName, 'enp13s0');
      expect(s4.status, MetricStatus.warmingUp);
    });

    test('parseProcDiskstats excludes partitions and LinuxDiskIoProvider computes monotonic R/W rates', () async {
      final clock = FakeClock(DateTime(2026, 12, 12, 12, 0, 0));
      final files = FakeFileReader(<String, String>{
        '/proc/diskstats': '''
   8       0 sda 100 0 1000 0 50 0 2000 0 0 0 0 0 0 0 0 0 0
   8       1 sda1 100 0 1000 0 50 0 2000 0 0 0 0 0 0 0 0 0 0
 259       0 nvme0n1 10 0 500 0 20 0 600 0 0 0 0 0 0 0 0 0 0
 259       1 nvme0n1p1 10 0 500 0 20 0 600 0 0 0 0 0 0 0 0 0 0
   7       0 loop0 1 0 10 0 0 0 0 0 0 0 0 0 0 0 0 0 0
''',
      });

      final parsed = parseProcDiskstats(files.files['/proc/diskstats']!);
      expect(parsed.keys, unorderedEquals(<String>['sda', 'nvme0n1']));

      final provider = LinuxDiskIoProvider(fileReader: files, clock: clock);
      final first = await provider.sample();
      expect(first.status, MetricStatus.warmingUp);
      expect(first.devices, <String>['nvme0n1', 'sda']);

      // Advance 2s: sda reads +200 sectors (102400 B -> 51200 B/s), writes +40 sectors (20480 B -> 10240 B/s)
      clock.advance(const Duration(seconds: 2));
      files.files['/proc/diskstats'] = '''
   8       0 sda 110 0 1200 0 60 0 2040 0 0 0 0 0 0 0 0 0 0
 259       0 nvme0n1 10 0 500 0 20 0 600 0 0 0 0 0 0 0 0 0 0
''';
      final second = await provider.sample();
      expect(second.status, MetricStatus.valid);
      expect(second.readBytesPerSec.value, closeTo(51200.0, 0.01));
      expect(second.writeBytesPerSec.value, closeTo(10240.0, 0.01));
      expect(second.isActive, isTrue);
    });
  });
}

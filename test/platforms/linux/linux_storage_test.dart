import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/core/models/metric_status.dart';
import 'package:pulse_x/core/providers/io_abstractions.dart';
import 'package:pulse_x/platforms/linux/linux_proc_parsers.dart';
import 'package:pulse_x/platforms/linux/linux_telemetry_providers.dart';

import '../../helpers/fakes.dart';

void main() {
  group('T03: Linux storage parser and provider', () {
    test('filters pseudo/remote/snap mounts, deduplicates bind mounts, preserves spaces', () {
      const dfOutput = '''
Filesystem     Type     1B-blocks        Used   Available Capacity Mounted on
tmpfs          tmpfs   3145728000     1048576  3144679424       1% /run
/dev/sda1      vfat     535801856     6438912   529362944       2% /boot/efi
/dev/sda2      ext4   240000000000 60000000000 168000000000      27% /
/dev/sda2      ext4   240000000000 60000000000 168000000000      27% /var/lib/bind
/dev/sdb2      ntfs3  4000000000000 1000000000000 3000000000000      25% /mnt/My Backups
/dev/loop0     squashfs 104857600 104857600           0     100% /snap/core/1
nas.local:/vol nfs4   10000000000 5000000000  5000000000      50% /mnt/nas
/dev/sdc1      ext4             0          0           0        - /mnt/zero
''';

      // Default excludes /boot/efi
      final volumes = parseDfOutput(dfOutput);
      expect(volumes.length, 3);
      expect(volumes[0].mountPoint, '/');
      expect(volumes[0].usedPercent, closeTo(25.0, 0.001));
      expect(volumes[1].mountPoint, '/mnt/My Backups');
      expect(volumes[1].filesystemType, 'ntfs3');
      expect(volumes[1].usedPercent, closeTo(25.0, 0.001));
      // Zero denominator handled safely without NaN.
      expect(volumes[2].mountPoint, '/mnt/zero');
      expect(volumes[2].usedPercent, isNull);

      // Optional EFI inclusion retains /boot/efi when requested
      final withEfi = parseDfOutput(dfOutput, includeEfiPartitions: true);
      expect(withEfi.any((v) => v.mountPoint == '/boot/efi'), isTrue);
      expect(withEfi.length, 4);
    });

    test(
      'handles removable mount disappearing and command timeout gracefully',
      () async {
        final clock = FakeClock(DateTime(2026, 12, 12, 12, 0, 0));
        var includeRemovable = true;
        var shouldTimeout = false;

        final runner = FakeCommandRunner((executable, args) async {
          expect(executable, 'df');
          expect(args.take(4), <String>['-l', '-B1', '-P', '-T']);
          expect(args, containsAllInOrder(<String>['-x', 'fuse.sshfs']));
          if (shouldTimeout) {
            return const CommandResult(
              exitCode: -1,
              stdout: '',
              stderr: 'Command timed out',
              timedOut: true,
            );
          }
          final extra = includeRemovable
              ? '/dev/sdb2 fuseblk 2000 1000 1000 50% /mnt/Backups\n'
              : '';
          return CommandResult(
            exitCode: 0,
            stdout:
                'Filesystem Type 1B-blocks Used Available Capacity Mounted on\n'
                '/dev/sda2 ext4 1000 250 700 26% /\n$extra',
            stderr: '',
          );
        });

        final provider = LinuxStorageProvider(
          commandRunner: runner,
          clock: clock,
        );

        final first = await provider.sample();
        expect(first.status, MetricStatus.valid);
        expect(first.volumes.length, 2);

        includeRemovable = false;
        final afterUnmount = await provider.sample();
        expect(afterUnmount.status, MetricStatus.valid);
        expect(afterUnmount.volumes.length, 1);
        expect(afterUnmount.volumes.first.mountPoint, '/');

        shouldTimeout = true;
        final timedOut = await provider.sample();
        expect(timedOut.status, MetricStatus.error);
        expect(timedOut.volumes, isEmpty);
      },
    );
  });
}

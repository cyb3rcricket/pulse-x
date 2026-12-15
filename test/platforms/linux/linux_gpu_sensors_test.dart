import 'package:flutter_test/flutter_test.dart';
import 'package:pulse_x/core/models/metric_status.dart';
import 'package:pulse_x/core/providers/io_abstractions.dart';
import 'package:pulse_x/platforms/linux/linux_hardware_parsers.dart';
import 'package:pulse_x/platforms/linux/linux_hardware_providers.dart';
import 'package:pulse_x/platforms/linux/linux_telemetry_providers.dart';

import '../../helpers/fakes.dart';

void main() {
  group('T05: Linux multi-GPU, CPU sensors, and swap activity', () {
    test('discovers dual AMD GPUs, prefers discrete GPU, and labels integrated as Shared / UMA', () async {
      final clock = FakeClock(DateTime(2026, 12, 12, 12, 0, 0));
      final files = FakeFileReader(
        <String, String>{
          '/sys/class/drm/card1/device/vendor': '0x1002\n',
          '/sys/class/drm/card1/device/device': '0x7340\n',
          '/sys/class/drm/card1/device/boot_vga': '1\n',
          '/sys/class/drm/card1/device/gpu_busy_percent': '28\n',
          '/sys/class/drm/card1/device/mem_info_vram_used': '1610612736\n',
          '/sys/class/drm/card1/device/mem_info_vram_total': '4294967296\n',
          '/sys/class/drm/card1/device/uevent': 'PCI_SLOT_NAME=0000:03:00.0\n',
          '/sys/class/drm/card1/device/hwmon/hwmon3/temp1_input': '54000\n',
          '/sys/class/drm/card1/device/hwmon/hwmon3/temp1_label': 'edge\n',
          '/sys/class/drm/card2/device/vendor': '0x1002\n',
          '/sys/class/drm/card2/device/device': '0x1638\n',
          '/sys/class/drm/card2/device/boot_vga': '0\n',
          '/sys/class/drm/card2/device/gpu_busy_percent': '0\n',
          '/sys/class/drm/card2/device/mem_info_vram_used': '16777216\n',
          '/sys/class/drm/card2/device/mem_info_vram_total': '536870912\n',
          '/sys/class/drm/card2/device/uevent': 'PCI_SLOT_NAME=0000:0e:00.0\n',
          '/sys/class/drm/card2/device/hwmon/hwmon4/temp1_input': '38000\n',
        },
        <String, List<String>>{
          '/sys/class/drm': <String>[
            '/sys/class/drm/card1',
            '/sys/class/drm/card1-DP-1',
            '/sys/class/drm/card2',
            '/sys/class/drm/renderD128',
          ],
          '/sys/class/drm/card1/device/hwmon': <String>[
            '/sys/class/drm/card1/device/hwmon/hwmon3',
          ],
          '/sys/class/drm/card2/device/hwmon': <String>[
            '/sys/class/drm/card2/device/hwmon/hwmon4',
          ],
        },
        <String, String>{
          '/sys/class/drm/card1/device/driver': '/sys/bus/pci/drivers/amdgpu',
          '/sys/class/drm/card2/device/driver': '/sys/bus/pci/drivers/amdgpu',
        },
      );

      final runner = FakeCommandRunner((exe, args) async {
        if (exe == 'lspci' && args.contains('0000:03:00.0')) {
          return const CommandResult(
            exitCode: 0,
            stdout: '03:00.0 VGA compatible controller: Advanced Micro Devices, Inc. [AMD/ATI] Navi 14 [Radeon RX 5500] (rev c7)\n',
            stderr: '',
          );
        }
        if (exe == 'lspci' && args.contains('0000:0e:00.0')) {
          return const CommandResult(
            exitCode: 0,
            stdout: '0e:00.0 VGA compatible controller: Advanced Micro Devices, Inc. [AMD/ATI] Cezanne [Radeon Vega Series] (rev c9)\n',
            stderr: '',
          );
        }
        return const CommandResult(
          exitCode: 1,
          stdout: '',
          stderr: 'not found',
        );
      });

      final provider = LinuxGpuProvider(
        fileReader: files,
        commandRunner: runner,
        clock: clock,
      );

      final sample = await provider.sample();
      expect(sample.status, MetricStatus.valid);
      expect(sample.devices.length, 2);

      // Discrete RX 5500 selected by default
      final primary = sample.selectedDevice!;
      expect(primary.name, 'Radeon RX 5500');
      expect(primary.isIntegrated, isFalse);
      expect(primary.vramLabel, 'Dedicated VRAM');
      expect(primary.utilization.value, 28.0);
      expect(primary.temperatureCelsius.value, closeTo(54.0, 0.01));

      // Switch to integrated Cezanne Vega
      provider.selectDevice(sample.devices[1].id);
      final switched = await provider.sample();
      expect(switched.selectedDevice!.name, 'Radeon Vega Series');
      expect(switched.selectedDevice!.isIntegrated, isTrue);
      expect(switched.selectedDevice!.vramLabel, 'Shared / UMA');
    });

    test('parses nvidia-smi CSV and handles malformed lines safely', () {
      final now = DateTime(2026, 12, 12, 12, 0, 0);
      const csv = '''
0, NVIDIA GeForce RTX 4070, 42, 61, 4096, 12288
malformed line
1, NVIDIA GPU 1, [N/A], [N/A], 0, 0
''';
      final devices = parseNvidiaSmiCsv(csv, observedAt: now);
      expect(devices.length, 2);
      expect(devices[0].name, 'NVIDIA GeForce RTX 4070');
      expect(devices[0].utilization.value, 42.0);
      expect(devices[0].temperatureCelsius.value, 61.0);
      expect(devices[0].vramUsedBytes, 4096 * 1024 * 1024);
      expect(devices[1].utilization.status, MetricStatus.unavailable);
      expect(devices[1].vramPercent, isNull);
    });

    test('LinuxCpuProvider reads k10temp and scaling_cur_freq; LinuxMemoryProvider reads vmstat swap activity', () async {
      final clock = FakeClock(DateTime(2026, 12, 12, 12, 0, 0));
      final files = FakeFileReader(
        <String, String>{
          '/proc/stat': 'cpu  100 0 100 800 0 0 0 0 0 0\n',
          '/proc/cpuinfo': 'processor\t: 0\nmodel name\t: Test Ryzen\n',
          '/sys/class/hwmon/hwmon0/name': 'acpitz\n',
          '/sys/class/hwmon/hwmon0/temp1_input': '30000\n',
          '/sys/class/hwmon/hwmon1/name': 'k10temp\n',
          '/sys/class/hwmon/hwmon1/temp1_input': '45500\n',
          '/sys/class/hwmon/hwmon1/temp1_label': 'Tctl\n',
          '/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq': '3600000\n',
          '/sys/devices/system/cpu/cpu1/cpufreq/scaling_cur_freq': '3800000\n',
          '/proc/meminfo': 'MemTotal: 16000000 kB\nMemAvailable: 8000000 kB\nSwapTotal: 2000000 kB\nSwapFree: 1000000 kB\n',
          '/proc/vmstat': 'pswpin 100\npswpout 200\n',
        },
        <String, List<String>>{
          '/sys/class/hwmon': <String>[
            '/sys/class/hwmon/hwmon0',
            '/sys/class/hwmon/hwmon1',
          ],
          '/sys/devices/system/cpu': <String>[
            '/sys/devices/system/cpu/cpu0',
            '/sys/devices/system/cpu/cpu1',
          ],
        },
      );

      final cpuProvider = LinuxCpuProvider(fileReader: files, clock: clock);
      final cpuSample = await cpuProvider.sample();
      expect(cpuSample.temperatureCelsius!.value, closeTo(45.5, 0.01));
      expect(cpuSample.temperatureSensorLabel, 'k10temp (Tctl)');
      expect(cpuSample.clockFrequencyHz!.value, closeTo(3700000000.0, 1.0));

      final memProvider = LinuxMemoryProvider(fileReader: files, clock: clock);
      final mem1 = await memProvider.sample();
      expect(mem1.swapInPagesPerSec!.status, MetricStatus.warmingUp);

      clock.advance(const Duration(seconds: 2));
      files.files['/proc/vmstat'] = 'pswpin 120\npswpout 250\n';
      final mem2 = await memProvider.sample();
      expect(mem2.swapInPagesPerSec!.value, closeTo(10.0, 0.01));
      expect(mem2.swapOutPagesPerSec!.value, closeTo(25.0, 0.01));
    });
  });
}

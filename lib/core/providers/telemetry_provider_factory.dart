import 'dart:io';

import '../../platforms/linux/linux_telemetry_providers.dart';
import 'io_abstractions.dart';
import 'telemetry_providers.dart';

/// Selects platform-specific telemetry providers at startup.
///
/// Unimplemented platforms (Windows, macOS, etc.) explicitly receive
/// [UnsupportedTelemetryProviderSet] rather than Linux fallbacks or fixtures.
class TelemetryProviderFactory {
  const TelemetryProviderFactory._();

  static TelemetryProviderSet create({
    String? operatingSystemOverride,
    Clock? clock,
    FileReader? fileReader,
    CommandRunner? commandRunner,
  }) {
    final effectiveClock = clock ?? SystemClock();
    final os = (operatingSystemOverride ?? Platform.operatingSystem)
        .toLowerCase();

    if (os == 'linux') {
      return createLinuxProviderSet(
        fileReader: fileReader ?? const IoFileReader(),
        commandRunner: commandRunner ?? const IoCommandRunner(),
        clock: effectiveClock,
      );
    }

    return UnsupportedTelemetryProviderSet(
      platformName: os,
      clock: effectiveClock,
    );
  }
}

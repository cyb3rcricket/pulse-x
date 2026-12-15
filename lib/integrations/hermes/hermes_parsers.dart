import 'dart:convert';

import '../../core/models/service_models.dart';

/// Parsed result from `hermes gateway service-status --json`.
class HermesServiceDescriptor {
  const HermesServiceDescriptor({
    required this.available,
    required this.installed,
    required this.enabled,
    this.backend,
  });

  final bool available;
  final bool installed;
  final bool enabled;
  final String? backend;
}

/// Parses the single-line JSON emitted by `hermes gateway service-status --json`.
///
/// Returns null if the output is malformed or missing expected boolean fields.
HermesServiceDescriptor? parseHermesServiceStatusJson(String output) {
  final line = output
      .split('\n')
      .map((l) => l.trim())
      .firstWhere((l) => l.startsWith('{'), orElse: () => '');
  if (line.isEmpty) return null;

  try {
    final decoded = jsonDecode(line);
    if (decoded is! Map<String, dynamic>) return null;
    final available = decoded['available'];
    final installed = decoded['installed'];
    final enabled = decoded['enabled'];
    if (installed is! bool) return null;

    final rawBackend = decoded['backend'];
    final backend = rawBackend is String && rawBackend.trim().isNotEmpty
        ? rawBackend.trim()
        : null;

    return HermesServiceDescriptor(
      available: available is bool ? available : false,
      installed: installed,
      enabled: enabled is bool ? enabled : false,
      backend: backend,
    );
  } catch (_) {
    return null;
  }
}

/// Parses concise version tag from `hermes --version` without exposing paths.
String? parseHermesVersionLine(String output) {
  final firstLine = output
      .split('\n')
      .map((l) => l.trim())
      .firstWhere((l) => l.isNotEmpty, orElse: () => '');
  if (firstLine.isEmpty) return null;

  final match = RegExp(r'v\d+\.\d+\.\d+').firstMatch(firstLine);
  if (match != null) return match.group(0);
  // Return safe bounded prefix without paths
  if (firstLine.contains('/') || firstLine.length > 32) return null;
  return firstLine;
}

/// Classifies runtime gateway state from `hermes gateway status` text output
/// combined with the optional [descriptor] from `service-status`.
///
/// Never assumes an installed executable means the gateway is running.
ServiceState classifyHermesGatewayStatus({
  required String statusStdout,
  required String statusStderr,
  required int exitCode,
  HermesServiceDescriptor? descriptor,
}) {
  final combined = '$statusStdout\n$statusStderr'.toLowerCase();

  if (combined.contains('permission denied') ||
      combined.contains('access denied') ||
      combined.contains('operation not permitted')) {
    return ServiceState.unavailable;
  }

  // Confirmed active / running signals
  if (combined.contains('active: active (running)') ||
      combined.contains('gateway service is running') ||
      combined.contains('status: running')) {
    return ServiceState.running;
  }

  // Confirmed stopped / inactive / failed signals
  final clearlyStopped =
      combined.contains('active: inactive') ||
      combined.contains('active: failed') ||
      combined.contains('active: deactivating') ||
      combined.contains('gateway service is stopped') ||
      combined.contains('is not running');

  final notInstalledService =
      combined.contains('not installed') ||
      combined.contains('could not be found') ||
      combined.contains('no gateway service') ||
      (descriptor != null && !descriptor.installed);

  if (notInstalledService) {
    return ServiceState.installedInactive;
  }

  if (clearlyStopped) {
    if (descriptor != null && !descriptor.installed) {
      return ServiceState.installedInactive;
    }
    return ServiceState.stopped;
  }

  if (exitCode != 0 && descriptor != null && descriptor.installed) {
    return ServiceState.stopped;
  }

  return ServiceState.unknown;
}

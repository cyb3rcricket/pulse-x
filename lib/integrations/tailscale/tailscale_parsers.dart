import 'dart:convert';

import '../../core/models/service_models.dart';

/// Privacy-safe parser for `tailscale status --json`.
///
/// Strictly allowlists non-sensitive fields (`BackendState`, `Version`,
/// `Self.Online`, `Self.OS`, `Health.length`). Intentionally ignores all IP
/// addresses, account IDs, tailnet/DNS names, keys, and peer details.
TailscaleStatusSample? parseTailscaleStatusJson(
  String rawJson, {
  required DateTime observedAt,
  String source = 'tailscale status --json',
}) {
  try {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) return null;

    final rawBackend = decoded['BackendState'];
    if (rawBackend is! String || rawBackend.trim().isEmpty) return null;
    final backendState = rawBackend.trim();

    String? version;
    final rawVersion = decoded['Version'];
    if (rawVersion is String && rawVersion.trim().isNotEmpty) {
      // Keep clean semver prefix without commit hashes if present.
      version = rawVersion.trim().split('-').first;
    }

    bool? selfOnline;
    String? localOs;
    final rawSelf = decoded['Self'];
    if (rawSelf is Map<String, dynamic>) {
      if (rawSelf['Online'] is bool) {
        selfOnline = rawSelf['Online'] as bool;
      }
      if (rawSelf['OS'] is String &&
          (rawSelf['OS'] as String).trim().isNotEmpty) {
        localOs = (rawSelf['OS'] as String).trim();
      }
    }

    var healthCount = 0;
    final rawHealth = decoded['Health'];
    if (rawHealth is List<dynamic>) {
      healthCount = rawHealth.length;
    }

    final lower = backendState.toLowerCase();
    final ServiceState state;
    final String? diagnostic;

    if (lower == 'running') {
      if (selfOnline == false) {
        state = ServiceState.disconnected;
        diagnostic = 'Daemon running; node offline';
      } else {
        state = ServiceState.connected;
        diagnostic = null;
      }
    } else if (lower == 'stopped' ||
        lower == 'needslogin' ||
        lower == 'needsmachineauth' ||
        lower == 'starting' ||
        lower == 'nostate') {
      state = ServiceState.disconnected;
      diagnostic = 'Daemon ready ($backendState)';
    } else {
      state = ServiceState.unknown;
      diagnostic = 'Unrecognized Tailscale backend state';
    }

    return TailscaleStatusSample(
      state: state,
      daemonAvailable: true,
      backendState: backendState,
      version: version,
      localDeviceOs: localOs,
      healthWarningCount: healthCount,
      source: source,
      observedAt: observedAt,
      diagnostic: diagnostic,
    );
  } catch (_) {
    return null;
  }
}

/// Classifies non-zero / non-JSON `tailscale status --json` error output
/// without logging sensitive raw details.
TailscaleStatusSample classifyTailscaleCommandFailure({
  required String stderr,
  required String stdout,
  required DateTime observedAt,
  String source = 'tailscale status --json',
}) {
  final combined = '$stdout\n$stderr'.toLowerCase();

  if (combined.contains('permission denied') ||
      combined.contains('access denied') ||
      combined.contains('operation not permitted')) {
    return TailscaleStatusSample(
      state: ServiceState.unavailable,
      daemonAvailable: false,
      source: source,
      observedAt: observedAt,
      diagnostic: 'Permission denied querying Tailscale daemon',
    );
  }

  if (combined.contains('failed to connect to local tailscaled') ||
      combined.contains('tailscaled') && combined.contains('not running') ||
      combined.contains('connect: no such file or directory') ||
      combined.contains('connect: connection refused')) {
    return TailscaleStatusSample(
      state: ServiceState.stopped,
      daemonAvailable: false,
      source: source,
      observedAt: observedAt,
      diagnostic: 'Tailscale CLI installed; local daemon stopped',
    );
  }

  if (combined.contains('logged out') ||
      combined.contains('tailscale is stopped')) {
    return TailscaleStatusSample(
      state: ServiceState.disconnected,
      daemonAvailable: true,
      source: source,
      observedAt: observedAt,
      diagnostic: 'Tailscale disconnected',
    );
  }

  return TailscaleStatusSample(
    state: ServiceState.unavailable,
    daemonAvailable: false,
    source: source,
    observedAt: observedAt,
    diagnostic: 'Tailscale status query failed',
  );
}

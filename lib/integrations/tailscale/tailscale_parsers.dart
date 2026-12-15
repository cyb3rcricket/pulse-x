import 'dart:convert';

import '../../core/models/service_models.dart';

/// Privacy-safe parser for `tailscale status --json --peers=false`.
///
/// Strictly allowlists non-sensitive fields (`BackendState`, `Version`,
/// `Self.Online`, `Self.OS`, `Health.length`) and bounds retained string
/// lengths. Discards any IP addresses, account IDs, tailnet/DNS names, keys,
/// and peer details present in the transient JSON payload.
TailscaleStatusSample? parseTailscaleStatusJson(
  String rawJson, {
  required DateTime observedAt,
  String source = 'tailscale status --json --peers=false',
}) {
  try {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) return null;

    final rawBackend = decoded['BackendState'];
    if (rawBackend is! String || rawBackend.trim().isEmpty) return null;
    final backendState = _sanitizeBounded(rawBackend, maxLength: 40);
    if (backendState == null) return null;

    String? version;
    final rawVersion = decoded['Version'];
    if (rawVersion is String && rawVersion.trim().isNotEmpty) {
      // Keep clean semver prefix without commit hashes if present.
      version = _sanitizeBounded(
        rawVersion.trim().split('-').first,
        maxLength: 32,
      );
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
        localOs = _sanitizeBounded(rawSelf['OS'] as String, maxLength: 32);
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
      if (selfOnline == true) {
        state = ServiceState.connected;
        diagnostic = null;
      } else if (selfOnline == false) {
        state = ServiceState.disconnected;
        diagnostic = 'Daemon running; node offline';
      } else {
        state = ServiceState.unknown;
        diagnostic = 'Daemon running; online status unavailable';
      }
    } else if (lower == 'needslogin') {
      state = ServiceState.disconnected;
      diagnostic = 'Authentication required (NeedsLogin)';
    } else if (lower == 'needsmachineauth') {
      state = ServiceState.disconnected;
      diagnostic = 'Machine approval required (NeedsMachineAuth)';
    } else if (lower == 'stopped' ||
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

String? _sanitizeBounded(String raw, {required int maxLength}) {
  final cleaned = raw.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
  if (cleaned.isEmpty) return null;
  if (cleaned.length <= maxLength) return cleaned;
  return cleaned.substring(0, maxLength);
}

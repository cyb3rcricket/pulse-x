import '../../core/models/service_models.dart';
import '../../core/providers/io_abstractions.dart';
import '../../core/providers/service_providers.dart';
import 'tailscale_parsers.dart';

/// Read-only local Tailscale status provider using
/// `tailscale status --json --peers=false`.
///
/// Never changes VPN configuration, suppresses peer inventory collection at
/// the CLI boundary, never initiates external connectivity checks, and
/// discards IP addresses, account identifiers, and hostnames.
class LocalTailscaleProvider implements TailscaleServiceProvider {
  LocalTailscaleProvider({
    required this._commandRunner,
    required this._clock,
    this.commandTimeout = const Duration(seconds: 3),
  });

  static const String _source = 'tailscale status --json --peers=false';

  final CommandRunner _commandRunner;
  final Clock _clock;
  final Duration commandTimeout;

  @override
  Future<TailscaleStatusSample> sample({bool Function()? isCancelled}) async {
    final now = _clock.now();

    if (isCancelled?.call() == true) {
      return TailscaleStatusSample(
        state: ServiceState.installedInactive,
        daemonAvailable: false,
        source: 'preferences',
        observedAt: now,
        diagnostic: 'Disabled in preferences',
      );
    }

    final result = await _commandRunner.run('tailscale', const <String>[
      'status',
      '--json',
      '--peers=false',
    ], timeout: commandTimeout);

    if (isCancelled?.call() == true) {
      return TailscaleStatusSample(
        state: ServiceState.installedInactive,
        daemonAvailable: false,
        source: 'preferences',
        observedAt: _clock.now(),
        diagnostic: 'Disabled in preferences',
      );
    }

    if (result.executableNotFound) {
      return TailscaleStatusSample(
        state: ServiceState.notInstalled,
        daemonAvailable: false,
        source: _source,
        observedAt: now,
        diagnostic: 'Tailscale executable not found',
      );
    }

    if (result.permissionDenied) {
      return TailscaleStatusSample(
        state: ServiceState.unavailable,
        daemonAvailable: false,
        source: _source,
        observedAt: now,
        diagnostic: 'Permission denied executing Tailscale status',
      );
    }

    if (result.timedOut) {
      return TailscaleStatusSample(
        state: ServiceState.unavailable,
        daemonAvailable: false,
        source: _source,
        observedAt: now,
        diagnostic: 'Tailscale status timed out',
      );
    }

    // Even when `tailscale status --json` exits non-zero (e.g. Stopped / NeedsLogin),
    // newer Tailscale versions still emit valid JSON with BackendState.
    if (result.stdout.trim().startsWith('{')) {
      final parsed = parseTailscaleStatusJson(
        result.stdout,
        observedAt: now,
        source: _source,
      );
      if (parsed != null) {
        return parsed;
      }
      return TailscaleStatusSample(
        state: ServiceState.unavailable,
        daemonAvailable: false,
        source: _source,
        observedAt: now,
        diagnostic: 'Malformed JSON from tailscale status --json',
      );
    }

    if (!result.isSuccess) {
      return classifyTailscaleCommandFailure(
        stderr: result.stderr,
        stdout: result.stdout,
        observedAt: now,
        source: _source,
      );
    }

    return TailscaleStatusSample(
      state: ServiceState.unavailable,
      daemonAvailable: false,
      source: _source,
      observedAt: now,
      diagnostic: 'Empty response from tailscale status --json',
    );
  }

  @override
  void dispose() {}
}

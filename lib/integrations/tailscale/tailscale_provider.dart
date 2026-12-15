import '../../core/models/service_models.dart';
import '../../core/providers/io_abstractions.dart';
import '../../core/providers/service_providers.dart';
import 'tailscale_parsers.dart';

/// Read-only local Tailscale status provider using `tailscale status --json`.
///
/// Never changes VPN configuration, never initiates external connectivity
/// checks, and redacts IPs, account identifiers, and peer details by default.
class LocalTailscaleProvider implements TailscaleServiceProvider {
  LocalTailscaleProvider({
    required this._commandRunner,
    required this._clock,
    this.commandTimeout = const Duration(seconds: 3),
  });

  static const String _source = 'tailscale status --json';

  final CommandRunner _commandRunner;
  final Clock _clock;
  final Duration commandTimeout;

  @override
  Future<TailscaleStatusSample> sample() async {
    final now = _clock.now();

    final result = await _commandRunner.run('tailscale', const <String>[
      'status',
      '--json',
    ], timeout: commandTimeout);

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

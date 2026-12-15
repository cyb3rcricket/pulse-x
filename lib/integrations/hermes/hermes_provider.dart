import '../../core/models/service_models.dart';
import '../../core/providers/io_abstractions.dart';
import '../../core/providers/service_providers.dart';
import 'hermes_parsers.dart';

/// Read-only Hermes Agent / gateway status provider.
///
/// Uses documented read-only CLI commands (`hermes gateway service-status --json`
/// and `hermes gateway status`), caching static service metadata and using the
/// lightweight native `systemctl --user is-active hermes-gateway.service` probe
/// when systemd backend is confirmed to avoid spawning Python every poll.
/// Never starts/stops services and never reads private config, credentials, or
/// conversation logs.
class LocalHermesProvider implements HermesServiceProvider {
  LocalHermesProvider({
    required this._commandRunner,
    required this._clock,
    this.commandTimeout = const Duration(seconds: 3),
    this.descriptorCacheTtl = const Duration(seconds: 60),
  });

  static const String _source = 'hermes gateway status';

  final CommandRunner _commandRunner;
  final Clock _clock;
  final Duration commandTimeout;
  final Duration descriptorCacheTtl;

  String? _cachedVersion;
  bool _versionChecked = false;
  HermesServiceDescriptor? _cachedDescriptor;
  Duration? _lastDescriptorMono;

  @override
  Future<HermesStatusSample> sample({bool Function()? isCancelled}) async {
    final now = _clock.now();
    final monoNow = _clock.monotonicElapsed();

    HermesStatusSample cancelledSample() => HermesStatusSample(
      state: ServiceState.installedInactive,
      source: 'preferences',
      observedAt: _clock.now(),
      diagnostic: 'Disabled in preferences',
    );

    if (isCancelled?.call() == true) return cancelledSample();

    final descriptorDue =
        _lastDescriptorMono == null ||
        (monoNow - _lastDescriptorMono!) >= descriptorCacheTtl;

    if (descriptorDue) {
      final serviceRes = await _commandRunner.run('hermes', const <String>[
        'gateway',
        'service-status',
        '--json',
      ], timeout: commandTimeout);

      if (isCancelled?.call() == true) return cancelledSample();

      if (serviceRes.executableNotFound) {
        _cachedDescriptor = null;
        _lastDescriptorMono = null;
        _cachedVersion = null;
        _versionChecked = false;
        return HermesStatusSample(
          state: ServiceState.notInstalled,
          source: _source,
          observedAt: now,
          diagnostic: 'Hermes executable not found',
        );
      }

      if (serviceRes.permissionDenied) {
        return HermesStatusSample(
          state: ServiceState.unavailable,
          source: _source,
          observedAt: now,
          diagnostic: 'Permission denied executing Hermes status command',
        );
      }

      if (serviceRes.timedOut) {
        return HermesStatusSample(
          state: ServiceState.unavailable,
          source: _source,
          observedAt: now,
          diagnostic: 'Hermes service-status timed out',
        );
      }

      // Refresh version alongside descriptor TTL so upgrades/reinstalls are reflected.
      _versionChecked = false;
      await _ensureVersionLoaded();
      if (isCancelled?.call() == true) return cancelledSample();
      _cachedDescriptor = serviceRes.isSuccess
          ? parseHermesServiceStatusJson(serviceRes.stdout)
          : null;
      _lastDescriptorMono = monoNow;
    }

    if (isCancelled?.call() == true) return cancelledSample();

    final descriptor = _cachedDescriptor;

    // Fast path: when Hermes confirmed user-scope systemd installation with a
    // verified unit name, query `systemctl --user is-active <unit>` (~2ms C
    // binary) instead of spawning the Python CLI every 10 seconds.
    final safeUnitPattern = RegExp(r'^[A-Za-z0-9_.@-]+\.service$');
    final candidateUnit = descriptor?.unitName ?? 'hermes-gateway.service';
    final isUserScope =
        descriptor?.scope == null || descriptor!.scope == 'user';
    if (descriptor != null &&
        descriptor.installed &&
        descriptor.backend?.toLowerCase() == 'systemd' &&
        isUserScope &&
        safeUnitPattern.hasMatch(candidateUnit)) {
      final sysRes = await _commandRunner.run('systemctl', <String>[
        '--user',
        'is-active',
        candidateUnit,
      ], timeout: const Duration(seconds: 2));
      if (isCancelled?.call() == true) return cancelledSample();
      if (!sysRes.executableNotFound &&
          !sysRes.timedOut &&
          !sysRes.permissionDenied) {
        final stateWord = sysRes.stdout.trim().toLowerCase();
        final errLower = sysRes.stderr.toLowerCase();
        final unitMissing =
            errLower.contains('could not be found') ||
            errLower.contains('not-found');
        if (!unitMissing) {
          if (stateWord == 'active') {
            return HermesStatusSample(
              state: ServiceState.running,
              version: _cachedVersion,
              backend: descriptor.backend,
              serviceInstalled: descriptor.installed,
              serviceEnabled: descriptor.enabled,
              source: 'systemctl --user is-active $candidateUnit',
              observedAt: now,
              diagnostic: 'Gateway active',
            );
          }
          if (stateWord == 'activating') {
            return HermesStatusSample(
              state: ServiceState.unknown,
              version: _cachedVersion,
              backend: descriptor.backend,
              serviceInstalled: descriptor.installed,
              serviceEnabled: descriptor.enabled,
              source: 'systemctl --user is-active $candidateUnit',
              observedAt: now,
              diagnostic: 'Gateway starting (activating)',
            );
          }
          if (stateWord == 'inactive' ||
              stateWord == 'deactivating' ||
              stateWord == 'failed') {
            return HermesStatusSample(
              state: ServiceState.stopped,
              version: _cachedVersion,
              backend: descriptor.backend,
              serviceInstalled: descriptor.installed,
              serviceEnabled: descriptor.enabled,
              source: 'systemctl --user is-active $candidateUnit',
              observedAt: now,
              diagnostic: 'Gateway service stopped',
            );
          }
        }
      }
    }

    if (isCancelled?.call() == true) return cancelledSample();

    // Fallback: query live runtime state via `hermes gateway status` (no --deep/--full).
    final statusRes = await _commandRunner.run('hermes', const <String>[
      'gateway',
      'status',
    ], timeout: commandTimeout);

    if (isCancelled?.call() == true) return cancelledSample();

    if (statusRes.executableNotFound) {
      _cachedDescriptor = null;
      _lastDescriptorMono = null;
      _cachedVersion = null;
      _versionChecked = false;
      return HermesStatusSample(
        state: ServiceState.notInstalled,
        source: _source,
        observedAt: now,
        diagnostic: 'Hermes executable not found',
      );
    }

    if (statusRes.permissionDenied) {
      return HermesStatusSample(
        state: ServiceState.unavailable,
        version: _cachedVersion,
        backend: descriptor?.backend,
        serviceInstalled: descriptor?.installed,
        serviceEnabled: descriptor?.enabled,
        source: _source,
        observedAt: now,
        diagnostic: 'Permission denied reading Hermes gateway status',
      );
    }

    if (statusRes.timedOut) {
      return HermesStatusSample(
        state: ServiceState.unavailable,
        version: _cachedVersion,
        backend: descriptor?.backend,
        serviceInstalled: descriptor?.installed,
        serviceEnabled: descriptor?.enabled,
        source: _source,
        observedAt: now,
        diagnostic: 'Hermes gateway status timed out',
      );
    }

    final classified = classifyHermesGatewayStatus(
      statusStdout: statusRes.stdout,
      statusStderr: statusRes.stderr,
      exitCode: statusRes.exitCode,
      descriptor: descriptor,
    );

    final diagnostic = switch (classified) {
      ServiceState.running => 'Gateway active',
      ServiceState.stopped => 'Gateway service stopped',
      ServiceState.installedInactive => 'CLI installed; gateway not active',
      ServiceState.unavailable => 'Permission denied or status unavailable',
      ServiceState.unknown => 'Installed; gateway state unrecognized',
      _ => null,
    };

    return HermesStatusSample(
      state: classified,
      version: _cachedVersion,
      backend: descriptor?.backend,
      serviceInstalled: descriptor?.installed,
      serviceEnabled: descriptor?.enabled,
      source: _source,
      observedAt: now,
      diagnostic: diagnostic,
    );
  }

  Future<void> _ensureVersionLoaded() async {
    if (_versionChecked) return;
    _versionChecked = true;
    final res = await _commandRunner.run('hermes', const <String>[
      '--version',
    ], timeout: const Duration(seconds: 2));
    if (res.isSuccess) {
      _cachedVersion = parseHermesVersionLine(res.stdout);
    }
  }

  @override
  void dispose() {
    _cachedDescriptor = null;
    _lastDescriptorMono = null;
  }
}

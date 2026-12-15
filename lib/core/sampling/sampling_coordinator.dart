import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/metric_status.dart';
import '../models/service_models.dart';
import '../models/telemetry_models.dart';
import '../providers/io_abstractions.dart';
import '../providers/service_providers.dart';
import '../providers/telemetry_providers.dart';
import '../settings/app_settings.dart';
import 'bounded_history.dart';

/// Single coordinated sampling scheduler shared across views.
///
/// Enforces per-family and per-service in-flight guards so slow collectors
/// never overlap, batches each tick into a single [ValueNotifier] publication
/// to avoid redundant UI rebuilds, isolates collector errors, applies bounded
/// backoff to unavailable optional services, pauses polling cleanly when
/// minimized, resets delta baselines after suspend/resume gaps, and disposes
/// all timers and clients cleanly on shutdown.
class SamplingCoordinator {
  SamplingCoordinator({
    required this._providers,
    this._services,
    Clock? clock,
    this.coreInterval = const Duration(seconds: 1),
    this.hardwareInterval = const Duration(seconds: 2),
    this.storageInterval = const Duration(seconds: 10),
    this.serviceInterval = const Duration(seconds: 10),
    int historyLength = 60,
  }) : _clock = clock ?? SystemClock(),
       _cpuHistory = BoundedHistory<Measurement<double>>(
         maxSamples: historyLength,
       ),
       _memoryHistory = BoundedHistory<Measurement<double>>(
         maxSamples: historyLength,
       ),
       _gpuHistory = BoundedHistory<Measurement<double>>(
         maxSamples: historyLength,
       ),
       _networkRxHistory = BoundedHistory<Measurement<double>>(
         maxSamples: historyLength,
       ),
       _networkTxHistory = BoundedHistory<Measurement<double>>(
         maxSamples: historyLength,
       ) {
    final now = _clock.now();
    _lastWallTime = now;
    _lastMonotonicTime = _clock.monotonicElapsed();
    snapshot = ValueNotifier<TelemetrySnapshot>(
      TelemetrySnapshot.initial(
        now: now,
        platformName: _providers.platformName,
        platformSupported: _providers.isSupported,
      ),
    );
  }

  static const Duration _suspendDriftThreshold = Duration(seconds: 15);

  final TelemetryProviderSet _providers;
  final ServiceProviderSet? _services;
  final Clock _clock;
  Duration coreInterval;
  Duration hardwareInterval;
  Duration storageInterval;
  Duration serviceInterval;
  Duration _historyWindow = const Duration(seconds: 60);
  static const int _maxHistoryMemoryCap = 300;
  final BoundedHistory<Measurement<double>> _cpuHistory;
  final BoundedHistory<Measurement<double>> _memoryHistory;
  final BoundedHistory<Measurement<double>> _gpuHistory;
  final BoundedHistory<Measurement<double>> _networkRxHistory;
  final BoundedHistory<Measurement<double>> _networkTxHistory;

  late final ValueNotifier<TelemetrySnapshot> snapshot;

  Timer? _coreTimer;
  Timer? _hardwareTimer;
  Timer? _storageTimer;
  Timer? _serviceTimer;
  bool _running = false;
  bool _pausedForMinimized = false;
  bool _disposed = false;

  bool _enableOllama = true;
  bool _enableHermes = true;
  bool _enableTailscale = true;
  String? _appliedGpuId;
  String? _appliedNetworkInterface;

  DateTime? _lastWallTime;
  Duration? _lastMonotonicTime;

  bool _cpuInFlight = false;
  bool _memoryInFlight = false;
  bool _gpuInFlight = false;
  bool _networkInFlight = false;
  bool _diskIoInFlight = false;
  bool _systemInfoInFlight = false;
  bool _storageInFlight = false;

  bool _ollamaInFlight = false;
  bool _hermesInFlight = false;
  bool _tailscaleInFlight = false;

  Duration? _cpuInFlightSince;
  Duration? _memoryInFlightSince;
  Duration? _gpuInFlightSince;
  Duration? _networkInFlightSince;
  Duration? _diskIoInFlightSince;
  Duration? _systemInfoInFlightSince;
  Duration? _storageInFlightSince;
  Duration? _ollamaInFlightSince;
  Duration? _hermesInFlightSince;
  Duration? _tailscaleInFlightSince;

  int _ollamaGeneration = 0;
  int _hermesGeneration = 0;
  int _tailscaleGeneration = 0;
  int _gpuGeneration = 0;
  int _networkGeneration = 0;

  // Pending staged updates coalesced into a single ValueNotifier publication
  // per microtask turn so fast collectors are never blocked by slow siblings
  // while avoiding redundant back-to-back UI rebuilds.
  bool _flushScheduled = false;
  CpuSample? _pendingCpu;
  MemorySample? _pendingMemory;
  GpuSample? _pendingGpu;
  StorageSample? _pendingStorage;
  DiskIoSample? _pendingDiskIo;
  NetworkSample? _pendingNetwork;
  SystemInfoSample? _pendingSystemInfo;
  OllamaStatusSample? _pendingOllama;
  HermesStatusSample? _pendingHermes;
  TailscaleStatusSample? _pendingTailscale;
  bool _pendingCpuHistory = false;
  bool _pendingMemoryHistory = false;
  bool _pendingGpuHistory = false;
  bool _pendingNetworkHistory = false;

  final _ServiceBackoff _ollamaBackoff = _ServiceBackoff();
  final _ServiceBackoff _hermesBackoff = _ServiceBackoff();
  final _ServiceBackoff _tailscaleBackoff = _ServiceBackoff();

  bool get isRunning => _running;
  bool get isPausedForMinimized => _pausedForMinimized;
  bool get isDisposed => _disposed;

  /// Starts periodic sampling if not already running. Safe to call repeatedly
  /// without creating duplicate timers.
  void start() {
    if (_disposed || _running) return;
    _running = true;
    _pausedForMinimized = false;

    unawaited(sampleCoreNow());
    unawaited(sampleHardwareNow());
    unawaited(sampleStorageNow());
    if (_services != null) {
      unawaited(sampleServicesNow(force: true));
    }

    _scheduleTimers();
  }

  void _scheduleTimers() {
    _cancelTimers();
    if (_disposed || !_running || _pausedForMinimized) return;

    if (_providers.isSupported) {
      _coreTimer = Timer.periodic(coreInterval, (_) {
        unawaited(sampleCoreNow());
      });
      _hardwareTimer = Timer.periodic(hardwareInterval, (_) {
        unawaited(sampleHardwareNow());
      });
      _storageTimer = Timer.periodic(storageInterval, (_) {
        unawaited(sampleStorageNow());
      });
    }

    if (_services != null &&
        (_enableOllama || _enableHermes || _enableTailscale)) {
      _serviceTimer = Timer.periodic(serviceInterval, (_) {
        unawaited(sampleServicesNow());
      });
    }
  }

  void _cancelTimers() {
    _coreTimer?.cancel();
    _coreTimer = null;
    _hardwareTimer?.cancel();
    _hardwareTimer = null;
    _storageTimer?.cancel();
    _storageTimer = null;
    _serviceTimer?.cancel();
    _serviceTimer = null;
  }

  /// Pauses periodic timers while minimized to keep minimized CPU usage near
  /// zero; on resume, resets delta baselines so no artificial rate spikes occur.
  void setPausedForMinimized(bool minimized) {
    if (_disposed || _pausedForMinimized == minimized) return;
    _pausedForMinimized = minimized;
    if (minimized) {
      _cancelTimers();
    } else if (_running) {
      _resetDeltaBaselines();
      _scheduleTimers();
      unawaited(sampleCoreNow());
      unawaited(sampleHardwareNow());
    }
  }

  void _resetDeltaBaselines() {
    _providers.cpu.resetBaseline();
    _providers.memory.resetBaseline();
    _providers.network.resetBaseline();
    _providers.diskIo.resetBaseline();
    _lastWallTime = _clock.now();
    _lastMonotonicTime = _clock.monotonicElapsed();
  }

  /// Detects wall-clock vs monotonic-clock jump typical of Linux suspend/resume
  /// and resets delta baselines so rate collectors never emit artificial spikes.
  void _checkSuspendResume() {
    final now = _clock.now();
    final monoNow = _clock.monotonicElapsed();
    final prevWall = _lastWallTime;
    final prevMono = _lastMonotonicTime;
    _lastWallTime = now;
    _lastMonotonicTime = monoNow;

    if (prevWall == null || prevMono == null) return;
    final wallDelta = now.difference(prevWall);
    final monoDelta = monoNow - prevMono;
    final drift = (wallDelta - monoDelta).abs();

    if (wallDelta.isNegative || drift >= _suspendDriftThreshold) {
      _providers.cpu.resetBaseline();
      _providers.memory.resetBaseline();
      _providers.network.resetBaseline();
      _providers.diskIo.resetBaseline();
    }
  }

  Duration _staleThresholdFor(Duration interval) {
    final scaled = interval * 3;
    return scaled < const Duration(seconds: 3)
        ? const Duration(seconds: 3)
        : scaled;
  }

  bool _isInFlightPastThreshold(Duration? startedMono, Duration interval) {
    if (startedMono == null) return false;
    return (_clock.monotonicElapsed() - startedMono) >=
        _staleThresholdFor(interval);
  }

  /// Stops timers without disposing the coordinator.
  void stop() {
    _running = false;
    _pausedForMinimized = false;
    _cancelTimers();
  }

  void _addHistorySample(
    BoundedHistory<Measurement<double>> history,
    Measurement<double> sample,
  ) {
    history.add(sample);
    final cutoff = sample.observedAt.subtract(_historyWindow);
    history.trimLeadingWhile((m) => m.observedAt.isBefore(cutoff));
  }

  void _trimAllHistories(DateTime now) {
    final cutoff = now.subtract(_historyWindow);
    bool expired(Measurement<double> m) => m.observedAt.isBefore(cutoff);
    _cpuHistory.trimLeadingWhile(expired);
    _memoryHistory.trimLeadingWhile(expired);
    _gpuHistory.trimLeadingWhile(expired);
    _networkRxHistory.trimLeadingWhile(expired);
    _networkTxHistory.trimLeadingWhile(expired);
  }

  /// Applies live [AppSettings] without discarding retained history or
  /// duplicating timers. Disabled services immediately stop polling.
  void applySettings(AppSettings settings) {
    if (_disposed) return;

    final nextCore = Duration(seconds: settings.coreIntervalSec);
    final nextHardware = Duration(seconds: settings.gpuIntervalSec);
    final nextStorage = Duration(seconds: settings.storageIntervalSec);
    final nextService = Duration(seconds: settings.serviceIntervalSec);

    final timersNeedReschedule =
        nextCore != coreInterval ||
        nextHardware != hardwareInterval ||
        nextStorage != storageInterval ||
        nextService != serviceInterval;

    coreInterval = nextCore;
    hardwareInterval = nextHardware;
    storageInterval = nextStorage;
    serviceInterval = nextService;

    _historyWindow = Duration(seconds: settings.historyDurationSec);
    _cpuHistory.setMaxSamples(_maxHistoryMemoryCap);
    _memoryHistory.setMaxSamples(_maxHistoryMemoryCap);
    _gpuHistory.setMaxSamples(_maxHistoryMemoryCap);
    _networkRxHistory.setMaxSamples(_maxHistoryMemoryCap);
    _networkTxHistory.setMaxSamples(_maxHistoryMemoryCap);
    _trimAllHistories(_clock.now());

    _providers.cpu.setSensorRefreshInterval(
      Duration(seconds: settings.tempIntervalSec),
    );

    if (settings.includeEfiPartitions !=
        _providers.storage.includeEfiPartitions) {
      _providers.storage.setIncludeEfiPartitions(settings.includeEfiPartitions);
      if (_running && !_pausedForMinimized) unawaited(sampleStorageNow());
    }

    if (settings.preferredGpuId != _appliedGpuId) {
      _appliedGpuId = settings.preferredGpuId;
      _gpuGeneration++;
      _pendingGpu = null;
      _pendingGpuHistory = false;
      _providers.gpu.selectDevice(_appliedGpuId);
      _gpuHistory.clear();
      if (_running && !_pausedForMinimized) unawaited(sampleHardwareNow());
    }

    if (settings.preferredNetworkInterface != _appliedNetworkInterface) {
      _appliedNetworkInterface = settings.preferredNetworkInterface;
      _networkGeneration++;
      _pendingNetwork = null;
      _pendingNetworkHistory = false;
      _providers.network.selectInterface(_appliedNetworkInterface);
      _networkRxHistory.clear();
      _networkTxHistory.clear();
      if (_running && !_pausedForMinimized) unawaited(sampleCoreNow());
    }

    final ollamaChanged = _enableOllama != settings.enableOllama;
    final hermesChanged = _enableHermes != settings.enableHermes;
    final tailscaleChanged = _enableTailscale != settings.enableTailscale;
    final ollamaReEnabled = !_enableOllama && settings.enableOllama;
    final hermesReEnabled = !_enableHermes && settings.enableHermes;
    final tailscaleReEnabled = !_enableTailscale && settings.enableTailscale;
    final anyServiceEnabledBefore =
        _enableOllama || _enableHermes || _enableTailscale;

    _enableOllama = settings.enableOllama;
    _enableHermes = settings.enableHermes;
    _enableTailscale = settings.enableTailscale;
    if (ollamaChanged) {
      _ollamaGeneration++;
      _pendingOllama = null;
    }
    if (hermesChanged) {
      _hermesGeneration++;
      _pendingHermes = null;
    }
    if (tailscaleChanged) {
      _tailscaleGeneration++;
      _pendingTailscale = null;
    }
    final anyServiceEnabledNow =
        _enableOllama || _enableHermes || _enableTailscale;

    final now = _clock.now();
    var neural = snapshot.value.neural;
    var neuralUpdated = false;

    if (!_enableOllama &&
        neural.ollama.diagnostic != 'Disabled in preferences') {
      neural = neural.copyWith(
        ollama: OllamaStatusSample(
          state: ServiceState.installedInactive,
          installedModels: const <OllamaInstalledModel>[],
          loadedModels: const <OllamaLoadedModel>[],
          source: 'preferences',
          observedAt: now,
          diagnostic: 'Disabled in preferences',
        ),
      );
      neuralUpdated = true;
    }
    if (!_enableHermes &&
        neural.hermes.diagnostic != 'Disabled in preferences') {
      neural = neural.copyWith(
        hermes: HermesStatusSample(
          state: ServiceState.installedInactive,
          source: 'preferences',
          observedAt: now,
          diagnostic: 'Disabled in preferences',
        ),
      );
      neuralUpdated = true;
    }
    if (!_enableTailscale &&
        neural.tailscale.diagnostic != 'Disabled in preferences') {
      neural = neural.copyWith(
        tailscale: TailscaleStatusSample(
          state: ServiceState.installedInactive,
          daemonAvailable: false,
          source: 'preferences',
          observedAt: now,
          diagnostic: 'Disabled in preferences',
        ),
      );
      neuralUpdated = true;
    }
    if (neuralUpdated) {
      _publish(neural: neural);
    }

    if (_running && !_pausedForMinimized) {
      if (timersNeedReschedule ||
          anyServiceEnabledBefore != anyServiceEnabledNow) {
        _scheduleTimers();
      }
      if (ollamaReEnabled || hermesReEnabled || tailscaleReEnabled) {
        if (ollamaReEnabled) _ollamaBackoff.reset();
        if (hermesReEnabled) _hermesBackoff.reset();
        if (tailscaleReEnabled) _tailscaleBackoff.reset();
        unawaited(sampleServicesNow(force: true));
      }
    }
  }

  /// Selects a discovered GPU device and clears GPU history for clean plotting.
  void selectGpu(String? deviceId) {
    if (_disposed) return;
    _appliedGpuId = deviceId;
    _gpuGeneration++;
    _pendingGpu = null;
    _pendingGpuHistory = false;
    _providers.gpu.selectDevice(deviceId);
    _gpuHistory.clear();
    unawaited(sampleHardwareNow());
  }

  /// Selects a network interface and resets baseline/history.
  void selectNetworkInterface(String? interfaceName) {
    if (_disposed) return;
    _appliedNetworkInterface = interfaceName;
    _networkGeneration++;
    _pendingNetwork = null;
    _pendingNetworkHistory = false;
    _providers.network.selectInterface(interfaceName);
    _networkRxHistory.clear();
    _networkTxHistory.clear();
    unawaited(sampleCoreNow());
  }

  /// Toggles whether EFI boot partitions are included in monitored storage.
  void setIncludeEfiPartitions(bool include) {
    if (_disposed) return;
    _providers.storage.setIncludeEfiPartitions(include);
    unawaited(sampleStorageNow());
  }

  /// Triggers an immediate refresh of all metric families and resets service
  /// backoff so manual refresh always queries services promptly. Bounded so a
  /// single hung collector cannot wedge manual refresh indefinitely.
  Future<void> refreshAll({
    Duration maxWait = const Duration(seconds: 5),
  }) async {
    if (_disposed) return;
    _ollamaBackoff.reset();
    _hermesBackoff.reset();
    _tailscaleBackoff.reset();
    try {
      await Future.wait<void>(<Future<void>>[
        sampleCoreNow(),
        sampleHardwareNow(),
        sampleStorageNow(),
        if (_services != null) sampleServicesNow(force: true),
      ]).timeout(maxWait);
    } on TimeoutException {
      // One or more collectors remain in flight; staleness aging will surface
      // them without spawning overlapping polls.
    }
  }

  /// Samples 1s core metrics (CPU, memory/swap, network, system info)
  /// concurrently. Each collector runs independently (slow collectors never
  /// block siblings) and results completing together coalesce into one publish.
  Future<void> sampleCoreNow() async {
    if (_disposed) return;
    _checkSuspendResume();
    await Future.wait<void>(<Future<void>>[
      _pollCpu(),
      _pollMemory(),
      _pollNetwork(),
      _pollSystemInfo(),
    ]);
    _flushPending();
  }

  /// Samples 2s hardware metrics (GPU and disk I/O) concurrently with
  /// independent completion and coalesced publication.
  Future<void> sampleHardwareNow() async {
    if (_disposed) return;
    await Future.wait<void>(<Future<void>>[_pollGpu(), _pollDiskIo()]);
    _flushPending();
  }

  /// Samples optional local services (Ollama, Hermes, Tailscale) with
  /// independent in-flight guards, error isolation, backoff, and coalesced
  /// publication.
  Future<void> sampleServicesNow({bool force = false}) async {
    if (_disposed || _services == null) return;
    await Future.wait<void>(<Future<void>>[
      _pollOllama(force: force),
      _pollHermes(force: force),
      _pollTailscale(force: force),
    ]);
    _flushPending();
  }

  /// Samples 10s storage capacity mounts.
  Future<void> sampleStorageNow() async {
    if (_disposed) return;
    if (_storageInFlight) {
      if (_isInFlightPastThreshold(_storageInFlightSince, storageInterval) &&
          snapshot.value.storage.status == MetricStatus.valid) {
        _stage(
          storage: snapshot.value.storage.markStale(
            at: _clock.now(),
            diagnostic: 'Storage collector delayed; showing last known values',
          ),
        );
        _flushPending();
      }
      return;
    }
    _storageInFlight = true;
    _storageInFlightSince = _clock.monotonicElapsed();
    try {
      final sample = await _providers.storage.sample();
      if (_disposed) return;
      _stage(storage: sample);
      _flushPending();
    } catch (error) {
      if (_disposed) return;
      final now = _clock.now();
      _stage(
        storage: StorageSample(
          volumes: snapshot.value.storage.volumes,
          source: 'storage',
          observedAt: now,
          status: MetricStatus.error,
          includeEfiPartitions: _providers.storage.includeEfiPartitions,
          diagnostic: 'Storage collector failed',
        ),
      );
      _flushPending();
    } finally {
      _storageInFlight = false;
      _storageInFlightSince = null;
    }
  }

  Future<void> _pollOllama({required bool force}) async {
    final services = _services;
    if (_disposed || services == null || !_enableOllama) {
      return;
    }
    if (_ollamaInFlight) {
      if (_isInFlightPastThreshold(_ollamaInFlightSince, serviceInterval) &&
          !snapshot.value.neural.ollama.isStale) {
        _stage(
          ollama: snapshot.value.neural.ollama.markStale(
            at: _clock.now(),
            diagnostic: 'Ollama status poll delayed',
          ),
        );
      }
      return;
    }
    if (!force && !_ollamaBackoff.shouldRunTick()) return;

    final gen = _ollamaGeneration;
    _ollamaInFlight = true;
    _ollamaInFlightSince = _clock.monotonicElapsed();
    try {
      final sample = await services.ollama.sample(
        isCancelled: () =>
            _disposed || !_enableOllama || gen != _ollamaGeneration,
      );
      if (_disposed || !_enableOllama || gen != _ollamaGeneration) return;
      _ollamaBackoff.recordOutcome(
        isHealthy: sample.state == ServiceState.running,
      );
      _stage(ollama: sample);
    } catch (_) {
      if (_disposed || !_enableOllama || gen != _ollamaGeneration) return;
      _ollamaBackoff.recordOutcome(isHealthy: false);
      _stage(
        ollama: OllamaStatusSample(
          state: ServiceState.error,
          installedModels: const <OllamaInstalledModel>[],
          loadedModels: const <OllamaLoadedModel>[],
          source: 'http://127.0.0.1:11434',
          observedAt: _clock.now(),
          diagnostic: 'Ollama adapter error',
        ),
      );
    } finally {
      _ollamaInFlight = false;
      _ollamaInFlightSince = null;
    }
  }

  Future<void> _pollHermes({required bool force}) async {
    final services = _services;
    if (_disposed || services == null || !_enableHermes) {
      return;
    }
    if (_hermesInFlight) {
      if (_isInFlightPastThreshold(_hermesInFlightSince, serviceInterval) &&
          !snapshot.value.neural.hermes.isStale) {
        _stage(
          hermes: snapshot.value.neural.hermes.markStale(
            at: _clock.now(),
            diagnostic: 'Hermes status poll delayed',
          ),
        );
      }
      return;
    }
    if (!force && !_hermesBackoff.shouldRunTick()) return;

    final gen = _hermesGeneration;
    _hermesInFlight = true;
    _hermesInFlightSince = _clock.monotonicElapsed();
    try {
      final sample = await services.hermes.sample(
        isCancelled: () =>
            _disposed || !_enableHermes || gen != _hermesGeneration,
      );
      if (_disposed || !_enableHermes || gen != _hermesGeneration) return;
      _hermesBackoff.recordOutcome(
        isHealthy:
            sample.state == ServiceState.running ||
            sample.state == ServiceState.stopped,
      );
      _stage(hermes: sample);
    } catch (_) {
      if (_disposed || !_enableHermes || gen != _hermesGeneration) return;
      _hermesBackoff.recordOutcome(isHealthy: false);
      _stage(
        hermes: HermesStatusSample(
          state: ServiceState.error,
          source: 'hermes gateway status',
          observedAt: _clock.now(),
          diagnostic: 'Hermes adapter error',
        ),
      );
    } finally {
      _hermesInFlight = false;
      _hermesInFlightSince = null;
    }
  }

  Future<void> _pollTailscale({required bool force}) async {
    final services = _services;
    if (_disposed || services == null || !_enableTailscale) {
      return;
    }
    if (_tailscaleInFlight) {
      if (_isInFlightPastThreshold(_tailscaleInFlightSince, serviceInterval) &&
          !snapshot.value.neural.tailscale.isStale) {
        _stage(
          tailscale: snapshot.value.neural.tailscale.markStale(
            at: _clock.now(),
            diagnostic: 'Tailscale status poll delayed',
          ),
        );
      }
      return;
    }
    if (!force && !_tailscaleBackoff.shouldRunTick()) return;

    final gen = _tailscaleGeneration;
    _tailscaleInFlight = true;
    _tailscaleInFlightSince = _clock.monotonicElapsed();
    try {
      final sample = await services.tailscale.sample(
        isCancelled: () =>
            _disposed || !_enableTailscale || gen != _tailscaleGeneration,
      );
      if (_disposed || !_enableTailscale || gen != _tailscaleGeneration) return;
      _tailscaleBackoff.recordOutcome(
        isHealthy:
            sample.state == ServiceState.connected ||
            sample.state == ServiceState.disconnected,
      );
      _stage(tailscale: sample);
    } catch (_) {
      if (_disposed || !_enableTailscale || gen != _tailscaleGeneration) return;
      _tailscaleBackoff.recordOutcome(isHealthy: false);
      _stage(
        tailscale: TailscaleStatusSample(
          state: ServiceState.error,
          daemonAvailable: false,
          source: 'tailscale status --json --peers=false',
          observedAt: _clock.now(),
          diagnostic: 'Tailscale adapter error',
        ),
      );
    } finally {
      _tailscaleInFlight = false;
      _tailscaleInFlightSince = null;
    }
  }

  Future<void> _pollCpu() async {
    if (_disposed) return;
    if (_cpuInFlight) {
      if (_isInFlightPastThreshold(_cpuInFlightSince, coreInterval) &&
          snapshot.value.cpu.utilization.status == MetricStatus.valid) {
        _stage(
          cpu: snapshot.value.cpu.markStale(
            at: _clock.now(),
            diagnostic: 'CPU collector delayed; showing last known values',
          ),
        );
      }
      return;
    }
    _cpuInFlight = true;
    _cpuInFlightSince = _clock.monotonicElapsed();
    try {
      final sample = await _providers.cpu.sample();
      if (_disposed) return;
      _addHistorySample(_cpuHistory, sample.utilization);
      _stage(cpu: sample, cpuHistoryUpdated: true);
    } catch (error) {
      if (_disposed) return;
      final errMeasurement = Measurement<double>.error(
        unit: '%',
        source: 'cpu',
        observedAt: _clock.now(),
        diagnostic: 'CPU collector failed: $error',
      );
      _addHistorySample(_cpuHistory, errMeasurement);
      _stage(
        cpu: CpuSample(
          utilization: errMeasurement,
          logicalCores: snapshot.value.cpu.logicalCores,
          modelName: snapshot.value.cpu.modelName,
          idleConvention: snapshot.value.cpu.idleConvention,
        ),
        cpuHistoryUpdated: true,
      );
    } finally {
      _cpuInFlight = false;
      _cpuInFlightSince = null;
    }
  }

  Future<void> _pollMemory() async {
    if (_disposed) return;
    if (_memoryInFlight) {
      if (_isInFlightPastThreshold(_memoryInFlightSince, coreInterval) &&
          snapshot.value.memory.status == MetricStatus.valid) {
        _stage(
          memory: snapshot.value.memory.markStale(
            at: _clock.now(),
            diagnostic: 'Memory collector delayed; showing last known values',
          ),
        );
      }
      return;
    }
    _memoryInFlight = true;
    _memoryInFlightSince = _clock.monotonicElapsed();
    try {
      final sample = await _providers.memory.sample();
      if (_disposed) return;
      _addHistorySample(_memoryHistory, sample.usedPercent);
      _stage(memory: sample, memoryHistoryUpdated: true);
    } catch (error) {
      if (_disposed) return;
      final now = _clock.now();
      final errPercent = Measurement<double>.error(
        unit: '%',
        source: 'memory',
        observedAt: now,
        diagnostic: 'Memory collector failed: $error',
      );
      _addHistorySample(_memoryHistory, errPercent);
      _stage(
        memory: MemorySample(
          totalBytes: null,
          usedBytes: null,
          availableBytes: null,
          usedPercent: errPercent,
          swapTotalBytes: null,
          swapUsedBytes: null,
          swapPercent: null,
          source: 'memory',
          observedAt: now,
          status: MetricStatus.error,
          diagnostic: 'Memory collector failed: $error',
        ),
        memoryHistoryUpdated: true,
      );
    } finally {
      _memoryInFlight = false;
      _memoryInFlightSince = null;
    }
  }

  Future<void> _pollGpu() async {
    if (_disposed) return;
    if (_gpuInFlight) {
      if (_isInFlightPastThreshold(_gpuInFlightSince, hardwareInterval) &&
          snapshot.value.gpu.status == MetricStatus.valid) {
        _stage(
          gpu: snapshot.value.gpu.markStale(
            at: _clock.now(),
            diagnostic: 'GPU collector delayed; showing last known values',
          ),
        );
      }
      return;
    }
    final gen = _gpuGeneration;
    _gpuInFlight = true;
    _gpuInFlightSince = _clock.monotonicElapsed();
    try {
      final sample = await _providers.gpu.sample();
      if (_disposed || gen != _gpuGeneration) return;
      final selected = sample.selectedDevice;
      _addHistorySample(
        _gpuHistory,
        selected?.utilization ??
            Measurement<double>.unavailable(
              unit: '%',
              source: sample.source,
              observedAt: sample.observedAt,
            ),
      );
      _stage(gpu: sample, gpuHistoryUpdated: true);
    } catch (error) {
      if (_disposed || gen != _gpuGeneration) return;
      final now = _clock.now();
      final err = Measurement<double>.error(
        unit: '%',
        source: 'gpu',
        observedAt: now,
        diagnostic: 'GPU collector failed: $error',
      );
      _addHistorySample(_gpuHistory, err);
      _stage(
        gpu: GpuSample(
          devices: const <GpuDeviceSample>[],
          selectedDeviceId: null,
          source: 'gpu',
          observedAt: now,
          status: MetricStatus.error,
          diagnostic: 'GPU collector failed: $error',
        ),
        gpuHistoryUpdated: true,
      );
    } finally {
      _gpuInFlight = false;
      _gpuInFlightSince = null;
    }
  }

  Future<void> _pollNetwork() async {
    if (_disposed) return;
    if (_networkInFlight) {
      if (_isInFlightPastThreshold(_networkInFlightSince, coreInterval) &&
          snapshot.value.network.status == MetricStatus.valid) {
        _stage(
          network: snapshot.value.network.markStale(
            at: _clock.now(),
            diagnostic: 'Network collector delayed; showing last known values',
          ),
        );
      }
      return;
    }
    final gen = _networkGeneration;
    _networkInFlight = true;
    _networkInFlightSince = _clock.monotonicElapsed();
    try {
      final sample = await _providers.network.sample();
      if (_disposed || gen != _networkGeneration) return;
      _addHistorySample(_networkRxHistory, sample.rxBytesPerSec);
      _addHistorySample(_networkTxHistory, sample.txBytesPerSec);
      _stage(network: sample, networkHistoryUpdated: true);
    } catch (error) {
      if (_disposed || gen != _networkGeneration) return;
      final now = _clock.now();
      final err = Measurement<double>.error(
        unit: 'B/s',
        source: 'network',
        observedAt: now,
        diagnostic: 'Network collector failed: $error',
      );
      _addHistorySample(_networkRxHistory, err);
      _addHistorySample(_networkTxHistory, err);
      _stage(
        network: NetworkSample(
          interfaceName: snapshot.value.network.interfaceName,
          availableInterfaces: snapshot.value.network.availableInterfaces,
          rxBytesPerSec: err,
          txBytesPerSec: err,
          source: 'network',
          observedAt: now,
          status: MetricStatus.error,
          diagnostic: 'Network collector failed: $error',
        ),
        networkHistoryUpdated: true,
      );
    } finally {
      _networkInFlight = false;
      _networkInFlightSince = null;
    }
  }

  Future<void> _pollDiskIo() async {
    if (_disposed) return;
    if (_diskIoInFlight) {
      if (_isInFlightPastThreshold(_diskIoInFlightSince, hardwareInterval) &&
          snapshot.value.diskIo.status == MetricStatus.valid) {
        _stage(
          diskIo: snapshot.value.diskIo.markStale(
            at: _clock.now(),
            diagnostic: 'Disk I/O collector delayed; showing last known values',
          ),
        );
      }
      return;
    }
    _diskIoInFlight = true;
    _diskIoInFlightSince = _clock.monotonicElapsed();
    try {
      final sample = await _providers.diskIo.sample();
      if (_disposed) return;
      _stage(diskIo: sample);
    } catch (error) {
      if (_disposed) return;
      final now = _clock.now();
      final err = Measurement<double>.error(
        unit: 'B/s',
        source: 'disk_io',
        observedAt: now,
        diagnostic: 'Disk I/O collector failed: $error',
      );
      _stage(
        diskIo: DiskIoSample(
          devices: snapshot.value.diskIo.devices,
          readBytesPerSec: err,
          writeBytesPerSec: err,
          isActive: false,
          source: 'disk_io',
          observedAt: now,
          status: MetricStatus.error,
          diagnostic: 'Disk I/O collector failed: $error',
        ),
      );
    } finally {
      _diskIoInFlight = false;
      _diskIoInFlightSince = null;
    }
  }

  Future<void> _pollSystemInfo() async {
    if (_disposed) return;
    if (_systemInfoInFlight) {
      if (_isInFlightPastThreshold(_systemInfoInFlightSince, coreInterval) &&
          snapshot.value.systemInfo.status == MetricStatus.valid) {
        _stage(
          systemInfo: snapshot.value.systemInfo.markStale(
            at: _clock.now(),
            diagnostic:
                'System info collector delayed; showing last known values',
          ),
        );
      }
      return;
    }
    _systemInfoInFlight = true;
    _systemInfoInFlightSince = _clock.monotonicElapsed();
    try {
      final sample = await _providers.systemInfo.sample();
      if (_disposed) return;
      _stage(systemInfo: sample);
    } catch (error) {
      if (_disposed) return;
      final now = _clock.now();
      _stage(
        systemInfo: SystemInfoSample(
          osName: snapshot.value.systemInfo.osName,
          kernelVersion: snapshot.value.systemInfo.kernelVersion,
          hostname: snapshot.value.systemInfo.hostname,
          uptime: Measurement<Duration>.error(
            unit: 'duration',
            source: 'system',
            observedAt: now,
            diagnostic: 'System info collector failed: $error',
          ),
          source: 'system',
          observedAt: now,
          status: MetricStatus.error,
          diagnostic: 'System info collector failed: $error',
        ),
      );
    } finally {
      _systemInfoInFlight = false;
      _systemInfoInFlightSince = null;
    }
  }

  void _stage({
    CpuSample? cpu,
    MemorySample? memory,
    GpuSample? gpu,
    StorageSample? storage,
    DiskIoSample? diskIo,
    NetworkSample? network,
    SystemInfoSample? systemInfo,
    OllamaStatusSample? ollama,
    HermesStatusSample? hermes,
    TailscaleStatusSample? tailscale,
    bool cpuHistoryUpdated = false,
    bool memoryHistoryUpdated = false,
    bool gpuHistoryUpdated = false,
    bool networkHistoryUpdated = false,
  }) {
    if (_disposed) return;
    if (cpu != null) _pendingCpu = cpu;
    if (memory != null) _pendingMemory = memory;
    if (gpu != null) _pendingGpu = gpu;
    if (storage != null) _pendingStorage = storage;
    if (diskIo != null) _pendingDiskIo = diskIo;
    if (network != null) _pendingNetwork = network;
    if (systemInfo != null) _pendingSystemInfo = systemInfo;
    if (ollama != null) _pendingOllama = ollama;
    if (hermes != null) _pendingHermes = hermes;
    if (tailscale != null) _pendingTailscale = tailscale;
    if (cpuHistoryUpdated) _pendingCpuHistory = true;
    if (memoryHistoryUpdated) _pendingMemoryHistory = true;
    if (gpuHistoryUpdated) _pendingGpuHistory = true;
    if (networkHistoryUpdated) _pendingNetworkHistory = true;

    if (!_flushScheduled) {
      _flushScheduled = true;
      scheduleMicrotask(_flushPending);
    }
  }

  void _flushPending() {
    _flushScheduled = false;
    if (_disposed) return;
    final hasAny =
        _pendingCpu != null ||
        _pendingMemory != null ||
        _pendingGpu != null ||
        _pendingStorage != null ||
        _pendingDiskIo != null ||
        _pendingNetwork != null ||
        _pendingSystemInfo != null ||
        _pendingOllama != null ||
        _pendingHermes != null ||
        _pendingTailscale != null;
    if (!hasAny) return;

    final neural =
        (_pendingOllama != null ||
            _pendingHermes != null ||
            _pendingTailscale != null)
        ? snapshot.value.neural.copyWith(
            ollama: _pendingOllama,
            hermes: _pendingHermes,
            tailscale: _pendingTailscale,
          )
        : null;

    _publish(
      cpu: _pendingCpu,
      memory: _pendingMemory,
      gpu: _pendingGpu,
      storage: _pendingStorage,
      diskIo: _pendingDiskIo,
      network: _pendingNetwork,
      systemInfo: _pendingSystemInfo,
      neural: neural,
      cpuHistory: _pendingCpuHistory ? _cpuHistory.toUnmodifiableList() : null,
      memoryHistory: _pendingMemoryHistory
          ? _memoryHistory.toUnmodifiableList()
          : null,
      gpuHistory: _pendingGpuHistory ? _gpuHistory.toUnmodifiableList() : null,
      networkRxHistory: _pendingNetworkHistory
          ? _networkRxHistory.toUnmodifiableList()
          : null,
      networkTxHistory: _pendingNetworkHistory
          ? _networkTxHistory.toUnmodifiableList()
          : null,
    );

    _pendingCpu = null;
    _pendingMemory = null;
    _pendingGpu = null;
    _pendingStorage = null;
    _pendingDiskIo = null;
    _pendingNetwork = null;
    _pendingSystemInfo = null;
    _pendingOllama = null;
    _pendingHermes = null;
    _pendingTailscale = null;
    _pendingCpuHistory = false;
    _pendingMemoryHistory = false;
    _pendingGpuHistory = false;
    _pendingNetworkHistory = false;
  }

  void _publish({
    CpuSample? cpu,
    MemorySample? memory,
    GpuSample? gpu,
    StorageSample? storage,
    DiskIoSample? diskIo,
    NetworkSample? network,
    SystemInfoSample? systemInfo,
    NeuralSubsystemSnapshot? neural,
    List<Measurement<double>>? cpuHistory,
    List<Measurement<double>>? memoryHistory,
    List<Measurement<double>>? gpuHistory,
    List<Measurement<double>>? networkRxHistory,
    List<Measurement<double>>? networkTxHistory,
  }) {
    if (_disposed) return;
    snapshot.value = snapshot.value.copyWith(
      cpu: cpu,
      memory: memory,
      gpu: gpu,
      storage: storage,
      diskIo: diskIo,
      network: network,
      systemInfo: systemInfo,
      neural: neural,
      cpuHistory: cpuHistory,
      memoryHistory: memoryHistory,
      gpuHistory: gpuHistory,
      networkRxHistory: networkRxHistory,
      networkTxHistory: networkTxHistory,
      capturedAt: _clock.now(),
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    stop();
    _providers.dispose();
    _services?.dispose();
    snapshot.dispose();
  }
}

/// Tick-based exponential backoff (1x -> 2x -> 4x -> 6x max) for unavailable
/// optional services so missing/stopped daemons do not spawn excessive polls.
class _ServiceBackoff {
  static const int _maxIntervalTicks = 6;

  int _intervalTicks = 1;
  int _ticksUntilNext = 0;

  bool shouldRunTick() {
    if (_ticksUntilNext > 0) {
      _ticksUntilNext--;
      return false;
    }
    return true;
  }

  void recordOutcome({required bool isHealthy}) {
    if (isHealthy) {
      _intervalTicks = 1;
      _ticksUntilNext = 0;
    } else {
      _intervalTicks = (_intervalTicks * 2).clamp(1, _maxIntervalTicks);
      _ticksUntilNext = _intervalTicks - 1;
    }
  }

  void reset() {
    _intervalTicks = 1;
    _ticksUntilNext = 0;
  }
}

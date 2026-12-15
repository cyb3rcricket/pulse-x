/// Explicit lifecycle states for optional local services.
///
/// Kept distinct from [MetricStatus] per `docs/ARCHITECTURE.md` so a stopped
/// optional service is never confused with a hardware fault.
enum ServiceState {
  /// Executable or runtime is not installed on this machine.
  notInstalled,

  /// Installed locally, but service/daemon is not configured or inactive.
  installedInactive,

  /// Runtime or gateway daemon is running and reachable.
  running,

  /// Network/VPN service daemon is running and connected (Tailscale).
  connected,

  /// Service is installed/configured, but currently stopped.
  stopped,

  /// Daemon is running/reachable, but not connected (Tailscale).
  disconnected,

  /// Service appears present, but state could not be reliably determined.
  unknown,

  /// Query timed out, permission denied, or malformed response.
  unavailable,

  /// Unexpected adapter error.
  error,
}

/// Metadata for a model currently resident (loaded) in Ollama memory.
///
/// Residency does NOT imply active token generation.
class OllamaLoadedModel {
  const OllamaLoadedModel({
    required this.name,
    this.parameterSize,
    this.quantization,
    this.memoryBytes,
    this.vramBytes,
    this.contextLength,
    this.expiresAt,
  });

  final String name;
  final String? parameterSize;
  final String? quantization;

  /// Reported total memory allocation in bytes (`size` in `/api/ps`).
  final int? memoryBytes;

  /// Reported VRAM allocation in bytes (`size_vram` in `/api/ps`).
  final int? vramBytes;

  /// Context length when exposed by `/api/ps` or matching `/api/tags`.
  final int? contextLength;

  /// Expiration timestamp reported by `/api/ps`, if present.
  final DateTime? expiresAt;

  /// Ratio of reported VRAM allocation to reported total model memory (0..100).
  double? get vramSharePercent {
    if (memoryBytes == null || memoryBytes! <= 0 || vramBytes == null) {
      return null;
    }
    return ((vramBytes! / memoryBytes!) * 100.0).clamp(0.0, 100.0);
  }
}

/// Metadata for an installed (pulled) local Ollama model from `/api/tags`.
class OllamaInstalledModel {
  const OllamaInstalledModel({
    required this.name,
    this.parameterSize,
    this.quantization,
    this.sizeBytes,
    this.contextLength,
  });

  final String name;
  final String? parameterSize;
  final String? quantization;
  final int? sizeBytes;
  final int? contextLength;
}

/// Read-only local Ollama runtime status sample.
class OllamaStatusSample {
  const OllamaStatusSample({
    required this.state,
    required this.installedModels,
    required this.loadedModels,
    required this.source,
    required this.observedAt,
    this.version,
    this.inventoryAvailable = true,
    this.inventoryDiagnostic,
    this.skippedInvalidInstalledCount = 0,
    this.skippedInvalidLoadedCount = 0,
    this.isStale = false,
    this.staleSince,
    this.diagnostic,
  });

  factory OllamaStatusSample.initial(DateTime now) {
    return OllamaStatusSample(
      state: ServiceState.unknown,
      installedModels: const <OllamaInstalledModel>[],
      loadedModels: const <OllamaLoadedModel>[],
      source: 'http://127.0.0.1:11434',
      observedAt: now,
      diagnostic: 'Checking local Ollama API',
    );
  }

  final ServiceState state;
  final String? version;
  final List<OllamaInstalledModel> installedModels;
  final List<OllamaLoadedModel> loadedModels;
  final String source;
  final DateTime observedAt;
  final bool inventoryAvailable;
  final String? inventoryDiagnostic;
  final int skippedInvalidInstalledCount;
  final int skippedInvalidLoadedCount;
  final bool isStale;
  final DateTime? staleSince;
  final String? diagnostic;

  int get installedCount => installedModels.length;
  int get loadedCount => loadedModels.length;
  bool get isRuntimeAvailable => state == ServiceState.running;

  OllamaStatusSample markStale({required DateTime at, String? diagnostic}) {
    return OllamaStatusSample(
      state: state,
      version: version,
      installedModels: installedModels,
      loadedModels: loadedModels,
      source: source,
      observedAt: observedAt,
      inventoryAvailable: inventoryAvailable,
      inventoryDiagnostic: inventoryDiagnostic,
      skippedInvalidInstalledCount: skippedInvalidInstalledCount,
      skippedInvalidLoadedCount: skippedInvalidLoadedCount,
      isStale: true,
      staleSince: staleSince ?? observedAt,
      diagnostic: diagnostic ?? this.diagnostic,
    );
  }
}

/// Read-only Hermes Agent status sample.
class HermesStatusSample {
  const HermesStatusSample({
    required this.state,
    required this.source,
    required this.observedAt,
    this.version,
    this.backend,
    this.serviceInstalled,
    this.serviceEnabled,
    this.isStale = false,
    this.staleSince,
    this.diagnostic,
  });

  factory HermesStatusSample.initial(DateTime now) {
    return HermesStatusSample(
      state: ServiceState.unknown,
      source: 'hermes gateway',
      observedAt: now,
      diagnostic: 'Checking Hermes Agent status',
    );
  }

  final ServiceState state;
  final String? version;
  final String? backend;
  final bool? serviceInstalled;
  final bool? serviceEnabled;
  final String source;
  final DateTime observedAt;
  final bool isStale;
  final DateTime? staleSince;
  final String? diagnostic;

  HermesStatusSample markStale({required DateTime at, String? diagnostic}) {
    return HermesStatusSample(
      state: state,
      version: version,
      backend: backend,
      serviceInstalled: serviceInstalled,
      serviceEnabled: serviceEnabled,
      source: source,
      observedAt: observedAt,
      isStale: true,
      staleSince: staleSince ?? observedAt,
      diagnostic: diagnostic ?? this.diagnostic,
    );
  }
}

/// Read-only Tailscale status sample with privacy-safe defaults.
///
/// IP addresses, account identifiers, tailnet names, DNS names, and peer
/// details are intentionally excluded from this model.
class TailscaleStatusSample {
  const TailscaleStatusSample({
    required this.state,
    required this.daemonAvailable,
    required this.source,
    required this.observedAt,
    this.backendState,
    this.version,
    this.localDeviceOs,
    this.healthWarningCount = 0,
    this.isStale = false,
    this.staleSince,
    this.diagnostic,
  });

  factory TailscaleStatusSample.initial(DateTime now) {
    return TailscaleStatusSample(
      state: ServiceState.unknown,
      daemonAvailable: false,
      source: 'tailscale status --json',
      observedAt: now,
      diagnostic: 'Checking Tailscale status',
    );
  }

  final ServiceState state;
  final bool daemonAvailable;
  final String? backendState;
  final String? version;
  final String? localDeviceOs;
  final int healthWarningCount;
  final String source;
  final DateTime observedAt;
  final bool isStale;
  final DateTime? staleSince;
  final String? diagnostic;

  TailscaleStatusSample markStale({required DateTime at, String? diagnostic}) {
    return TailscaleStatusSample(
      state: state,
      daemonAvailable: daemonAvailable,
      backendState: backendState,
      version: version,
      localDeviceOs: localDeviceOs,
      healthWarningCount: healthWarningCount,
      source: source,
      observedAt: observedAt,
      isStale: true,
      staleSince: staleSince ?? observedAt,
      diagnostic: diagnostic ?? this.diagnostic,
    );
  }
}

/// Immutable snapshot of all optional Neural Subsystem & connectivity services.
class NeuralSubsystemSnapshot {
  const NeuralSubsystemSnapshot({
    required this.ollama,
    required this.hermes,
    required this.tailscale,
  });

  factory NeuralSubsystemSnapshot.initial(DateTime now) {
    return NeuralSubsystemSnapshot(
      ollama: OllamaStatusSample.initial(now),
      hermes: HermesStatusSample.initial(now),
      tailscale: TailscaleStatusSample.initial(now),
    );
  }

  final OllamaStatusSample ollama;
  final HermesStatusSample hermes;
  final TailscaleStatusSample tailscale;

  NeuralSubsystemSnapshot copyWith({
    OllamaStatusSample? ollama,
    HermesStatusSample? hermes,
    TailscaleStatusSample? tailscale,
  }) {
    return NeuralSubsystemSnapshot(
      ollama: ollama ?? this.ollama,
      hermes: hermes ?? this.hermes,
      tailscale: tailscale ?? this.tailscale,
    );
  }
}

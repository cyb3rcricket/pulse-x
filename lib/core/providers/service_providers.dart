import '../models/service_models.dart';

/// Read-only provider interface for local Ollama runtime & model residency.
abstract interface class OllamaServiceProvider {
  Future<OllamaStatusSample> sample({bool Function()? isCancelled});
  void dispose();
}

/// Read-only provider interface for local Hermes Agent / gateway status.
abstract interface class HermesServiceProvider {
  Future<HermesStatusSample> sample({bool Function()? isCancelled});
  void dispose();
}

/// Read-only provider interface for local Tailscale status.
abstract interface class TailscaleServiceProvider {
  Future<TailscaleStatusSample> sample({bool Function()? isCancelled});
  void dispose();
}

/// Bundle of independently optional local service adapters.
class ServiceProviderSet {
  const ServiceProviderSet({
    required this.ollama,
    required this.hermes,
    required this.tailscale,
  });

  final OllamaServiceProvider ollama;
  final HermesServiceProvider hermes;
  final TailscaleServiceProvider tailscale;

  void dispose() {
    ollama.dispose();
    hermes.dispose();
    tailscale.dispose();
  }
}

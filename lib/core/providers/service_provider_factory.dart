import '../../integrations/hermes/hermes_provider.dart';
import '../../integrations/ollama/ollama_provider.dart';
import '../../integrations/tailscale/tailscale_provider.dart';
import 'io_abstractions.dart';
import 'service_providers.dart';

/// Factory constructing optional read-only local service adapters.
class ServiceProviderFactory {
  const ServiceProviderFactory._();

  static ServiceProviderSet create({
    Clock? clock,
    LocalHttpClient? httpClient,
    CommandRunner? commandRunner,
    Uri? ollamaBaseUri,
  }) {
    final effectiveClock = clock ?? SystemClock();
    final effectiveRunner = commandRunner ?? const IoCommandRunner();
    final effectiveHttp = httpClient ?? IoLocalHttpClient();

    return ServiceProviderSet(
      ollama: LocalOllamaProvider(
        httpClient: effectiveHttp,
        commandRunner: effectiveRunner,
        clock: effectiveClock,
        baseUri: ollamaBaseUri,
      ),
      hermes: LocalHermesProvider(
        commandRunner: effectiveRunner,
        clock: effectiveClock,
      ),
      tailscale: LocalTailscaleProvider(
        commandRunner: effectiveRunner,
        clock: effectiveClock,
      ),
    );
  }
}

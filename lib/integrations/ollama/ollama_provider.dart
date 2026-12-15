import '../../core/models/service_models.dart';
import '../../core/providers/io_abstractions.dart';
import '../../core/providers/service_providers.dart';
import 'ollama_parsers.dart';

/// Read-only local Ollama adapter using loopback HTTP API (`127.0.0.1:11434`).
///
/// Queries only read-only metadata endpoints (`/api/version`, `/api/ps`,
/// `/api/tags`). Never issues inference requests (`/api/generate`, `/api/chat`),
/// never downloads models, and never follows redirects.
class LocalOllamaProvider implements OllamaServiceProvider {
  LocalOllamaProvider({
    required this._httpClient,
    required this._commandRunner,
    required this._clock,
    Uri? baseUri,
    this.requestTimeout = const Duration(seconds: 2),
  }) : _baseUri = baseUri ?? Uri.parse('http://127.0.0.1:11434');

  final LocalHttpClient _httpClient;
  final CommandRunner _commandRunner;
  final Clock _clock;
  final Uri _baseUri;
  final Duration requestTimeout;

  @override
  Future<OllamaStatusSample> sample({bool Function()? isCancelled}) async {
    final now = _clock.now();
    final source = _baseUri.toString();

    OllamaStatusSample cancelledSample() => OllamaStatusSample(
      state: ServiceState.installedInactive,
      installedModels: const <OllamaInstalledModel>[],
      loadedModels: const <OllamaLoadedModel>[],
      source: 'preferences',
      observedAt: _clock.now(),
      diagnostic: 'Disabled in preferences',
    );

    if (isCancelled?.call() == true) return cancelledSample();

    final psResponse = await _httpClient.getLoopback(
      _baseUri.resolve('/api/ps'),
      timeout: requestTimeout,
    );

    if (isCancelled?.call() == true) return cancelledSample();

    if (psResponse.timedOut) {
      return OllamaStatusSample(
        state: ServiceState.unavailable,
        installedModels: const <OllamaInstalledModel>[],
        loadedModels: const <OllamaLoadedModel>[],
        source: source,
        observedAt: now,
        diagnostic: 'Local Ollama API timed out',
      );
    }

    if (psResponse.connectionRefused) {
      if (isCancelled?.call() == true) return cancelledSample();
      final installed = await _isOllamaCliInstalled();
      if (isCancelled?.call() == true) return cancelledSample();
      return OllamaStatusSample(
        state: installed ? ServiceState.stopped : ServiceState.notInstalled,
        installedModels: const <OllamaInstalledModel>[],
        loadedModels: const <OllamaLoadedModel>[],
        source: source,
        observedAt: now,
        diagnostic: installed
            ? 'Ollama installed, local daemon not listening'
            : 'Ollama not installed',
      );
    }

    if (!psResponse.isOk) {
      return OllamaStatusSample(
        state: ServiceState.unavailable,
        installedModels: const <OllamaInstalledModel>[],
        loadedModels: const <OllamaLoadedModel>[],
        source: source,
        observedAt: now,
        diagnostic:
            psResponse.errorMessage ??
            'Ollama /api/ps returned HTTP ${psResponse.statusCode}',
      );
    }

    if (isCancelled?.call() == true) return cancelledSample();

    // Query /api/tags and /api/version concurrently (both read-only, short timeout).
    final results = await Future.wait<LocalHttpResponse>(
      <Future<LocalHttpResponse>>[
        _httpClient.getLoopback(
          _baseUri.resolve('/api/tags'),
          timeout: requestTimeout,
        ),
        _httpClient.getLoopback(
          _baseUri.resolve('/api/version'),
          timeout: requestTimeout,
        ),
      ],
    );

    if (isCancelled?.call() == true) return cancelledSample();

    final tagsResponse = results[0];
    final versionResponse = results[1];

    OllamaParsedList<OllamaInstalledModel>? parsedTags;
    String? inventoryDiagnostic;
    if (!tagsResponse.isOk) {
      inventoryDiagnostic = tagsResponse.timedOut
          ? 'Installed model inventory timed out'
          : (tagsResponse.errorMessage ??
                'Ollama /api/tags returned HTTP ${tagsResponse.statusCode}');
    } else {
      parsedTags = parseOllamaTagsDetailed(tagsResponse.body);
      if (parsedTags == null) {
        inventoryDiagnostic = 'Malformed JSON from Ollama /api/tags';
      }
    }

    final inventoryAvailable = parsedTags != null;
    final installedModels = parsedTags?.items ?? const <OllamaInstalledModel>[];
    final skippedInstalled = parsedTags?.skippedInvalidCount ?? 0;

    final installedByName = <String, OllamaInstalledModel>{
      for (final m in installedModels) m.name: m,
    };

    final parsedPs = parseOllamaPsDetailed(
      psResponse.body,
      installedByName: installedByName,
    );
    if (parsedPs == null) {
      return OllamaStatusSample(
        state: ServiceState.unavailable,
        installedModels: installedModels,
        loadedModels: const <OllamaLoadedModel>[],
        inventoryAvailable: inventoryAvailable,
        inventoryDiagnostic: inventoryDiagnostic,
        skippedInvalidInstalledCount: skippedInstalled,
        source: source,
        observedAt: now,
        diagnostic: 'Malformed JSON from Ollama /api/ps',
      );
    }

    final version = versionResponse.isOk
        ? parseOllamaVersionJson(versionResponse.body)
        : null;

    return OllamaStatusSample(
      state: ServiceState.running,
      version: version,
      installedModels: installedModels,
      loadedModels: parsedPs.items,
      inventoryAvailable: inventoryAvailable,
      inventoryDiagnostic: inventoryDiagnostic,
      skippedInvalidInstalledCount: skippedInstalled,
      skippedInvalidLoadedCount: parsedPs.skippedInvalidCount,
      source: source,
      observedAt: now,
    );
  }

  Future<bool> _isOllamaCliInstalled() async {
    // Non-executing presence check: never spawns `ollama --version`, which
    // would read OLLAMA_HOST and potentially issue outbound HTTP requests.
    final resolved = await _commandRunner.findExecutable('ollama');
    return resolved != null;
  }

  @override
  void dispose() {
    _httpClient.close();
  }
}

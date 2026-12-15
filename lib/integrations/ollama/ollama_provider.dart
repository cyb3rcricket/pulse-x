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

  bool? _cliInstalledCache;

  @override
  Future<OllamaStatusSample> sample() async {
    final now = _clock.now();
    final source = _baseUri.toString();

    final psResponse = await _httpClient.getLoopback(
      _baseUri.resolve('/api/ps'),
      timeout: requestTimeout,
    );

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
      final installed = await _isOllamaCliInstalled();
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

    final tagsResponse = results[0];
    final versionResponse = results[1];

    final installedModels = tagsResponse.isOk
        ? (parseOllamaTagsJson(tagsResponse.body) ??
              const <OllamaInstalledModel>[])
        : const <OllamaInstalledModel>[];

    final installedByName = <String, OllamaInstalledModel>{
      for (final m in installedModels) m.name: m,
    };

    final loadedModels = parseOllamaPsJson(
      psResponse.body,
      installedByName: installedByName,
    );
    if (loadedModels == null) {
      return OllamaStatusSample(
        state: ServiceState.unavailable,
        installedModels: installedModels,
        loadedModels: const <OllamaLoadedModel>[],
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
      loadedModels: loadedModels,
      source: source,
      observedAt: now,
    );
  }

  Future<bool> _isOllamaCliInstalled() async {
    if (_cliInstalledCache != null) return _cliInstalledCache!;
    final result = await _commandRunner.run('ollama', const <String>[
      '--version',
    ], timeout: const Duration(seconds: 2));
    if (result.executableNotFound) {
      _cliInstalledCache = false;
      return false;
    }
    // If binary exists (even if daemon is stopped, `ollama --version` runs).
    _cliInstalledCache = !result.executableNotFound;
    return _cliInstalledCache!;
  }

  @override
  void dispose() {
    _httpClient.close();
  }
}

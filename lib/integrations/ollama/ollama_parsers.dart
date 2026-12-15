import 'dart:convert';

import '../../core/models/service_models.dart';

/// Parses `GET /api/version` JSON payload from local Ollama.
String? parseOllamaVersionJson(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    final version = decoded['version'];
    if (version is String && version.trim().isNotEmpty) {
      return version.trim();
    }
    return null;
  } catch (_) {
    return null;
  }
}

/// Detailed parse result distinguishing valid entries from skipped invalid rows.
class OllamaParsedList<T> {
  const OllamaParsedList({
    required this.items,
    required this.skippedInvalidCount,
  });

  final List<T> items;
  final int skippedInvalidCount;
}

/// Parses `GET /api/tags` JSON payload into installed local Ollama models with
/// explicit tracking of any malformed/unrecognized model rows.
OllamaParsedList<OllamaInstalledModel>? parseOllamaTagsDetailed(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    final rawModels = decoded['models'];
    if (rawModels is! List<dynamic>) return null;

    final models = <OllamaInstalledModel>[];
    var skipped = 0;
    for (final entry in rawModels) {
      if (entry is! Map<String, dynamic>) {
        skipped++;
        continue;
      }
      final name =
          _nonEmptyString(entry['name']) ?? _nonEmptyString(entry['model']);
      if (name == null) {
        skipped++;
        continue;
      }

      final details = entry['details'] is Map<String, dynamic>
          ? entry['details'] as Map<String, dynamic>
          : const <String, dynamic>{};

      models.add(
        OllamaInstalledModel(
          name: name,
          parameterSize: _nonEmptyString(details['parameter_size']),
          quantization: _nonEmptyString(details['quantization_level']),
          sizeBytes: _nonNegativeInt(entry['size']),
          contextLength:
              _positiveInt(entry['context_length']) ??
              _positiveInt(details['context_length']),
        ),
      );
    }
    return OllamaParsedList<OllamaInstalledModel>(
      items: List<OllamaInstalledModel>.unmodifiable(models),
      skippedInvalidCount: skipped,
    );
  } catch (_) {
    return null;
  }
}

/// Parses `GET /api/tags` JSON payload into installed local Ollama models.
///
/// Returns null if the payload is malformed JSON or missing a `models` list.
List<OllamaInstalledModel>? parseOllamaTagsJson(String body) =>
    parseOllamaTagsDetailed(body)?.items;

/// Detailed parse for `GET /api/ps` tracking any skipped invalid entries.
OllamaParsedList<OllamaLoadedModel>? parseOllamaPsDetailed(
  String body, {
  Map<String, OllamaInstalledModel> installedByName =
      const <String, OllamaInstalledModel>{},
}) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    final rawModels = decoded['models'];
    if (rawModels is! List<dynamic>) return null;

    final models = <OllamaLoadedModel>[];
    var skipped = 0;
    for (final entry in rawModels) {
      if (entry is! Map<String, dynamic>) {
        skipped++;
        continue;
      }
      final name =
          _nonEmptyString(entry['name']) ?? _nonEmptyString(entry['model']);
      if (name == null) {
        skipped++;
        continue;
      }

      final details = entry['details'] is Map<String, dynamic>
          ? entry['details'] as Map<String, dynamic>
          : const <String, dynamic>{};
      final fallback = installedByName[name];

      DateTime? expiresAt;
      final rawExpires = _nonEmptyString(entry['expires_at']);
      if (rawExpires != null) {
        expiresAt = DateTime.tryParse(rawExpires);
      }

      models.add(
        OllamaLoadedModel(
          name: name,
          parameterSize:
              _nonEmptyString(details['parameter_size']) ??
              fallback?.parameterSize,
          quantization:
              _nonEmptyString(details['quantization_level']) ??
              fallback?.quantization,
          memoryBytes: _nonNegativeInt(entry['size']),
          vramBytes: _nonNegativeInt(entry['size_vram']),
          contextLength:
              _positiveInt(entry['context_length']) ??
              _positiveInt(details['context_length']) ??
              fallback?.contextLength,
          expiresAt: expiresAt,
        ),
      );
    }
    return OllamaParsedList<OllamaLoadedModel>(
      items: List<OllamaLoadedModel>.unmodifiable(models),
      skippedInvalidCount: skipped,
    );
  } catch (_) {
    return null;
  }
}

/// Parses `GET /api/ps` JSON payload into currently resident (loaded) models.
///
/// Optionally enriches missing `context_length`, `parameter_size`, or
/// `quantization_level` from [installedByName] when `/api/ps` omits them.
/// Returns null if the payload is malformed JSON or missing a `models` list.
List<OllamaLoadedModel>? parseOllamaPsJson(
  String body, {
  Map<String, OllamaInstalledModel> installedByName =
      const <String, OllamaInstalledModel>{},
}) => parseOllamaPsDetailed(body, installedByName: installedByName)?.items;

String? _nonEmptyString(Object? value) {
  if (value is String && value.trim().isNotEmpty) {
    return value.trim();
  }
  return null;
}

int? _nonNegativeInt(Object? value) {
  if (value is int && value >= 0) return value;
  if (value is num && value.isFinite && value >= 0) return value.round();
  return null;
}

int? _positiveInt(Object? value) {
  final v = _nonNegativeInt(value);
  return (v != null && v > 0) ? v : null;
}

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

/// Parses `GET /api/tags` JSON payload into installed local Ollama models.
///
/// Returns null if the payload is malformed JSON or missing a `models` list.
List<OllamaInstalledModel>? parseOllamaTagsJson(String body) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    final rawModels = decoded['models'];
    if (rawModels is! List<dynamic>) return null;

    final models = <OllamaInstalledModel>[];
    for (final entry in rawModels) {
      if (entry is! Map<String, dynamic>) continue;
      final name =
          _nonEmptyString(entry['name']) ?? _nonEmptyString(entry['model']);
      if (name == null) continue;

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
    return List<OllamaInstalledModel>.unmodifiable(models);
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
}) {
  try {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return null;
    final rawModels = decoded['models'];
    if (rawModels is! List<dynamic>) return null;

    final models = <OllamaLoadedModel>[];
    for (final entry in rawModels) {
      if (entry is! Map<String, dynamic>) continue;
      final name =
          _nonEmptyString(entry['name']) ?? _nonEmptyString(entry['model']);
      if (name == null) continue;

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
    return List<OllamaLoadedModel>.unmodifiable(models);
  } catch (_) {
    return null;
  }
}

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

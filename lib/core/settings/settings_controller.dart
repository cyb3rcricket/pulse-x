import 'package:flutter/foundation.dart';

import 'app_settings.dart';
import 'settings_store.dart';

/// Reactive controller holding validated [AppSettings] backed by a
/// [SettingsStore].
class SettingsController {
  SettingsController({required this._store, AppSettings? initialSettings})
    : settings = ValueNotifier<AppSettings>(
        (initialSettings ?? AppSettings.defaults).validated(),
      );

  final SettingsStore _store;
  late final ValueNotifier<AppSettings> settings;
  bool _recoveredFromCorruption = false;
  bool _disposed = false;

  bool get recoveredFromCorruption => _recoveredFromCorruption;
  AppSettings get value => settings.value;

  Future<void> load() async {
    final result = await _store.load();
    if (_disposed) return;
    _recoveredFromCorruption = result.recoveredFromCorruption;
    settings.value = result.settings;
  }

  Future<void> update(AppSettings next) async {
    if (_disposed) return;
    final validated = next.validated();
    settings.value = validated;
    await _store.save(validated);
  }

  Future<void> resetAll() async {
    if (_disposed) return;
    settings.value = AppSettings.defaults;
    await _store.reset();
  }

  Future<void> resetAppearance() async {
    await update(settings.value.resetAppearance());
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    settings.dispose();
  }
}

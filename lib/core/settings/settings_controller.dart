import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_settings.dart';
import 'settings_store.dart';

/// Reactive controller holding validated [AppSettings] backed by a
/// [SettingsStore].
///
/// Serializes and coalesces overlapping writes so rapid UI adjustments (such as
/// sliders) never collide, and reverts to the last durable state while
/// surfacing an error message if storage persistence fails.
class SettingsController {
  SettingsController({
    required this._store,
    AppSettings? initialSettings,
    bool? isLoaded,
  }) : _lastDurable = (initialSettings ?? AppSettings.defaults).validated(),
       _loaded = isLoaded ?? (initialSettings != null),
       settings = ValueNotifier<AppSettings>(
         (initialSettings ?? AppSettings.defaults).validated(),
       ),
       lastSaveError = ValueNotifier<String?>(null);

  final SettingsStore _store;
  late final ValueNotifier<AppSettings> settings;
  late final ValueNotifier<String?> lastSaveError;

  AppSettings _lastDurable;
  bool _loaded;
  bool _recoveredFromCorruption = false;
  bool _disposed = false;

  bool _saving = false;
  AppSettings? _queuedTarget;
  bool _queuedIsReset = false;
  final List<Completer<bool>> _pendingCompleters = <Completer<bool>>[];

  bool get recoveredFromCorruption => _recoveredFromCorruption;
  bool get isLoaded => _loaded;
  AppSettings get value => settings.value;

  Future<void> load() async {
    final result = await _store.load();
    if (_disposed) return;
    _loaded = true;
    _recoveredFromCorruption = result.recoveredFromCorruption;
    _lastDurable = result.settings.validated();
    if (!_saving && _queuedTarget == null) {
      settings.value = _lastDurable;
    }
  }

  Future<bool> update(AppSettings next) {
    if (_disposed) return Future<bool>.value(false);
    final validated = next.validated();
    settings.value = validated;
    return _enqueuePersist(validated, isReset: false);
  }

  Future<bool> resetAll() {
    if (_disposed) return Future<bool>.value(false);
    settings.value = AppSettings.defaults;
    return _enqueuePersist(AppSettings.defaults, isReset: true);
  }

  Future<bool> resetAppearance() {
    return update(settings.value.resetAppearance());
  }

  Future<bool> _enqueuePersist(AppSettings target, {required bool isReset}) {
    final completer = Completer<bool>();
    _queuedTarget = target;
    _queuedIsReset = isReset;
    _pendingCompleters.add(completer);
    if (!_saving) {
      unawaited(_drainSaveQueue());
    }
    return completer.future;
  }

  Future<void> _drainSaveQueue() async {
    _saving = true;
    try {
      while (_queuedTarget != null && !_disposed) {
        final target = _queuedTarget!;
        final isReset = _queuedIsReset;
        _queuedTarget = null;
        _queuedIsReset = false;

        final batchCompleters = List<Completer<bool>>.from(_pendingCompleters);
        _pendingCompleters.clear();

        var succeeded = false;
        try {
          if (isReset) {
            await _store.reset();
          } else {
            await _store.save(target);
          }
          succeeded = true;
          if (!_disposed) {
            _lastDurable = target;
            lastSaveError.value = null;
          }
        } catch (_) {
          succeeded = false;
          if (!_disposed) {
            lastSaveError.value =
                'Could not save preferences; restored last saved state.';
            // Only revert in-memory value if no newer write was queued.
            if (_queuedTarget == null) {
              settings.value = _lastDurable;
            }
          }
        }

        for (final c in batchCompleters) {
          if (!c.isCompleted) {
            c.complete(succeeded);
          }
        }
      }
    } finally {
      _saving = false;
      for (final c in _pendingCompleters) {
        if (!c.isCompleted) {
          c.complete(false);
        }
      }
      _pendingCompleters.clear();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _queuedTarget = null;
    for (final c in _pendingCompleters) {
      if (!c.isCompleted) {
        c.complete(false);
      }
    }
    _pendingCompleters.clear();
    settings.dispose();
    lastSaveError.dispose();
  }
}

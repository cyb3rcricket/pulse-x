import 'dart:convert';
import 'dart:io';

import 'app_settings.dart';

/// Result of loading persisted settings, flagging safe fallback recovery.
class SettingsLoadResult {
  const SettingsLoadResult({
    required this.settings,
    this.recoveredFromCorruption = false,
    this.diagnostic,
  });

  final AppSettings settings;
  final bool recoveredFromCorruption;
  final String? diagnostic;
}

/// Abstract user-level settings persistence interface.
abstract interface class SettingsStore {
  Future<SettingsLoadResult> load();
  Future<void> save(AppSettings settings);
  Future<void> reset();
}

/// Cross-platform JSON file store in standard user-level configuration paths.
///
/// - Linux: `$XDG_CONFIG_HOME/pulse_x/settings.json` (fallback `~/.config/pulse_x/settings.json`)
/// - macOS: `~/Library/Application Support/pulse_x/settings.json`
/// - Windows: `%APPDATA%\pulse_x\settings.json`
class FileSettingsStore implements SettingsStore {
  FileSettingsStore({this._filePathOverride});

  final String? _filePathOverride;

  String resolvePath() {
    if (_filePathOverride != null) return _filePathOverride;
    final env = Platform.environment;

    final explicitDir = env['PULSE_X_CONFIG_DIR'];
    if (explicitDir != null && explicitDir.trim().isNotEmpty) {
      return '${explicitDir.trim()}/settings.json';
    }

    if (Platform.isLinux) {
      final xdg = env['XDG_CONFIG_HOME'];
      final base = (xdg != null && xdg.trim().isNotEmpty)
          ? xdg.trim()
          : '${env['HOME'] ?? '.'}/.config';
      return '$base/pulse_x/settings.json';
    }
    if (Platform.isMacOS) {
      final home = env['HOME'] ?? '.';
      return '$home/Library/Application Support/pulse_x/settings.json';
    }
    if (Platform.isWindows) {
      final appData = env['APPDATA'] ?? env['USERPROFILE'] ?? '.';
      return '$appData\\pulse_x\\settings.json';
    }
    return 'pulse_x_settings.json';
  }

  @override
  Future<SettingsLoadResult> load() async {
    final path = resolvePath();
    final file = File(path);
    if (!await file.exists()) {
      return const SettingsLoadResult(settings: AppSettings.defaults);
    }

    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) {
        return const SettingsLoadResult(
          settings: AppSettings.defaults,
          recoveredFromCorruption: true,
          diagnostic: 'Empty settings file; restored defaults',
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const SettingsLoadResult(
          settings: AppSettings.defaults,
          recoveredFromCorruption: true,
          diagnostic: 'Invalid settings structure; restored defaults',
        );
      }
      return SettingsLoadResult(settings: AppSettings.fromJson(decoded));
    } catch (_) {
      return const SettingsLoadResult(
        settings: AppSettings.defaults,
        recoveredFromCorruption: true,
        diagnostic: 'Corrupted settings JSON; restored defaults safely',
      );
    }
  }

  @override
  Future<void> save(AppSettings settings) async {
    final path = resolvePath();
    final file = File(path);
    await file.parent.create(recursive: true);

    final encoded = const JsonEncoder.withIndent('  ')
        .convert(settings.validated().toJson());
    // Atomic write via sibling temp file + rename to avoid half-written files.
    final tempFile = File('$path.tmp');
    await tempFile.writeAsString('$encoded\n', flush: true);
    await tempFile.rename(path);
  }

  @override
  Future<void> reset() async {
    await save(AppSettings.defaults);
  }
}

/// Deterministic in-memory [SettingsStore] for tests.
class MemorySettingsStore implements SettingsStore {
  MemorySettingsStore([AppSettings? initial])
    : _stored = initial ?? AppSettings.defaults;

  AppSettings _stored;
  int saveCount = 0;

  @override
  Future<SettingsLoadResult> load() async =>
      SettingsLoadResult(settings: _stored);

  @override
  Future<void> save(AppSettings settings) async {
    _stored = settings.validated();
    saveCount++;
  }

  @override
  Future<void> reset() async {
    _stored = AppSettings.defaults;
    saveCount++;
  }
}

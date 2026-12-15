import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../providers/safe_file_ops.dart';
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
  FileSettingsStore({
    this._filePathOverride,
    this._environmentOverride,
    this.maxSettingsBytes = defaultMaxSettingsBytes,
    this.readTimeout = defaultReadTimeout,
  });

  static const int defaultMaxSettingsBytes = 256 * 1024; // 256 KiB
  static const Duration defaultReadTimeout = Duration(seconds: 1);

  final String? _filePathOverride;
  final Map<String, String>? _environmentOverride;
  final int maxSettingsBytes;
  final Duration readTimeout;
  Future<void> _writeQueue = Future<void>.value();

  static final AppSettings _conservativeCorruptFallback = AppSettings.defaults
      .copyWith(
        enableOllama: false,
        enableHermes: false,
        enableTailscale: false,
      );

  String resolvePath() {
    if (_filePathOverride != null) {
      if (!isValidAbsolutePath(_filePathOverride)) {
        throw FileSystemException(
          'Settings file path must be absolute',
          _filePathOverride,
        );
      }
      return _filePathOverride;
    }
    final env = _environmentOverride ?? Platform.environment;

    final explicitDir = env['PULSE_X_CONFIG_DIR']?.trim();
    if (explicitDir != null && explicitDir.isNotEmpty) {
      if (!isValidAbsolutePath(explicitDir)) {
        throw FileSystemException(
          'PULSE_X_CONFIG_DIR must be an absolute path',
          explicitDir,
        );
      }
      return '$explicitDir/settings.json';
    }

    if (Platform.isLinux) {
      final xdg = env['XDG_CONFIG_HOME']?.trim();
      if (xdg != null && xdg.isNotEmpty) {
        if (!isValidAbsolutePath(xdg)) {
          throw FileSystemException(
            'XDG_CONFIG_HOME must be an absolute path',
            xdg,
          );
        }
        return '$xdg/pulse_x/settings.json';
      }
      final home = env['HOME']?.trim();
      if (!isValidAbsolutePath(home)) {
        throw const FileSystemException(
          'Cannot resolve absolute config directory (HOME unset or relative)',
        );
      }
      return '$home/.config/pulse_x/settings.json';
    }
    if (Platform.isMacOS) {
      final home = env['HOME']?.trim();
      if (!isValidAbsolutePath(home)) {
        throw const FileSystemException(
          'Cannot resolve absolute config directory (HOME unset or relative)',
        );
      }
      return '$home/Library/Application Support/pulse_x/settings.json';
    }
    if (Platform.isWindows) {
      final appData = (env['APPDATA'] ?? env['USERPROFILE'])?.trim();
      if (!isValidAbsolutePath(appData)) {
        throw const FileSystemException(
          'Cannot resolve absolute config directory (APPDATA unset or relative)',
        );
      }
      return '$appData\\pulse_x\\settings.json';
    }
    throw const FileSystemException(
      'Unsupported platform for default settings path',
    );
  }

  @override
  Future<SettingsLoadResult> load() async {
    final String path;
    try {
      path = resolvePath();
    } on FileSystemException {
      return SettingsLoadResult(
        settings: _conservativeCorruptFallback,
        recoveredFromCorruption: true,
        diagnostic:
            'Config path unavailable; disabled optional integrations safely',
      );
    }

    final entityType = await FileSystemEntity.type(path, followLinks: false);
    if (entityType != FileSystemEntityType.notFound &&
        entityType != FileSystemEntityType.file) {
      // Immediately reject symlinks, directories, FIFOs (named pipes), sockets,
      // and other non-regular files WITHOUT opening them so startup cannot hang.
      return SettingsLoadResult(
        settings: _conservativeCorruptFallback,
        recoveredFromCorruption: true,
        diagnostic:
            'Refused non-regular settings path ($entityType); disabled optional integrations safely',
      );
    }

    if (entityType == FileSystemEntityType.notFound) {
      // Distinguish genuinely absent first-run settings (ENOENT) from paths
      // hidden behind an unreadable parent directory (EACCES).
      try {
        final probe = await File(path)
            .open(mode: FileMode.read)
            .timeout(readTimeout);
        await probe.close();
        final recheck = await FileSystemEntity.type(path, followLinks: false);
        if (recheck != FileSystemEntityType.file) {
          return SettingsLoadResult(
            settings: _conservativeCorruptFallback,
            recoveredFromCorruption: true,
            diagnostic:
                'Refused non-regular settings path ($recheck); disabled optional integrations safely',
          );
        }
      } on FileSystemException catch (error) {
        final code = error.osError?.errorCode;
        final isMissing = code == 2 || (Platform.isWindows && code == 3);
        if (isMissing) {
          return const SettingsLoadResult(settings: AppSettings.defaults);
        }
        return SettingsLoadResult(
          settings: _conservativeCorruptFallback,
          recoveredFromCorruption: true,
          diagnostic:
              'Settings file unreadable; disabled optional integrations safely',
        );
      } on TimeoutException {
        return SettingsLoadResult(
          settings: _conservativeCorruptFallback,
          recoveredFromCorruption: true,
          diagnostic: 'Timed out checking settings path; disabled optional integrations safely',
        );
      }
    }

    final stat = await FileStat.stat(path);
    if (stat.type != FileSystemEntityType.file) {
      return SettingsLoadResult(
        settings: _conservativeCorruptFallback,
        recoveredFromCorruption: true,
        diagnostic:
            'Refused non-regular settings path (${stat.type}); disabled optional integrations safely',
      );
    }
    if (stat.size > maxSettingsBytes) {
      return SettingsLoadResult(
        settings: _conservativeCorruptFallback,
        recoveredFromCorruption: true,
        diagnostic:
            'Settings file exceeds $maxSettingsBytes-byte limit; disabled optional integrations safely',
      );
    }

    final String raw;
    try {
      final bytes = await _readBoundedBytes(
        File(path),
        maxSettingsBytes,
        readTimeout,
      );
      if (bytes == null) {
        return SettingsLoadResult(
          settings: _conservativeCorruptFallback,
          recoveredFromCorruption: true,
          diagnostic:
              'Settings file exceeds $maxSettingsBytes-byte limit; disabled optional integrations safely',
        );
      }
      raw = utf8.decode(bytes);
    } on FileSystemException catch (error) {
      final code = error.osError?.errorCode;
      final isMissing = code == 2 || (Platform.isWindows && code == 3);
      if (isMissing) {
        return const SettingsLoadResult(settings: AppSettings.defaults);
      }
      return SettingsLoadResult(
        settings: _conservativeCorruptFallback,
        recoveredFromCorruption: true,
        diagnostic:
            'Settings file unreadable; disabled optional integrations safely',
      );
    } on TimeoutException {
      return SettingsLoadResult(
        settings: _conservativeCorruptFallback,
        recoveredFromCorruption: true,
        diagnostic: 'Timed out reading settings file; disabled optional integrations safely',
      );
    } on FormatException {
      return SettingsLoadResult(
        settings: _conservativeCorruptFallback,
        recoveredFromCorruption: true,
        diagnostic: 'Invalid UTF-8 in settings file; disabled optional integrations safely',
      );
    }

    try {
      if (raw.trim().isEmpty) {
        return SettingsLoadResult(
          settings: _conservativeCorruptFallback,
          recoveredFromCorruption: true,
          diagnostic: 'Empty settings file; restored conservative defaults (integrations off)',
        );
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return SettingsLoadResult(
          settings: _conservativeCorruptFallback,
          recoveredFromCorruption: true,
          diagnostic: 'Invalid settings structure; restored conservative defaults (integrations off)',
        );
      }
      final parsed = AppSettings.parseJson(decoded);
      return SettingsLoadResult(
        settings: parsed.settings,
        recoveredFromCorruption: parsed.recoveredFromCorruption,
        diagnostic: parsed.diagnostic,
      );
    } catch (_) {
      return SettingsLoadResult(
        settings: _conservativeCorruptFallback,
        recoveredFromCorruption: true,
        diagnostic: 'Corrupted settings JSON; restored conservative defaults (integrations off)',
      );
    }
  }

  static Future<Uint8List?> _readBoundedBytes(
    File file,
    int maxBytes,
    Duration timeout,
  ) async {
    final stopwatch = Stopwatch()..start();
    Duration remaining() {
      final left = timeout - stopwatch.elapsed;
      return left.isNegative ? Duration.zero : left;
    }

    final raf = await file.open(mode: FileMode.read).timeout(remaining());
    try {
      final builder = BytesBuilder(copy: false);
      const chunkSize = 16 * 1024;
      while (true) {
        final left = remaining();
        if (left <= Duration.zero) {
          throw TimeoutException('Timed out reading settings file', timeout);
        }
        final toRead = (maxBytes + 1 - builder.length).clamp(1, chunkSize);
        final chunk = await raf.read(toRead).timeout(left);
        if (chunk.isEmpty) {
          break;
        }
        builder.add(chunk);
        if (builder.length > maxBytes) {
          return null;
        }
      }
      return builder.takeBytes();
    } finally {
      try {
        await raf.close();
      } catch (_) {}
    }
  }

  @override
  Future<void> save(AppSettings settings) {
    final completer = Completer<void>();
    _writeQueue = _writeQueue.then((_) async {
      try {
        final path = resolvePath();
        final encoded = const JsonEncoder.withIndent('  ')
            .convert(settings.validated().toJson());
        await writeTextFileAtomicallyExclusive(
          targetPath: path,
          content: '$encoded\n',
          restrictDirPermissions: true,
          restrictFilePermissions: true,
        );
        completer.complete();
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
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

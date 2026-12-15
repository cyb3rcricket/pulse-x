import 'dart:io';

import '../core/providers/safe_file_ops.dart';

/// Platform-independent opt-in launch-at-login adapter.
///
/// Must NEVER enable autostart automatically; only mutates user-level login
/// entries when explicitly requested by the user in Preferences.
abstract interface class AutostartAdapter {
  bool get isSupported;
  String? get unsupportedReason;
  Future<bool> isEnabled({bool verifyExecutableExists = false});
  Future<bool> setEnabled(bool enabled);
}

/// Linux user-level XDG Autostart implementation (`~/.config/autostart/pulse-x.desktop`).
class LinuxXdgAutostartAdapter implements AutostartAdapter {
  LinuxXdgAutostartAdapter({
    this._desktopFilePathOverride,
    this._executablePathOverride,
    this._environmentOverride,
  });

  static const String managedMarker = 'X-PulseX-Managed=true';

  final String? _desktopFilePathOverride;
  final String? _executablePathOverride;
  final Map<String, String>? _environmentOverride;

  @override
  bool get isSupported => Platform.isLinux || _desktopFilePathOverride != null;

  @override
  String? get unsupportedReason =>
      isSupported ? null : 'XDG Autostart is Linux-only';

  String resolveDesktopFilePath() {
    if (_desktopFilePathOverride != null) {
      if (!isValidAbsolutePath(_desktopFilePathOverride)) {
        throw FileSystemException(
          'Autostart desktop path must be absolute',
          _desktopFilePathOverride,
        );
      }
      return _desktopFilePathOverride;
    }
    final env = _environmentOverride ?? Platform.environment;
    final xdg = env['XDG_CONFIG_HOME']?.trim();
    if (xdg != null && xdg.isNotEmpty) {
      if (!isValidAbsolutePath(xdg)) {
        throw FileSystemException(
          'XDG_CONFIG_HOME must be an absolute path',
          xdg,
        );
      }
      return '$xdg/autostart/pulse-x.desktop';
    }
    final home = env['HOME']?.trim();
    if (!isValidAbsolutePath(home)) {
      throw const FileSystemException(
        'Cannot resolve absolute autostart directory (HOME unset or relative)',
      );
    }
    return '$home/.config/autostart/pulse-x.desktop';
  }

  String resolveExecutablePath() {
    return _executablePathOverride ?? Platform.resolvedExecutable;
  }

  /// Validates and encodes an executable path per the Freedesktop Desktop Entry
  /// `Exec` specification (escaping `%` as `%%`, quoting paths with reserved
  /// characters, and rejecting unrepresentable control characters like newlines
  /// or NUL bytes). Returns null if the path cannot be represented safely.
  static String? tryFormatExecLine(String executablePath) {
    if (executablePath.isEmpty ||
        executablePath.contains('\n') ||
        executablePath.contains('\r') ||
        executablePath.contains('\u0000')) {
      return null;
    }
    // Field codes in Desktop Entry Exec values expand single `%`.
    final percentEscaped = executablePath.replaceAll('%', '%%');
    final needsQuoting = RegExp(r'''[\s"'\\$`<>~|&;*?#()\[\]{}]''')
        .hasMatch(percentEscaped);
    if (!needsQuoting) return percentEscaped;
    final escaped = percentEscaped
        .replaceAll(r'\', r'\\')
        .replaceAll('"', r'\"')
        .replaceAll(r'$', r'\$')
        .replaceAll('`', r'\`');
    return '"$escaped"';
  }

  /// Backward-compatible wrapper throwing [ArgumentError] on unrepresentable paths.
  static String formatExecLine(String executablePath) {
    final formatted = tryFormatExecLine(executablePath);
    if (formatted == null) {
      throw ArgumentError.value(
        executablePath,
        'executablePath',
        'Unrepresentable desktop entry Exec path',
      );
    }
    return formatted;
  }

  /// Extracts the executable path from an `Exec=` line, unquoting and
  /// unescaping `%%` back to `%`.
  static String? extractExecPath(String desktopContent) {
    for (final rawLine in desktopContent.split('\n')) {
      final line = rawLine.trim();
      if (!line.startsWith('Exec=')) continue;
      final value = line.substring(5).trim();
      if (value.isEmpty) return null;
      String rawExec;
      if (value.startsWith('"')) {
        final buf = StringBuffer();
        var closed = false;
        for (var i = 1; i < value.length; i++) {
          final ch = value[i];
          if (ch == r'\' && i + 1 < value.length) {
            buf.write(value[++i]);
          } else if (ch == '"') {
            closed = true;
            break;
          } else {
            buf.write(ch);
          }
        }
        if (!closed) return null;
        rawExec = buf.toString();
      } else {
        rawExec = value.split(RegExp(r'\s+')).first;
      }
      return rawExec.replaceAll('%%', '%');
    }
    return null;
  }

  static bool _isOwnedEntryContent(String content) {
    if (content.contains(managedMarker)) return true;
    // Allow clean migration/removal of Pulse X beta.1 entries generated
    // prior to adding X-PulseX-Managed=true.
    return content.contains('Name=Pulse X\n') &&
        content.contains(
          'Comment=System Control Module — local hardware and AI monitor\n',
        );
  }

  Future<bool> _isExistingFileOwned(File file) async {
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return true;
    if (type != FileSystemEntityType.file) return false;
    try {
      final content = await file.readAsString();
      return _isOwnedEntryContent(content);
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<bool> isEnabled({bool verifyExecutableExists = false}) async {
    if (!isSupported) return false;
    final String path;
    try {
      path = resolveDesktopFilePath();
    } on FileSystemException {
      return false;
    }
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type != FileSystemEntityType.file) return false;
    try {
      final content = await File(path).readAsString();
      if (!_isOwnedEntryContent(content)) return false;
      if (content.contains('Hidden=true') ||
          content.contains('X-GNOME-Autostart-enabled=false')) {
        return false;
      }
      if (verifyExecutableExists) {
        final execPath = extractExecPath(content);
        if (execPath == null || !await File(execPath).exists()) {
          return false;
        }
      }
      return true;
    } on FileSystemException {
      return false;
    }
  }

  @override
  Future<bool> setEnabled(bool enabled) async {
    if (!isSupported) return false;
    final String path;
    try {
      path = resolveDesktopFilePath();
    } on FileSystemException {
      return false;
    }
    final file = File(path);
    try {
      if (!enabled) {
        final type = FileSystemEntity.typeSync(path, followLinks: false);
        if (type == FileSystemEntityType.notFound) return true;
        if (type != FileSystemEntityType.file) return false;
        if (!await _isExistingFileOwned(file)) {
          return false;
        }
        await file.delete();
        return true;
      }

      if (!await _isExistingFileOwned(file)) {
        return false;
      }

      final execPath = resolveExecutablePath();
      final formattedExec = tryFormatExecLine(execPath);
      if (formattedExec == null) {
        return false;
      }

      final content =
          '''[Desktop Entry]
Type=Application
Version=1.0
Name=Pulse X
Comment=System Control Module — local hardware and AI monitor
Exec=$formattedExec
Terminal=false
Categories=System;Monitor;
X-GNOME-Autostart-enabled=true
$managedMarker
''';
      await writeTextFileAtomicallyExclusive(
        targetPath: path,
        content: content,
        restrictDirPermissions: false,
        restrictFilePermissions: true,
      );
      return true;
    } on FileSystemException {
      return false;
    }
  }
}

/// Explicit unsupported autostart adapter for platforms pending implementation.
class UnsupportedAutostartAdapter implements AutostartAdapter {
  const UnsupportedAutostartAdapter({required this._platformName});

  final String _platformName;

  @override
  bool get isSupported => false;

  @override
  String? get unsupportedReason =>
      'Automatic login startup is not implemented for $_platformName yet';

  @override
  Future<bool> isEnabled({bool verifyExecutableExists = false}) async => false;

  @override
  Future<bool> setEnabled(bool enabled) async => false;
}

/// Factory selecting the appropriate [AutostartAdapter] for the current OS.
AutostartAdapter createDefaultAutostartAdapter() {
  if (Platform.isLinux) {
    return LinuxXdgAutostartAdapter();
  }
  return UnsupportedAutostartAdapter(platformName: Platform.operatingSystem);
}

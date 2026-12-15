import 'dart:io';

/// Platform-independent opt-in launch-at-login adapter.
///
/// Must NEVER enable autostart automatically; only mutates user-level login
/// entries when explicitly requested by the user in Preferences.
abstract interface class AutostartAdapter {
  bool get isSupported;
  String? get unsupportedReason;
  Future<bool> isEnabled();
  Future<bool> setEnabled(bool enabled);
}

/// Linux user-level XDG Autostart implementation (`~/.config/autostart/pulse-x.desktop`).
class LinuxXdgAutostartAdapter implements AutostartAdapter {
  LinuxXdgAutostartAdapter({
    this._desktopFilePathOverride,
    this._executablePathOverride,
  });

  final String? _desktopFilePathOverride;
  final String? _executablePathOverride;

  @override
  bool get isSupported => Platform.isLinux || _desktopFilePathOverride != null;

  @override
  String? get unsupportedReason =>
      isSupported ? null : 'XDG Autostart is Linux-only';

  String resolveDesktopFilePath() {
    if (_desktopFilePathOverride != null) return _desktopFilePathOverride;
    final env = Platform.environment;
    final xdg = env['XDG_CONFIG_HOME'];
    final configBase = (xdg != null && xdg.trim().isNotEmpty)
        ? xdg.trim()
        : '${env['HOME'] ?? '.'}/.config';
    return '$configBase/autostart/pulse-x.desktop';
  }

  String resolveExecutablePath() {
    return _executablePathOverride ?? Platform.resolvedExecutable;
  }

  /// Escapes an executable path per the Freedesktop Desktop Entry specification
  /// so paths containing spaces, quotes, or backslashes launch reliably.
  static String formatExecLine(String executablePath) {
    final needsQuoting = RegExp(r'[\s"\\$`]').hasMatch(executablePath);
    if (!needsQuoting) return executablePath;
    final escaped = executablePath
        .replaceAll(r'\', r'\\')
        .replaceAll('"', r'\"')
        .replaceAll(r'$', r'\$')
        .replaceAll('`', r'\`');
    return '"$escaped"';
  }

  /// Extracts the executable path from an `Exec=` line, unquoting if quoted.
  static String? extractExecPath(String desktopContent) {
    for (final rawLine in desktopContent.split('\n')) {
      final line = rawLine.trim();
      if (!line.startsWith('Exec=')) continue;
      final value = line.substring(5).trim();
      if (value.isEmpty) return null;
      if (value.startsWith('"')) {
        final buf = StringBuffer();
        for (var i = 1; i < value.length; i++) {
          final ch = value[i];
          if (ch == r'\' && i + 1 < value.length) {
            buf.write(value[++i]);
          } else if (ch == '"') {
            break;
          } else {
            buf.write(ch);
          }
        }
        return buf.toString();
      }
      return value.split(RegExp(r'\s+')).first;
    }
    return null;
  }

  @override
  Future<bool> isEnabled({bool verifyExecutableExists = false}) async {
    if (!isSupported) return false;
    final file = File(resolveDesktopFilePath());
    if (!await file.exists()) return false;
    try {
      final content = await file.readAsString();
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
    final file = File(resolveDesktopFilePath());
    try {
      if (!enabled) {
        if (await file.exists()) {
          await file.delete();
        }
        return true;
      }

      await file.parent.create(recursive: true);
      final execPath = resolveExecutablePath();
      final formattedExec = formatExecLine(execPath);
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
''';
      // Atomic write via sibling temp file + rename
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(content, flush: true);
      await tmp.rename(file.path);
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
  Future<bool> isEnabled() async => false;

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

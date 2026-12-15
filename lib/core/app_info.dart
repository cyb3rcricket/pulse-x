/// Single authoritative application version and metadata source.
///
/// Referenced by full/compact footers, the About preferences panel, and
/// diagnostics so version strings never drift across files.
class AppInfo {
  const AppInfo._();

  static const String appName = 'Pulse X';
  static const String subtitle = 'System Control Module';
  static const String packageName = 'pulse_x';
  static const String version = '1.0.0-beta.1';
  static const String displayVersion = 'v$version';
  static const String licenseSummary =
      'MIT License (see LICENSE and THIRD-PARTY-NOTICES.md)';
  static const String projectSummary =
      'Standalone local-only Flutter/Dart desktop hardware and AI monitor with an original early-2000s techno-industrial Reactor Green aesthetic.';
  static const String monitoringLimitations =
      'Read-only local telemetry only. No elevated privileges, no external telemetry, no secret scraping. '
      'On GNOME Wayland, absolute window positioning, always-on-top, and system tray icons are restricted by the compositor and reported as unsupported.';
}

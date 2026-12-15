/// Startup/active presentation mode.
enum AppWindowMode { full, compact }

/// Validated, schema-versioned, non-sensitive user preferences.
///
/// Never stores credentials, machine identifiers, IP addresses, or private
/// service data.
class AppSettings {
  const AppSettings({
    this.schemaVersion = currentSchemaVersion,
    // Appearance
    this.startInCompactMode = false,
    this.uiScale = 1.0,
    this.glowIntensity = 0.85,
    this.showHistoryGraphs = true,
    this.enableAnimations = false,
    this.useCustomWindowChrome = true,
    // Compact mode visible modules
    this.compactShowCpu = true,
    this.compactShowRam = true,
    this.compactShowGpu = true,
    this.compactShowTemp = true,
    this.compactShowNetwork = true,
    this.compactShowNeural = true,
    this.compactShowUptime = true,
    // Monitoring
    this.coreIntervalSec = 1,
    this.gpuIntervalSec = 2,
    this.tempIntervalSec = 5,
    this.storageIntervalSec = 10,
    this.serviceIntervalSec = 10,
    this.historyDurationSec = 60,
    this.preferredGpuId,
    this.preferredNetworkInterface,
    this.selectedStorageMounts = const <String>[],
    this.includeEfiPartitions = false,
    // Integrations
    this.enableOllama = true,
    this.enableHermes = true,
    this.enableTailscale = true,
    this.showExtendedModelDetails = false,
    // Desktop
    this.rememberWindowSize = true,
    this.savedFullWidth = 1080,
    this.savedFullHeight = 790,
    this.savedCompactWidth = 1060,
    this.savedCompactHeight = 248,
    this.rememberWindowPosition = false,
    this.savedWindowX,
    this.savedWindowY,
    this.alwaysOnTop = false,
    this.launchAtLogin = false,
    this.minimizeToTray = false,
  });

  static const int currentSchemaVersion = 1;

  static const AppSettings defaults = AppSettings();

  final int schemaVersion;

  // Appearance
  final bool startInCompactMode;
  final double uiScale;
  final double glowIntensity;
  final bool showHistoryGraphs;
  final bool enableAnimations;
  final bool useCustomWindowChrome;

  // Compact mode metrics
  final bool compactShowCpu;
  final bool compactShowRam;
  final bool compactShowGpu;
  final bool compactShowTemp;
  final bool compactShowNetwork;
  final bool compactShowNeural;
  final bool compactShowUptime;

  // Monitoring
  final int coreIntervalSec;
  final int gpuIntervalSec;
  final int tempIntervalSec;
  final int storageIntervalSec;
  final int serviceIntervalSec;
  final int historyDurationSec;
  final String? preferredGpuId;
  final String? preferredNetworkInterface;
  final List<String> selectedStorageMounts;
  final bool includeEfiPartitions;

  // Integrations
  final bool enableOllama;
  final bool enableHermes;
  final bool enableTailscale;
  final bool showExtendedModelDetails;

  // Desktop
  final bool rememberWindowSize;
  final double savedFullWidth;
  final double savedFullHeight;
  final double savedCompactWidth;
  final double savedCompactHeight;
  final bool rememberWindowPosition;
  final double? savedWindowX;
  final double? savedWindowY;
  final bool alwaysOnTop;
  final bool launchAtLogin;
  final bool minimizeToTray;

  /// Number of rolling history samples derived from [historyDurationSec] and
  /// [coreIntervalSec], safely bounded between 15 and 300.
  int get historySampleCount =>
      (historyDurationSec / coreIntervalSec).round().clamp(15, 300);

  /// Returns a validated copy with all numeric values clamped to safe ranges.
  AppSettings validated() {
    return AppSettings(
      schemaVersion: currentSchemaVersion,
      startInCompactMode: startInCompactMode,
      uiScale: uiScale.isFinite ? uiScale.clamp(0.85, 1.50) : 1.0,
      glowIntensity: glowIntensity.isFinite
          ? glowIntensity.clamp(0.0, 1.0)
          : 0.85,
      showHistoryGraphs: showHistoryGraphs,
      enableAnimations: enableAnimations,
      useCustomWindowChrome: useCustomWindowChrome,
      compactShowCpu: compactShowCpu,
      compactShowRam: compactShowRam,
      compactShowGpu: compactShowGpu,
      compactShowTemp: compactShowTemp,
      compactShowNetwork: compactShowNetwork,
      compactShowNeural: compactShowNeural,
      compactShowUptime: compactShowUptime,
      coreIntervalSec: coreIntervalSec.clamp(1, 30),
      gpuIntervalSec: gpuIntervalSec.clamp(1, 30),
      tempIntervalSec: tempIntervalSec.clamp(1, 60),
      storageIntervalSec: storageIntervalSec.clamp(5, 120),
      serviceIntervalSec: serviceIntervalSec.clamp(5, 120),
      historyDurationSec: historyDurationSec.clamp(15, 300),
      preferredGpuId: _cleanOptionalString(preferredGpuId),
      preferredNetworkInterface: _cleanOptionalString(
        preferredNetworkInterface,
      ),
      selectedStorageMounts: List<String>.unmodifiable(
        selectedStorageMounts
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toSet(),
      ),
      includeEfiPartitions: includeEfiPartitions,
      enableOllama: enableOllama,
      enableHermes: enableHermes,
      enableTailscale: enableTailscale,
      showExtendedModelDetails: showExtendedModelDetails,
      rememberWindowSize: rememberWindowSize,
      savedFullWidth: savedFullWidth.isFinite
          ? savedFullWidth.clamp(640.0, 3840.0)
          : 1080,
      savedFullHeight: savedFullHeight.isFinite
          ? savedFullHeight.clamp(520.0, 2160.0)
          : 790,
      savedCompactWidth: savedCompactWidth.isFinite
          ? savedCompactWidth.clamp(540.0, 2560.0)
          : 980,
      savedCompactHeight: savedCompactHeight.isFinite
          ? savedCompactHeight.clamp(180.0, 520.0)
          : 250,
      rememberWindowPosition: rememberWindowPosition,
      savedWindowX: (savedWindowX != null && savedWindowX!.isFinite)
          ? savedWindowX
          : null,
      savedWindowY: (savedWindowY != null && savedWindowY!.isFinite)
          ? savedWindowY
          : null,
      alwaysOnTop: alwaysOnTop,
      launchAtLogin: launchAtLogin,
      minimizeToTray: minimizeToTray,
    );
  }

  /// Restores only Appearance & Compact-visibility preferences to defaults.
  AppSettings resetAppearance() {
    return copyWith(
      startInCompactMode: defaults.startInCompactMode,
      uiScale: defaults.uiScale,
      glowIntensity: defaults.glowIntensity,
      showHistoryGraphs: defaults.showHistoryGraphs,
      enableAnimations: defaults.enableAnimations,
      useCustomWindowChrome: defaults.useCustomWindowChrome,
      compactShowCpu: defaults.compactShowCpu,
      compactShowRam: defaults.compactShowRam,
      compactShowGpu: defaults.compactShowGpu,
      compactShowTemp: defaults.compactShowTemp,
      compactShowNetwork: defaults.compactShowNetwork,
      compactShowNeural: defaults.compactShowNeural,
      compactShowUptime: defaults.compactShowUptime,
    );
  }

  AppSettings copyWith({
    bool? startInCompactMode,
    double? uiScale,
    double? glowIntensity,
    bool? showHistoryGraphs,
    bool? enableAnimations,
    bool? useCustomWindowChrome,
    bool? compactShowCpu,
    bool? compactShowRam,
    bool? compactShowGpu,
    bool? compactShowTemp,
    bool? compactShowNetwork,
    bool? compactShowNeural,
    bool? compactShowUptime,
    int? coreIntervalSec,
    int? gpuIntervalSec,
    int? tempIntervalSec,
    int? storageIntervalSec,
    int? serviceIntervalSec,
    int? historyDurationSec,
    String? preferredGpuId,
    bool clearPreferredGpu = false,
    String? preferredNetworkInterface,
    bool clearPreferredNetwork = false,
    List<String>? selectedStorageMounts,
    bool? includeEfiPartitions,
    bool? enableOllama,
    bool? enableHermes,
    bool? enableTailscale,
    bool? showExtendedModelDetails,
    bool? rememberWindowSize,
    double? savedFullWidth,
    double? savedFullHeight,
    double? savedCompactWidth,
    double? savedCompactHeight,
    bool? rememberWindowPosition,
    double? savedWindowX,
    double? savedWindowY,
    bool? alwaysOnTop,
    bool? launchAtLogin,
    bool? minimizeToTray,
  }) {
    return AppSettings(
      schemaVersion: currentSchemaVersion,
      startInCompactMode: startInCompactMode ?? this.startInCompactMode,
      uiScale: uiScale ?? this.uiScale,
      glowIntensity: glowIntensity ?? this.glowIntensity,
      showHistoryGraphs: showHistoryGraphs ?? this.showHistoryGraphs,
      enableAnimations: enableAnimations ?? this.enableAnimations,
      useCustomWindowChrome:
          useCustomWindowChrome ?? this.useCustomWindowChrome,
      compactShowCpu: compactShowCpu ?? this.compactShowCpu,
      compactShowRam: compactShowRam ?? this.compactShowRam,
      compactShowGpu: compactShowGpu ?? this.compactShowGpu,
      compactShowTemp: compactShowTemp ?? this.compactShowTemp,
      compactShowNetwork: compactShowNetwork ?? this.compactShowNetwork,
      compactShowNeural: compactShowNeural ?? this.compactShowNeural,
      compactShowUptime: compactShowUptime ?? this.compactShowUptime,
      coreIntervalSec: coreIntervalSec ?? this.coreIntervalSec,
      gpuIntervalSec: gpuIntervalSec ?? this.gpuIntervalSec,
      tempIntervalSec: tempIntervalSec ?? this.tempIntervalSec,
      storageIntervalSec: storageIntervalSec ?? this.storageIntervalSec,
      serviceIntervalSec: serviceIntervalSec ?? this.serviceIntervalSec,
      historyDurationSec: historyDurationSec ?? this.historyDurationSec,
      preferredGpuId: clearPreferredGpu
          ? null
          : (preferredGpuId ?? this.preferredGpuId),
      preferredNetworkInterface: clearPreferredNetwork
          ? null
          : (preferredNetworkInterface ?? this.preferredNetworkInterface),
      selectedStorageMounts:
          selectedStorageMounts ?? this.selectedStorageMounts,
      includeEfiPartitions: includeEfiPartitions ?? this.includeEfiPartitions,
      enableOllama: enableOllama ?? this.enableOllama,
      enableHermes: enableHermes ?? this.enableHermes,
      enableTailscale: enableTailscale ?? this.enableTailscale,
      showExtendedModelDetails:
          showExtendedModelDetails ?? this.showExtendedModelDetails,
      rememberWindowSize: rememberWindowSize ?? this.rememberWindowSize,
      savedFullWidth: savedFullWidth ?? this.savedFullWidth,
      savedFullHeight: savedFullHeight ?? this.savedFullHeight,
      savedCompactWidth: savedCompactWidth ?? this.savedCompactWidth,
      savedCompactHeight: savedCompactHeight ?? this.savedCompactHeight,
      rememberWindowPosition:
          rememberWindowPosition ?? this.rememberWindowPosition,
      savedWindowX: savedWindowX ?? this.savedWindowX,
      savedWindowY: savedWindowY ?? this.savedWindowY,
      alwaysOnTop: alwaysOnTop ?? this.alwaysOnTop,
      launchAtLogin: launchAtLogin ?? this.launchAtLogin,
      minimizeToTray: minimizeToTray ?? this.minimizeToTray,
    ).validated();
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'schemaVersion': currentSchemaVersion,
      'startInCompactMode': startInCompactMode,
      'uiScale': uiScale,
      'glowIntensity': glowIntensity,
      'showHistoryGraphs': showHistoryGraphs,
      'enableAnimations': enableAnimations,
      'useCustomWindowChrome': useCustomWindowChrome,
      'compactShowCpu': compactShowCpu,
      'compactShowRam': compactShowRam,
      'compactShowGpu': compactShowGpu,
      'compactShowTemp': compactShowTemp,
      'compactShowNetwork': compactShowNetwork,
      'compactShowNeural': compactShowNeural,
      'compactShowUptime': compactShowUptime,
      'coreIntervalSec': coreIntervalSec,
      'gpuIntervalSec': gpuIntervalSec,
      'tempIntervalSec': tempIntervalSec,
      'storageIntervalSec': storageIntervalSec,
      'serviceIntervalSec': serviceIntervalSec,
      'historyDurationSec': historyDurationSec,
      'preferredGpuId': preferredGpuId,
      'preferredNetworkInterface': preferredNetworkInterface,
      'selectedStorageMounts': selectedStorageMounts,
      'includeEfiPartitions': includeEfiPartitions,
      'enableOllama': enableOllama,
      'enableHermes': enableHermes,
      'enableTailscale': enableTailscale,
      'showExtendedModelDetails': showExtendedModelDetails,
      'rememberWindowSize': rememberWindowSize,
      'savedFullWidth': savedFullWidth,
      'savedFullHeight': savedFullHeight,
      'savedCompactWidth': savedCompactWidth,
      'savedCompactHeight': savedCompactHeight,
      'rememberWindowPosition': rememberWindowPosition,
      'savedWindowX': savedWindowX,
      'savedWindowY': savedWindowY,
      'alwaysOnTop': alwaysOnTop,
      'launchAtLogin': launchAtLogin,
      'minimizeToTray': minimizeToTray,
    };
  }

  /// Parses JSON map with schema validation and fail-closed privacy semantics
  /// for optional integration toggles.
  ///
  /// When an existing settings document has an invalid/missing `schemaVersion`
  /// or malformed/missing `enableOllama`, `enableHermes`, or `enableTailscale`
  /// fields, affected integration toggles fail closed (`false`) and
  /// [AppSettingsParseResult.recoveredFromCorruption] is reported as `true`.
  static AppSettingsParseResult parseJson(Map<String, dynamic> json) {
    final rawVersion = json['schemaVersion'];
    final schemaValid = rawVersion is int && rawVersion >= 1;
    final malformedIntegrations = <String>[];

    bool parseIntegrationToggle(String key) {
      if (!schemaValid) {
        malformedIntegrations.add(key);
        return false;
      }
      if (!json.containsKey(key)) {
        malformedIntegrations.add(key);
        return false;
      }
      final raw = json[key];
      if (raw is bool) {
        return raw;
      }
      malformedIntegrations.add(key);
      return false;
    }

    final enableOllama = parseIntegrationToggle('enableOllama');
    final enableHermes = parseIntegrationToggle('enableHermes');
    final enableTailscale = parseIntegrationToggle('enableTailscale');

    final settings = AppSettings(
      schemaVersion: currentSchemaVersion,
      startInCompactMode:
          _asBool(json['startInCompactMode']) ?? defaults.startInCompactMode,
      uiScale: _asDouble(json['uiScale']) ?? defaults.uiScale,
      glowIntensity: _asDouble(json['glowIntensity']) ?? defaults.glowIntensity,
      showHistoryGraphs:
          _asBool(json['showHistoryGraphs']) ?? defaults.showHistoryGraphs,
      enableAnimations:
          _asBool(json['enableAnimations']) ?? defaults.enableAnimations,
      useCustomWindowChrome:
          _asBool(json['useCustomWindowChrome']) ??
          defaults.useCustomWindowChrome,
      compactShowCpu:
          _asBool(json['compactShowCpu']) ?? defaults.compactShowCpu,
      compactShowRam:
          _asBool(json['compactShowRam']) ?? defaults.compactShowRam,
      compactShowGpu:
          _asBool(json['compactShowGpu']) ?? defaults.compactShowGpu,
      compactShowTemp:
          _asBool(json['compactShowTemp']) ?? defaults.compactShowTemp,
      compactShowNetwork:
          _asBool(json['compactShowNetwork']) ?? defaults.compactShowNetwork,
      compactShowNeural:
          _asBool(json['compactShowNeural']) ?? defaults.compactShowNeural,
      compactShowUptime:
          _asBool(json['compactShowUptime']) ?? defaults.compactShowUptime,
      coreIntervalSec:
          _asInt(json['coreIntervalSec']) ?? defaults.coreIntervalSec,
      gpuIntervalSec: _asInt(json['gpuIntervalSec']) ?? defaults.gpuIntervalSec,
      tempIntervalSec:
          _asInt(json['tempIntervalSec']) ?? defaults.tempIntervalSec,
      storageIntervalSec:
          _asInt(json['storageIntervalSec']) ?? defaults.storageIntervalSec,
      serviceIntervalSec:
          _asInt(json['serviceIntervalSec']) ?? defaults.serviceIntervalSec,
      historyDurationSec:
          _asInt(json['historyDurationSec']) ?? defaults.historyDurationSec,
      preferredGpuId: _asString(json['preferredGpuId']),
      preferredNetworkInterface: _asString(json['preferredNetworkInterface']),
      selectedStorageMounts: _asStringList(json['selectedStorageMounts']),
      includeEfiPartitions:
          _asBool(json['includeEfiPartitions']) ??
          defaults.includeEfiPartitions,
      enableOllama: enableOllama,
      enableHermes: enableHermes,
      enableTailscale: enableTailscale,
      showExtendedModelDetails:
          _asBool(json['showExtendedModelDetails']) ??
          defaults.showExtendedModelDetails,
      rememberWindowSize:
          _asBool(json['rememberWindowSize']) ?? defaults.rememberWindowSize,
      savedFullWidth:
          _asDouble(json['savedFullWidth']) ?? defaults.savedFullWidth,
      savedFullHeight:
          _asDouble(json['savedFullHeight']) ?? defaults.savedFullHeight,
      savedCompactWidth:
          _asDouble(json['savedCompactWidth']) ?? defaults.savedCompactWidth,
      savedCompactHeight:
          _asDouble(json['savedCompactHeight']) ?? defaults.savedCompactHeight,
      rememberWindowPosition:
          _asBool(json['rememberWindowPosition']) ??
          defaults.rememberWindowPosition,
      savedWindowX: _asDouble(json['savedWindowX']),
      savedWindowY: _asDouble(json['savedWindowY']),
      alwaysOnTop: _asBool(json['alwaysOnTop']) ?? defaults.alwaysOnTop,
      launchAtLogin: _asBool(json['launchAtLogin']) ?? defaults.launchAtLogin,
      minimizeToTray:
          _asBool(json['minimizeToTray']) ?? defaults.minimizeToTray,
    ).validated();

    final recovered = !schemaValid || malformedIntegrations.isNotEmpty;
    final diagnostic = !schemaValid
        ? 'Invalid or missing settings schemaVersion; disabled optional integrations safely'
        : malformedIntegrations.isNotEmpty
        ? 'Malformed integration preferences (${malformedIntegrations.join(', ')}); disabled affected integrations safely'
        : null;

    return AppSettingsParseResult(
      settings: settings,
      recoveredFromCorruption: recovered,
      diagnostic: diagnostic,
    );
  }

  /// Parses JSON map with strict type/range validation and fail-closed
  /// integration toggles.
  static AppSettings fromJson(Map<String, dynamic> json) =>
      parseJson(json).settings;

  static String? _cleanOptionalString(String? value) {
    if (value == null) return null;
    final t = value.trim();
    return t.isEmpty ? null : t;
  }

  static bool? _asBool(Object? v) => v is bool ? v : null;
  static int? _asInt(Object? v) => v is int ? v : (v is num ? v.round() : null);
  static double? _asDouble(Object? v) =>
      v is num && v.isFinite ? v.toDouble() : null;
  static String? _asString(Object? v) =>
      v is String && v.trim().isNotEmpty ? v.trim() : null;
  static List<String> _asStringList(Object? v) {
    if (v is! List<dynamic>) return const <String>[];
    return v
        .whereType<String>()
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }
}

/// Structured result from [AppSettings.parseJson], flagging fail-closed
/// recovery when schema version or integration fields are malformed.
class AppSettingsParseResult {
  const AppSettingsParseResult({
    required this.settings,
    this.recoveredFromCorruption = false,
    this.diagnostic,
  });

  final AppSettings settings;
  final bool recoveredFromCorruption;
  final String? diagnostic;
}

import 'package:material_ui/material_ui.dart';

/// Centralized Reactor Green design tokens per `docs/DESIGN-SYSTEM.md`.
///
/// All custom painters and widgets should reference these tokens rather than
/// scattering hardcoded colors.
class ReactorGreenPalette {
  const ReactorGreenPalette._();

  // Metallic chassis & bevels
  static const Color chassisDark = Color(0xFF1A1F1B);
  static const Color chassis = Color(0xFF343A34);
  static const Color chassisMid = Color(0xFF475047);
  static const Color metalHighlight = Color(0xFF8C9688);
  static const Color metalSpecular = Color(0xFFB5C0B0);
  static const Color metalShadow = Color(0xFF121812);
  static const Color metalDeepShadow = Color(0xFF080C08);

  // Recessed displays & instrumentation
  static const Color display = Color(0xFF070D04);
  static const Color displayDeep = Color(0xFF040802);
  static const Color displayTint = Color(0xFF0D1908);
  static const Color inactive = Color(0xFF25331B);
  static const Color grid = Color(0xFF263E17);

  // Phosphor illumination
  static const Color reactorCoreWhite = Color(0xFFE9FFC4);
  static const Color reactor = Color(0xFFB4FF35);
  static const Color reactorSecondary = Color(0xFF86D918);
  static const Color reactorDeep = Color(0xFF3E7A0A);

  // Typography & semantic states
  static const Color text = Color(0xFFC3E6A0);
  static const Color textBright = Color(0xFFE6F5D8);
  static const Color muted = Color(0xFF849D71);
  static const Color warning = Color(0xFFFFB547);
  static const Color critical = Color(0xFFFF4545);
  static const Color neutralLed = Color(0xFF687568);

  static const LinearGradient metallicPanelHeader = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[
      Color(0xFF8E988A),
      Color(0xFF667064),
      Color(0xFF475046),
      Color(0xFF2D342C),
    ],
    stops: <double>[0.0, 0.35, 0.72, 1.0],
  );

  static const LinearGradient metallicChassis = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[
      Color(0xFF4A534A),
      Color(0xFF2C322C),
      Color(0xFF3A413A),
      Color(0xFF1D221D),
    ],
    stops: <double>[0.0, 0.35, 0.68, 1.0],
  );

  static const LinearGradient displaySurface = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[Color(0xFF050A03), Color(0xFF081105), Color(0xFF060C04)],
  );
}

/// Shared typography helpers for Reactor Green instrumentation.
class ReactorGreenTypography {
  const ReactorGreenTypography._();

  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static const TextStyle panelTitle = TextStyle(
    color: Color(0xFF0E140E),
    fontSize: 12.5,
    fontWeight: FontWeight.w900,
    letterSpacing: 1.3,
    shadows: <Shadow>[
      Shadow(color: Color(0x99B5C0B0), offset: Offset(0, 1), blurRadius: 0),
    ],
  );

  static const TextStyle metricLabel = TextStyle(
    color: ReactorGreenPalette.text,
    fontSize: 11.5,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.7,
  );

  static const TextStyle metricValue = TextStyle(
    color: ReactorGreenPalette.reactor,
    fontSize: 19.5,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.4,
    fontFeatures: tabular,
    shadows: <Shadow>[Shadow(color: Color(0x9986D918), blurRadius: 9)],
  );

  static const TextStyle metricValueCompact = TextStyle(
    color: ReactorGreenPalette.reactor,
    fontSize: 13.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.3,
    fontFeatures: tabular,
  );

  static const TextStyle mutedNote = TextStyle(
    color: ReactorGreenPalette.muted,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.3,
  );

  static const TextStyle axisLabel = TextStyle(
    color: ReactorGreenPalette.text,
    fontSize: 9.5,
    height: 1.0,
    fontWeight: FontWeight.w600,
    fontFeatures: tabular,
  );
}

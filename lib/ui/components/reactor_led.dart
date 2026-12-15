import 'package:material_ui/material_ui.dart';

import '../../core/models/metric_status.dart';
import '../../core/models/service_models.dart';
import '../theme/reactor_green_theme.dart';

/// Illuminated hardware-style LED status jewel inside a metallic bezel.
///
/// Always pair with visible status text for accessibility.
class ReactorLed extends StatelessWidget {
  const ReactorLed({super.key, required this.status, this.size = 16})
    : _serviceState = null,
      _isStale = false;

  /// Service-specific jewel mapping per `docs/DESIGN-SYSTEM.md`:
  /// - Green: running / connected
  /// - Amber: stopped / disconnected / unknown / stale
  /// - Red: confirmed adapter error
  /// - Gray: not installed / inactive / unavailable
  const ReactorLed.service({
    super.key,
    required ServiceState state,
    this.size = 16,
    this._isStale = false,
  }) : status = MetricStatus.unavailable,
       _serviceState = state;

  final MetricStatus status;
  final ServiceState? _serviceState;
  final bool _isStale;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (Color core, Color mid, Color edge, bool lit) = _serviceState != null
        ? _colorsForService(_serviceState, isStale: _isStale)
        : _colorsForMetric(status);

    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _ReactorLedPainter(
            core: core,
            mid: mid,
            edge: edge,
            lit: lit,
          ),
        ),
      ),
    );
  }

  static (Color, Color, Color, bool) _colorsForMetric(MetricStatus s) {
    return switch (s) {
      MetricStatus.valid => (
        ReactorGreenPalette.reactorCoreWhite,
        ReactorGreenPalette.reactor,
        ReactorGreenPalette.reactorDeep,
        true,
      ),
      MetricStatus.warmingUp || MetricStatus.stale => (
        const Color(0xFFFFECC2),
        ReactorGreenPalette.warning,
        const Color(0xFF7A4B00),
        true,
      ),
      MetricStatus.error => (
        const Color(0xFFFFD0D0),
        ReactorGreenPalette.critical,
        const Color(0xFF6B0F0F),
        true,
      ),
      MetricStatus.unavailable || MetricStatus.unsupported => (
        const Color(0xFF8B998B),
        ReactorGreenPalette.neutralLed,
        const Color(0xFF232B23),
        false,
      ),
    };
  }

  static (Color, Color, Color, bool) _colorsForService(
    ServiceState s, {
    required bool isStale,
  }) {
    if (isStale) {
      return (
        const Color(0xFFFFECC2),
        ReactorGreenPalette.warning,
        const Color(0xFF7A4B00),
        true,
      );
    }
    return switch (s) {
      ServiceState.running || ServiceState.connected => (
        ReactorGreenPalette.reactorCoreWhite,
        ReactorGreenPalette.reactor,
        ReactorGreenPalette.reactorDeep,
        true,
      ),
      ServiceState.stopped ||
      ServiceState.disconnected ||
      ServiceState.unknown => (
        const Color(0xFFFFECC2),
        ReactorGreenPalette.warning,
        const Color(0xFF7A4B00),
        true,
      ),
      ServiceState.error => (
        const Color(0xFFFFD0D0),
        ReactorGreenPalette.critical,
        const Color(0xFF6B0F0F),
        true,
      ),
      ServiceState.notInstalled ||
      ServiceState.installedInactive ||
      ServiceState.unavailable => (
        const Color(0xFF8B998B),
        ReactorGreenPalette.neutralLed,
        const Color(0xFF232B23),
        false,
      ),
    };
  }
}

class _ReactorLedPainter extends CustomPainter {
  const _ReactorLedPainter({
    required this.core,
    required this.mid,
    required this.edge,
    required this.lit,
  });

  final Color core;
  final Color mid;
  final Color edge;
  final bool lit;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide / 2;

    if (lit) {
      canvas.drawCircle(
        center,
        r * 1.25,
        Paint()
          ..color = mid.withValues(alpha: 0.32)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }

    // Metallic bezel
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            ReactorGreenPalette.metalSpecular,
            ReactorGreenPalette.chassisDark,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: r)),
    );

    // Dark inset ring
    canvas.drawCircle(
      center,
      r * 0.78,
      Paint()..color = ReactorGreenPalette.metalDeepShadow,
    );

    // Glass jewel dome
    final jewelR = r * 0.68;
    canvas.drawCircle(
      center,
      jewelR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.25, -0.25),
          colors: <Color>[core, mid, edge],
          stops: const <double>[0.0, 0.45, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: jewelR)),
    );
  }

  @override
  bool shouldRepaint(covariant _ReactorLedPainter oldDelegate) {
    return oldDelegate.core != core ||
        oldDelegate.mid != mid ||
        oldDelegate.edge != edge ||
        oldDelegate.lit != lit;
  }
}

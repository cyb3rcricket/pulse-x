import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/reactor_green_theme.dart';

/// Original illuminated circular reactor-core emblem inside a 4-brace
/// sculpted gunmetal bezel.
///
/// Decorative status-neutral brand emblem; not a false activity indicator.
class ReactorEmblem extends StatelessWidget {
  const ReactorEmblem({super.key, this.size = 76});

  final double size;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Semantics(
        label: 'Pulse X reactor emblem',
        image: true,
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(painter: const _ReactorEmblemPainter()),
        ),
      ),
    );
  }
}

class _ReactorEmblemPainter extends CustomPainter {
  const _ReactorEmblemPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;

    // Subtle outer radioactive halo
    final outerGlow = Paint()
      ..shader = RadialGradient(
        colors: <Color>[
          ReactorGreenPalette.reactor.withValues(alpha: 0.35),
          ReactorGreenPalette.reactorSecondary.withValues(alpha: 0.10),
          Colors.transparent,
        ],
        stops: const <double>[0.55, 0.82, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius * 1.15));
    canvas.drawCircle(center, radius * 1.15, outerGlow);

    // Outer gunmetal ring
    final ringRect = Rect.fromCircle(center: center, radius: radius * 0.94);
    final outerMetal = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          ReactorGreenPalette.metalSpecular,
          ReactorGreenPalette.chassisMid,
          ReactorGreenPalette.chassisDark,
          ReactorGreenPalette.metalShadow,
        ],
        stops: <double>[0.0, 0.32, 0.7, 1.0],
      ).createShader(ringRect);
    canvas.drawCircle(center, radius * 0.94, outerMetal);

    // Outer metallic rim stroke
    canvas.drawCircle(
      center,
      radius * 0.94,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = ReactorGreenPalette.metalHighlight.withValues(alpha: 0.75),
    );

    // Deep recessed core well
    canvas.drawCircle(
      center,
      radius * 0.72,
      Paint()..color = ReactorGreenPalette.metalDeepShadow,
    );

    // Illuminated green reactor chamber
    final chamberRadius = radius * 0.66;
    final chamberPaint = Paint()
      ..shader = RadialGradient(
        colors: const <Color>[
          ReactorGreenPalette.reactorCoreWhite,
          ReactorGreenPalette.reactor,
          ReactorGreenPalette.reactorSecondary,
          Color(0xFF1D4D06),
          Color(0xFF061502),
        ],
        stops: const <double>[0.0, 0.22, 0.48, 0.78, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: chamberRadius));
    canvas.drawCircle(center, chamberRadius, chamberPaint);

    // Three original atomic/orbital energy rings clipped to the chamber
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: chamberRadius)),
    );

    final orbitAngles = <double>[-0.55, 0.55, math.pi / 2];
    for (final angle in orbitAngles) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(angle);
      final orbitRect = Rect.fromCenter(
        center: Offset.zero,
        width: chamberRadius * 1.65,
        height: chamberRadius * 0.62,
      );
      canvas.drawOval(
        orbitRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.075
          ..color = ReactorGreenPalette.reactor.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
      );
      canvas.drawOval(
        orbitRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = radius * 0.032
          ..color = ReactorGreenPalette.reactorCoreWhite.withValues(alpha: 0.9),
      );
      canvas.restore();
    }

    // Bright reactor core flare
    canvas.drawCircle(
      center,
      chamberRadius * 0.24,
      Paint()
        ..shader =
            RadialGradient(
              colors: <Color>[
                Colors.white,
                ReactorGreenPalette.reactorCoreWhite,
                ReactorGreenPalette.reactor.withValues(alpha: 0.0),
              ],
              stops: const <double>[0.0, 0.45, 1.0],
            ).createShader(
              Rect.fromCircle(center: center, radius: chamberRadius * 0.24),
            ),
    );
    canvas.restore();

    // Inner bright green rim around chamber
    canvas.drawCircle(
      center,
      chamberRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = ReactorGreenPalette.reactor.withValues(alpha: 0.85),
    );

    // Four diagonal metallic clamping braces (top-left, top-right, bottom-left, bottom-right)
    final braceAngles = <double>[
      -math.pi * 0.75,
      -math.pi * 0.25,
      math.pi * 0.25,
      math.pi * 0.75,
    ];
    for (final angle in braceAngles) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(angle);

      final braceRect = Rect.fromLTRB(
        radius * 0.56,
        -radius * 0.14,
        radius * 1.02,
        radius * 0.14,
      );
      final bracePath = Path()
        ..moveTo(braceRect.left, braceRect.top + radius * 0.03)
        ..lineTo(braceRect.right - radius * 0.05, braceRect.top)
        ..lineTo(braceRect.right, braceRect.top + radius * 0.05)
        ..lineTo(braceRect.right, braceRect.bottom - radius * 0.05)
        ..lineTo(braceRect.right - radius * 0.05, braceRect.bottom)
        ..lineTo(braceRect.left, braceRect.bottom - radius * 0.03)
        ..close();

      canvas.drawPath(
        bracePath,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              ReactorGreenPalette.metalSpecular,
              ReactorGreenPalette.chassisMid,
              ReactorGreenPalette.chassisDark,
            ],
          ).createShader(braceRect),
      );
      canvas.drawPath(
        bracePath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = ReactorGreenPalette.metalShadow,
      );

      // Small recessed metallic bolt head on each brace
      canvas.drawCircle(
        Offset(radius * 0.80, 0),
        radius * 0.045,
        Paint()..color = ReactorGreenPalette.metalShadow,
      );
      canvas.drawCircle(
        Offset(radius * 0.795, -radius * 0.008),
        radius * 0.025,
        Paint()..color = ReactorGreenPalette.metalHighlight,
      );

      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

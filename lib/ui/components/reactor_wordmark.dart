import 'package:material_ui/material_ui.dart';

import '../theme/reactor_green_theme.dart';

/// Original futuristic wide geometric `PULSE X` wordmark with luminous
/// radioactive-green gradient and phosphor glow, paired with the
/// `SYSTEM CONTROL MODULE` subtitle.
class ReactorWordmark extends StatelessWidget {
  const ReactorWordmark({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final titleHeight = compact ? 22.0 : 28.0;
    final titleWidth = compact ? 185.0 : 246.0;

    return RepaintBoundary(
      child: Semantics(
        header: true,
        label: 'Pulse X System Control Module',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: titleWidth,
              height: titleHeight,
              child: CustomPaint(painter: const _PulseXWordmarkPainter()),
            ),
            SizedBox(height: compact ? 2 : 4),
            Text(
              'SYSTEM CONTROL MODULE',
              style: TextStyle(
                color: ReactorGreenPalette.textBright.withValues(alpha: 0.88),
                fontSize: compact ? 8.5 : 10.0,
                fontWeight: FontWeight.w700,
                letterSpacing: compact ? 2.2 : 3.3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PulseXWordmarkPainter extends CustomPainter {
  const _PulseXWordmarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height;
    final stroke = h * 0.21;
    final gap = h * 0.25;
    final letterW = (size.width - gap * 5.6) / 6.0;

    final path = Path();
    var x = 0.0;

    path.addPath(_letterP(x, h, letterW, stroke), Offset.zero);
    x += letterW + gap;

    path.addPath(_letterU(x, h, letterW, stroke), Offset.zero);
    x += letterW + gap;

    path.addPath(_letterL(x, h, letterW * 0.92, stroke), Offset.zero);
    x += letterW * 0.92 + gap;

    path.addPath(_letterS(x, h, letterW, stroke), Offset.zero);
    x += letterW + gap;

    path.addPath(_letterE(x, h, letterW, stroke), Offset.zero);
    x += letterW + gap * 1.65;

    path.addPath(_letterX(x, h, letterW * 1.05, stroke), Offset.zero);

    final bounds = Rect.fromLTWH(0, 0, size.width, size.height);

    // Outer phosphor glow
    canvas.drawPath(
      path,
      Paint()
        ..color = ReactorGreenPalette.reactorSecondary.withValues(alpha: 0.48)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );

    // Luminous lime-green vertical gradient fill
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            ReactorGreenPalette.reactorCoreWhite,
            ReactorGreenPalette.reactor,
            ReactorGreenPalette.reactorSecondary,
            Color(0xFF4CA80B),
          ],
          stops: <double>[0.0, 0.35, 0.72, 1.0],
        ).createShader(bounds),
    );

    // Crisp specular edge highlight
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = ReactorGreenPalette.reactorCoreWhite.withValues(alpha: 0.65),
    );
  }

  Path _letterP(double x, double h, double w, double s) {
    final midY = h * 0.56;
    final bevel = s * 0.55;
    final p = Path()
      ..moveTo(x, 0)
      ..lineTo(x + w - bevel, 0)
      ..lineTo(x + w, bevel)
      ..lineTo(x + w, midY - bevel)
      ..lineTo(x + w - bevel, midY)
      ..lineTo(x + s, midY)
      ..lineTo(x + s, h)
      ..lineTo(x, h)
      ..close();
    final hole = Path()..addRect(Rect.fromLTRB(x + s, s, x + w - s, midY - s));
    return Path.combine(PathOperation.difference, p, hole);
  }

  Path _letterU(double x, double h, double w, double s) {
    final bevel = s * 0.6;
    return Path()
      ..moveTo(x, 0)
      ..lineTo(x + s, 0)
      ..lineTo(x + s, h - s)
      ..lineTo(x + w - s, h - s)
      ..lineTo(x + w - s, 0)
      ..lineTo(x + w, 0)
      ..lineTo(x + w, h - bevel)
      ..lineTo(x + w - bevel, h)
      ..lineTo(x + bevel, h)
      ..lineTo(x, h - bevel)
      ..close();
  }

  Path _letterL(double x, double h, double w, double s) {
    return Path()
      ..moveTo(x, 0)
      ..lineTo(x + s, 0)
      ..lineTo(x + s, h - s)
      ..lineTo(x + w, h - s)
      ..lineTo(x + w, h)
      ..lineTo(x, h)
      ..close();
  }

  Path _letterS(double x, double h, double w, double s) {
    final midTop = (h - s) / 2;
    final midBot = midTop + s;
    final bevel = s * 0.5;
    return Path()
      ..moveTo(x + bevel, 0)
      ..lineTo(x + w, 0)
      ..lineTo(x + w, s)
      ..lineTo(x + s, s)
      ..lineTo(x + s, midTop)
      ..lineTo(x + w - bevel, midTop)
      ..lineTo(x + w, midTop + bevel)
      ..lineTo(x + w, h - bevel)
      ..lineTo(x + w - bevel, h)
      ..lineTo(x, h)
      ..lineTo(x, h - s)
      ..lineTo(x + w - s, h - s)
      ..lineTo(x + w - s, midBot)
      ..lineTo(x + bevel, midBot)
      ..lineTo(x, midBot - bevel)
      ..lineTo(x, bevel)
      ..close();
  }

  Path _letterE(double x, double h, double w, double s) {
    final midTop = (h - s) / 2;
    final midBot = midTop + s;
    return Path()
      ..moveTo(x, 0)
      ..lineTo(x + w, 0)
      ..lineTo(x + w, s)
      ..lineTo(x + s, s)
      ..lineTo(x + s, midTop)
      ..lineTo(x + w * 0.86, midTop)
      ..lineTo(x + w * 0.86, midBot)
      ..lineTo(x + s, midBot)
      ..lineTo(x + s, h - s)
      ..lineTo(x + w, h - s)
      ..lineTo(x + w, h)
      ..lineTo(x, h)
      ..close();
  }

  Path _letterX(double x, double h, double w, double s) {
    final diagW = s * 1.25;
    final slash1 = Path()
      ..moveTo(x, 0)
      ..lineTo(x + diagW, 0)
      ..lineTo(x + w, h)
      ..lineTo(x + w - diagW, h)
      ..close();
    final slash2 = Path()
      ..moveTo(x + w - diagW, 0)
      ..lineTo(x + w, 0)
      ..lineTo(x + diagW, h)
      ..lineTo(x, h)
      ..close();
    return Path.combine(PathOperation.union, slash1, slash2);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

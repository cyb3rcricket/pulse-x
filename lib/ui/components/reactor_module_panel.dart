import 'package:material_ui/material_ui.dart';

import '../theme/reactor_green_theme.dart';

/// Beveled gunmetal instrumentation module with a sculpted metallic title
/// plate, triple diagonal green accent stripes (`///`), and a recessed dark
/// black-green display well.
///
/// Designed for reuse in both Full (`1.png`) and Compact (`2.png`) modes.
class ReactorModulePanel extends StatelessWidget {
  const ReactorModulePanel({
    super.key,
    required this.title,
    required this.child,
    this.trailingBadge,
    this.padding = const EdgeInsets.fromLTRB(12, 8, 12, 8),
  });

  final String title;
  final Widget child;
  final Widget? trailingBadge;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '$title panel',
      child: Stack(
        children: <Widget>[
          const Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(painter: _ModuleBezelPainter()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _ModuleTitlePlate(title: title, trailingBadge: trailingBadge),
                Container(
                  decoration: const BoxDecoration(
                    gradient: ReactorGreenPalette.displaySurface,
                    border: Border(
                      top: BorderSide(
                        color: ReactorGreenPalette.metalDeepShadow,
                        width: 1.5,
                      ),
                      left: BorderSide(
                        color: ReactorGreenPalette.metalDeepShadow,
                        width: 1.5,
                      ),
                      right: BorderSide(color: Color(0xFF3E483E), width: 1),
                      bottom: BorderSide(color: Color(0xFF3E483E), width: 1),
                    ),
                  ),
                  child: Padding(padding: padding, child: child),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ModuleTitlePlate extends StatelessWidget {
  const _ModuleTitlePlate({required this.title, this.trailingBadge});

  final String title;
  final Widget? trailingBadge;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: const BoxDecoration(
        gradient: ReactorGreenPalette.metallicPanelHeader,
        border: Border(
          top: BorderSide(color: ReactorGreenPalette.metalSpecular, width: 1),
          bottom: BorderSide(
            color: ReactorGreenPalette.metalDeepShadow,
            width: 1.2,
          ),
        ),
      ),
      child: Row(
        children: <Widget>[
          const RepaintBoundary(
            child: SizedBox(
              width: 24,
              height: 14,
              child: CustomPaint(painter: _TripleStripesPainter()),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ReactorGreenTypography.panelTitle,
            ),
          ),
          if (trailingBadge != null) ...<Widget>[
            const SizedBox(width: 8),
            trailingBadge!,
          ],
        ],
      ),
    );
  }
}

class _TripleStripesPainter extends CustomPainter {
  const _TripleStripesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Dark recessed notch behind the three slanted green stripes
    final notch = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(2),
    );
    canvas.drawRRect(notch, Paint()..color = const Color(0xFF0A1108));

    const stripeCount = 3;
    final slant = size.height * 0.34;
    final stripeW = 3.2;
    final spacing = 2.4;
    final startX = 3.0;

    final glowPaint = Paint()
      ..color = ReactorGreenPalette.reactor.withValues(alpha: 0.30)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    final fillPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          ReactorGreenPalette.reactorCoreWhite,
          ReactorGreenPalette.reactor,
          ReactorGreenPalette.reactorSecondary,
        ],
      ).createShader(Offset.zero & size);

    for (var i = 0; i < stripeCount; i++) {
      final x = startX + i * (stripeW + spacing);
      final path = Path()
        ..moveTo(x + slant, 2)
        ..lineTo(x + slant + stripeW, 2)
        ..lineTo(x + stripeW, size.height - 2)
        ..lineTo(x, size.height - 2)
        ..close();
      canvas.drawPath(path, glowPaint);
      canvas.drawPath(path, fillPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ModuleBezelPainter extends CustomPainter {
  const _ModuleBezelPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const c = 8.0;
    final path = _chamferedRect(Offset.zero & size, c);

    // Outer gunmetal bezel fill
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            ReactorGreenPalette.metalHighlight,
            ReactorGreenPalette.chassisMid,
            ReactorGreenPalette.chassisDark,
            ReactorGreenPalette.metalShadow,
          ],
          stops: <double>[0.0, 0.25, 0.72, 1.0],
        ).createShader(Offset.zero & size),
    );

    // Crisp outer dark border
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = ReactorGreenPalette.metalDeepShadow,
    );

    // Inner specular bevel top-left highlight
    final innerPath = _chamferedRect(
      Rect.fromLTWH(1.5, 1.5, size.width - 3, size.height - 3),
      c - 1,
    );
    canvas.drawPath(
      innerPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            ReactorGreenPalette.metalSpecular,
            Color(0x558C9688),
            ReactorGreenPalette.metalDeepShadow,
          ],
        ).createShader(Offset.zero & size),
    );
  }

  Path _chamferedRect(Rect rect, double c) {
    return Path()
      ..moveTo(rect.left + c, rect.top)
      ..lineTo(rect.right - c, rect.top)
      ..lineTo(rect.right, rect.top + c)
      ..lineTo(rect.right, rect.bottom - c)
      ..lineTo(rect.right - c, rect.bottom)
      ..lineTo(rect.left + c, rect.bottom)
      ..lineTo(rect.left, rect.bottom - c)
      ..lineTo(rect.left, rect.top + c)
      ..close();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

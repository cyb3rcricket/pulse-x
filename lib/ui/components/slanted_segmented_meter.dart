import 'package:material_ui/material_ui.dart';

import '../../core/models/metric_status.dart';
import '../theme/reactor_green_theme.dart';

/// Slanted parallelogram LED segmented utilization meter inside a recessed
/// dark metallic track, modeled after `1.png` and `2.png`.
///
/// Renders unlit/dim segments when [status] is not valid/stale so unavailable
/// or warming-up states are never mistaken for live zero or active readings.
class SlantedSegmentedMeter extends StatelessWidget {
  const SlantedSegmentedMeter({
    super.key,
    required this.percent,
    required this.status,
    this.segmentCount = 18,
    this.height = 18,
    this.semanticsLabel,
  });

  final double? percent;
  final MetricStatus status;
  final int segmentCount;
  final double height;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final activePercent =
        (status == MetricStatus.valid || status == MetricStatus.stale) &&
            percent != null &&
            percent!.isFinite
        ? percent!.clamp(0.0, 100.0)
        : null;

    return RepaintBoundary(
      child: Semantics(
        label: semanticsLabel,
        value: activePercent != null
            ? '${activePercent.toStringAsFixed(1)} percent'
            : status.name,
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _SlantedSegmentedMeterPainter(
              percent: activePercent,
              status: status,
              segmentCount: segmentCount,
            ),
          ),
        ),
      ),
    );
  }
}

class _SlantedSegmentedMeterPainter extends CustomPainter {
  const _SlantedSegmentedMeterPainter({
    required this.percent,
    required this.status,
    required this.segmentCount,
  });

  final double? percent;
  final MetricStatus status;
  final int segmentCount;

  @override
  void paint(Canvas canvas, Size size) {
    final trackRect = Offset.zero & size;
    final trackRRect = RRect.fromRectAndRadius(
      trackRect,
      const Radius.circular(3),
    );

    // Recessed track background
    canvas.drawRRect(
      trackRRect,
      Paint()..color = ReactorGreenPalette.displayDeep,
    );

    // Recessed metallic border
    canvas.drawRRect(
      trackRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            ReactorGreenPalette.metalDeepShadow,
            Color(0xFF455045),
          ],
        ).createShader(trackRect),
    );

    const padX = 5.0;
    const padY = 3.2;
    const gap = 3.0;
    final innerW = size.width - padX * 2;
    final innerH = size.height - padY * 2;
    if (innerW <= 0 || innerH <= 0 || segmentCount <= 0) return;

    final slant = innerH * 0.34;
    final usableW = innerW - slant;
    final segW = (usableW - gap * (segmentCount - 1)) / segmentCount;
    if (segW <= 1.0) return;

    final litCount = percent == null
        ? 0
        : ((percent! / 100.0) * segmentCount).round().clamp(0, segmentCount);

    final litColorTop = status == MetricStatus.stale
        ? const Color(0xFFFFD88A)
        : ReactorGreenPalette.reactorCoreWhite;
    final litColorMid = status == MetricStatus.stale
        ? ReactorGreenPalette.warning
        : ReactorGreenPalette.reactor;
    final litColorBot = status == MetricStatus.stale
        ? const Color(0xFFB36B00)
        : ReactorGreenPalette.reactorSecondary;

    final litPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[litColorTop, litColorMid, litColorBot],
        stops: const <double>[0.0, 0.38, 1.0],
      ).createShader(Rect.fromLTWH(0, padY, size.width, innerH));

    final glowPaint = Paint()
      ..color = litColorMid.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;

    final unlitPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[Color(0xFF2B3529), Color(0xFF1A2218)],
      ).createShader(Rect.fromLTWH(0, padY, size.width, innerH));

    for (var i = 0; i < segmentCount; i++) {
      final x = padX + i * (segW + gap);
      final segPath = Path()
        ..moveTo(x + slant, padY)
        ..lineTo(x + slant + segW, padY)
        ..lineTo(x + segW, padY + innerH)
        ..lineTo(x, padY + innerH)
        ..close();

      if (i < litCount) {
        canvas.drawPath(segPath, glowPaint);
        canvas.drawPath(segPath, litPaint);
      } else {
        canvas.drawPath(segPath, unlitPaint);
      }
    }
  }

  int get _litCount => percent == null
      ? 0
      : ((percent! / 100.0) * segmentCount).round().clamp(0, segmentCount);

  @override
  bool shouldRepaint(covariant _SlantedSegmentedMeterPainter oldDelegate) {
    return oldDelegate._litCount != _litCount ||
        oldDelegate.status != status ||
        oldDelegate.segmentCount != segmentCount;
  }
}

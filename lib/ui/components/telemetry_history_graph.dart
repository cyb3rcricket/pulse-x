import 'package:material_ui/material_ui.dart';

import '../../core/models/metric_status.dart';
import '../theme/reactor_green_theme.dart';

/// Recessed dark-grid rolling 0–100% telemetry history graph.
///
/// Invalid, unavailable, or warming-up samples are rendered as explicit gaps
/// rather than coerced to zero.
class TelemetryHistoryGraph extends StatelessWidget {
  const TelemetryHistoryGraph({
    super.key,
    required this.samples,
    this.maxSamples = 60,
    this.windowDuration,
    this.windowEnd,
    this.height = 76,
    this.showAxisLabels = true,
    this.emptyLabel,
  });

  final List<Measurement<double>> samples;
  final int maxSamples;
  final Duration? windowDuration;
  final DateTime? windowEnd;
  final double height;
  final bool showAxisLabels;
  final String? emptyLabel;

  @override
  Widget build(BuildContext context) {
    final validValues = samples
        .where((m) => m.hasValue && m.value!.isFinite)
        .map((m) => m.value!)
        .toList();
    final latestText = validValues.isNotEmpty
        ? 'latest ${validValues.last.toStringAsFixed(1)} percent, ${validValues.length} samples'
        : (emptyLabel ?? 'no data');

    return RepaintBoundary(
      child: Semantics(
        label: 'Telemetry history graph',
        value: latestText,
        child: SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (showAxisLabels) ...<Widget>[
                SizedBox(
                  width: 30,
                  height: height,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: const <Widget>[
                        Text('100%', style: ReactorGreenTypography.axisLabel),
                        Text('75%', style: ReactorGreenTypography.axisLabel),
                        Text('50%', style: ReactorGreenTypography.axisLabel),
                        Text('25%', style: ReactorGreenTypography.axisLabel),
                        Text('0%', style: ReactorGreenTypography.axisLabel),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    CustomPaint(
                      painter: _HistoryGraphPainter(
                        samples: samples,
                        maxSamples: maxSamples,
                        windowDuration: windowDuration,
                        windowEnd: windowEnd,
                      ),
                    ),
                    if (emptyLabel != null && !samples.any((m) => m.hasValue))
                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          color: ReactorGreenPalette.displayDeep.withValues(
                            alpha: 0.8,
                          ),
                          child: Text(
                            emptyLabel!,
                            style: ReactorGreenTypography.mutedNote,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryGraphPainter extends CustomPainter {
  const _HistoryGraphPainter({
    required this.samples,
    required this.maxSamples,
    this.windowDuration,
    this.windowEnd,
  });

  final List<Measurement<double>> samples;
  final int maxSamples;
  final Duration? windowDuration;
  final DateTime? windowEnd;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // Deep recessed display glass
    canvas.drawRect(rect, Paint()..color = ReactorGreenPalette.displayDeep);

    // Grid lines (4 horizontal intervals for 0/25/50/75/100%, 8 vertical)
    final gridPaint = Paint()
      ..color = ReactorGreenPalette.grid.withValues(alpha: 0.72)
      ..strokeWidth = 0.8;

    for (var i = 1; i < 4; i++) {
      final y = size.height * (i / 4.0);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    const vDivs = 8;
    for (var i = 1; i < vDivs; i++) {
      final x = size.width * (i / vDivs);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }

    // Plot contiguous valid/stale runs; break path cleanly on invalid gaps.
    // When [windowDuration] is provided, position points strictly by timestamp
    // within `[end - windowDuration, end]` so graph scale matches duration
    // regardless of polling interval.
    if (samples.isNotEmpty) {
      final useTimeScale =
          windowDuration != null && windowDuration!.inMilliseconds > 0;
      final effectiveSlots = maxSamples > samples.length
          ? maxSamples
          : samples.length;
      final stepX = effectiveSlots > 1
          ? size.width / (effectiveSlots - 1)
          : size.width;
      final startSlot = effectiveSlots - samples.length;
      final effectiveEnd = windowEnd ?? samples.last.observedAt;
      final windowMs = windowDuration?.inMilliseconds ?? 0;

      final linePaint = Paint()
        ..color = ReactorGreenPalette.reactor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;

      final glowPaint = Paint()
        ..color = ReactorGreenPalette.reactorSecondary.withValues(alpha: 0.32)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.0
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;

      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            ReactorGreenPalette.reactorSecondary.withValues(alpha: 0.42),
            ReactorGreenPalette.reactorDeep.withValues(alpha: 0.14),
            Colors.transparent,
          ],
        ).createShader(rect);

      var runPoints = <Offset>[];

      void flushRun() {
        if (runPoints.isEmpty) return;
        if (runPoints.length == 1) {
          canvas.drawCircle(
            runPoints.first,
            2.2,
            Paint()..color = ReactorGreenPalette.reactor,
          );
        } else {
          final linePath = Path()
            ..moveTo(runPoints.first.dx, runPoints.first.dy);
          for (var i = 1; i < runPoints.length; i++) {
            linePath.lineTo(runPoints[i].dx, runPoints[i].dy);
          }

          final areaPath = Path.from(linePath)
            ..lineTo(runPoints.last.dx, size.height)
            ..lineTo(runPoints.first.dx, size.height)
            ..close();

          canvas.drawPath(areaPath, fillPaint);
          canvas.drawPath(linePath, glowPaint);
          canvas.drawPath(linePath, linePaint);
        }
        runPoints = <Offset>[];
      }

      for (var i = 0; i < samples.length; i++) {
        final m = samples[i];
        if (!m.hasValue || !m.value!.isFinite) {
          flushRun();
          continue;
        }
        final double x;
        if (useTimeScale) {
          final ageMs = effectiveEnd.difference(m.observedAt).inMilliseconds;
          if (ageMs > windowMs) {
            flushRun();
            continue;
          }
          final fraction = (1.0 - (ageMs / windowMs)).clamp(0.0, 1.0);
          x = fraction * size.width;
        } else {
          x = (startSlot + i) * stepX;
        }
        final clamped = m.value!.clamp(0.0, 100.0);
        final y = size.height - (clamped / 100.0) * (size.height - 4) - 2;
        runPoints.add(Offset(x, y));
      }
      flushRun();
    }

    // Crisp recessed frame border
    canvas.drawRect(
      rect.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = ReactorGreenPalette.grid,
    );
  }

  @override
  bool shouldRepaint(covariant _HistoryGraphPainter oldDelegate) {
    return oldDelegate.samples != samples ||
        oldDelegate.maxSamples != maxSamples ||
        oldDelegate.windowDuration != windowDuration ||
        oldDelegate.windowEnd != windowEnd;
  }
}

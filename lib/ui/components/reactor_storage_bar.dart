import 'package:material_ui/material_ui.dart';

import '../../core/models/telemetry_models.dart';
import '../formatters.dart';
import '../theme/reactor_green_theme.dart';

/// Storage volume row with original custom-painted drive icon, mount/FS
/// metadata, IEC capacity readout, and recessed Reactor Green capacity bar.
class ReactorStorageRow extends StatelessWidget {
  const ReactorStorageRow({super.key, required this.volume});

  final StorageVolume volume;

  @override
  Widget build(BuildContext context) {
    final isRoot = volume.mountPoint == '/';
    final pct = volume.usedPercent;
    final capacityText =
        '${TelemetryFormatters.formatBytesIec(volume.usedBytes)} / '
        '${TelemetryFormatters.formatBytesIec(volume.totalBytes)} • '
        'Avail ${TelemetryFormatters.formatBytesIec(volume.availableBytes)} '
        '(${TelemetryFormatters.formatPercent(pct)})';

    return Semantics(
      label:
          'Storage volume ${volume.mountPoint} (${volume.filesystemType}): $capacityText',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          RepaintBoundary(
            child: SizedBox(
              width: 34,
              height: 26,
              child: CustomPaint(painter: _DriveIconPainter(isPrimary: isRoot)),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 118,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  isRoot ? 'SYSTEM ROOT' : volume.mountPoint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ReactorGreenPalette.textBright,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
                Text(
                  '${volume.mountPoint} • ${volume.filesystemType}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ReactorGreenTypography.mutedNote,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  capacityText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ReactorGreenPalette.textBright,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    fontFeatures: ReactorGreenTypography.tabular,
                  ),
                ),
                const SizedBox(height: 4),
                RepaintBoundary(
                  child: SizedBox(
                    height: 11,
                    child: CustomPaint(
                      painter: _StorageBarPainter(percent: pct),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DriveIconPainter extends CustomPainter {
  const _DriveIconPainter({required this.isPrimary});

  final bool isPrimary;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(3),
    );
    canvas.drawRRect(rrect, Paint()..color = const Color(0xFF101710));
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFF424E42),
    );

    if (isPrimary) {
      // Stylized SSD module glyph
      final ssd = Rect.fromLTWH(5, 6, size.width - 10, size.height - 12);
      canvas.drawRect(
        ssd,
        Paint()
          ..shader = const LinearGradient(
            colors: <Color>[Color(0xFF3E4B3B), Color(0xFF1E281C)],
          ).createShader(ssd),
      );
      canvas.drawRect(
        ssd,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = ReactorGreenPalette.reactorSecondary,
      );
      canvas.drawRect(
        Rect.fromLTWH(ssd.left + 3, ssd.top + 3, ssd.width * 0.45, 3),
        Paint()..color = ReactorGreenPalette.reactor,
      );
    } else {
      // Stylized HDD platter glyph
      final center = Offset(size.width * 0.56, size.height * 0.5);
      canvas.drawCircle(
        center,
        7.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = ReactorGreenPalette.reactor,
      );
      canvas.drawCircle(
        center,
        2.2,
        Paint()..color = ReactorGreenPalette.reactorCoreWhite,
      );
      canvas.drawLine(
        Offset(7, size.height - 6),
        Offset(center.dx - 3, center.dy + 2),
        Paint()
          ..strokeWidth = 1.5
          ..color = ReactorGreenPalette.metalHighlight,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DriveIconPainter oldDelegate) =>
      oldDelegate.isPrimary != isPrimary;
}

class _StorageBarPainter extends CustomPainter {
  const _StorageBarPainter({required this.percent});

  final double? percent;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(5));

    // Recessed track
    canvas.drawRRect(rrect, Paint()..color = const Color(0xFF1A221A));
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFF4A564A),
    );

    if (percent != null && percent!.isFinite && percent! > 0) {
      final frac = (percent! / 100.0).clamp(0.0, 1.0);
      final fillRect = Rect.fromLTWH(
        1.5,
        1.5,
        (size.width - 3) * frac,
        size.height - 3,
      );
      final fillRRect = RRect.fromRectAndRadius(
        fillRect,
        const Radius.circular(4),
      );
      canvas.drawRRect(
        fillRRect,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              ReactorGreenPalette.reactorCoreWhite,
              ReactorGreenPalette.reactor,
              ReactorGreenPalette.reactorSecondary,
            ],
          ).createShader(fillRect),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StorageBarPainter oldDelegate) =>
      oldDelegate.percent != percent;
}

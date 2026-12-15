import 'package:material_ui/material_ui.dart';

import '../../core/models/metric_status.dart';
import '../../windowing/window_adapter.dart';
import '../theme/reactor_green_theme.dart';
import 'reactor_emblem.dart';
import 'reactor_led.dart';
import 'reactor_wordmark.dart';

/// Outer sculpted gunmetal chassis with chamfered edges, deeper layered
/// metallic bevels, subtle brushed metal texture, radioactive-green perimeter
/// accents, branded header with integrated metallic controls, recessed status
/// footer, and bottom glowing ventilation grate.
///
/// Shared by Full (`1.png`), Compact (`2.png`), and Preferences views.
class ReactorChassis extends StatelessWidget {
  const ReactorChassis({
    super.key,
    required this.overallStatus,
    required this.statusLabel,
    required this.footerSummary,
    required this.timestampText,
    required this.versionLabel,
    required this.onRefresh,
    required this.body,
    this.compact = false,
    this.glowIntensity = 0.85,
    this.showWindowButtons = false,
    this.isMaximized = false,
    this.onToggleCompact,
    this.onOpenPreferences,
    this.onMinimize,
    this.onToggleMaximize,
    this.onClose,
    this.onStartDragMove,
    this.onStartResizeDrag,
  });

  final MetricStatus overallStatus;
  final String statusLabel;
  final String footerSummary;
  final String timestampText;
  final String versionLabel;
  final VoidCallback onRefresh;
  final Widget body;
  final bool compact;
  final double glowIntensity;
  final bool showWindowButtons;
  final bool isMaximized;
  final VoidCallback? onToggleCompact;
  final VoidCallback? onOpenPreferences;
  final VoidCallback? onMinimize;
  final VoidCallback? onToggleMaximize;
  final VoidCallback? onClose;
  final VoidCallback? onStartDragMove;
  final ValueChanged<WindowResizeEdge>? onStartResizeDrag;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      color: const Color(0xFF040704),
      padding: EdgeInsets.all(compact ? 4 : 6),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          RepaintBoundary(
            child: CustomPaint(
              painter: _OuterChassisPainter(
                glowIntensity: glowIntensity,
                compact: compact,
              ),
            ),
          ),
          Padding(
            padding: compact
                ? const EdgeInsets.fromLTRB(12, 7, 12, 12)
                : const EdgeInsets.fromLTRB(14, 10, 14, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _ChassisHeader(
                  overallStatus: overallStatus,
                  statusLabel: statusLabel,
                  compact: compact,
                  showWindowButtons: showWindowButtons,
                  isMaximized: isMaximized,
                  onRefresh: onRefresh,
                  onToggleCompact: onToggleCompact,
                  onOpenPreferences: onOpenPreferences,
                  onMinimize: onMinimize,
                  onToggleMaximize: onToggleMaximize,
                  onClose: onClose,
                  onStartDragMove: onStartDragMove,
                ),
                SizedBox(height: compact ? 6 : 9),
                Expanded(
                  child: Container(
                    padding: EdgeInsets.all(compact ? 5 : 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0C110C),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: ReactorGreenPalette.metalDeepShadow,
                        width: 1.6,
                      ),
                      boxShadow: const <BoxShadow>[
                        BoxShadow(
                          color: Color(0xAA000000),
                          blurRadius: 8,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: body,
                  ),
                ),
                SizedBox(height: compact ? 6 : 8),
                _ChassisFooter(
                  versionLabel: versionLabel,
                  status: overallStatus,
                  summary: footerSummary,
                  timestampText: timestampText,
                  compact: compact,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (!showWindowButtons || onStartResizeDrag == null) {
      return content;
    }

    // Subtle frameless edge/corner resize handles for custom window chrome.
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        content,
        _ResizeHandle(
          alignment: Alignment.topCenter,
          height: 5,
          cursor: SystemMouseCursors.resizeUpDown,
          onDrag: () => onStartResizeDrag!(WindowResizeEdge.north),
        ),
        _ResizeHandle(
          alignment: Alignment.bottomCenter,
          height: 5,
          cursor: SystemMouseCursors.resizeUpDown,
          onDrag: () => onStartResizeDrag!(WindowResizeEdge.south),
        ),
        _ResizeHandle(
          alignment: Alignment.centerLeft,
          width: 5,
          cursor: SystemMouseCursors.resizeLeftRight,
          onDrag: () => onStartResizeDrag!(WindowResizeEdge.west),
        ),
        _ResizeHandle(
          alignment: Alignment.centerRight,
          width: 5,
          cursor: SystemMouseCursors.resizeLeftRight,
          onDrag: () => onStartResizeDrag!(WindowResizeEdge.east),
        ),
        _ResizeHandle(
          alignment: Alignment.bottomRight,
          width: 12,
          height: 12,
          cursor: SystemMouseCursors.resizeUpLeftDownRight,
          onDrag: () => onStartResizeDrag!(WindowResizeEdge.southEast),
        ),
        _ResizeHandle(
          alignment: Alignment.bottomLeft,
          width: 12,
          height: 12,
          cursor: SystemMouseCursors.resizeUpRightDownLeft,
          onDrag: () => onStartResizeDrag!(WindowResizeEdge.southWest),
        ),
      ],
    );
  }
}

class _ResizeHandle extends StatelessWidget {
  const _ResizeHandle({
    required this.alignment,
    required this.cursor,
    required this.onDrag,
    this.width,
    this.height,
  });

  final Alignment alignment;
  final MouseCursor cursor;
  final VoidCallback onDrag;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: MouseRegion(
        cursor: cursor,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onPanStart: (_) => onDrag(),
          child: SizedBox(
            width: width ?? double.infinity,
            height: height ?? double.infinity,
          ),
        ),
      ),
    );
  }
}

class _ChassisHeader extends StatelessWidget {
  const _ChassisHeader({
    required this.overallStatus,
    required this.statusLabel,
    required this.compact,
    required this.showWindowButtons,
    required this.isMaximized,
    required this.onRefresh,
    this.onToggleCompact,
    this.onOpenPreferences,
    this.onMinimize,
    this.onToggleMaximize,
    this.onClose,
    this.onStartDragMove,
  });

  final MetricStatus overallStatus;
  final String statusLabel;
  final bool compact;
  final bool showWindowButtons;
  final bool isMaximized;
  final VoidCallback onRefresh;
  final VoidCallback? onToggleCompact;
  final VoidCallback? onOpenPreferences;
  final VoidCallback? onMinimize;
  final VoidCallback? onToggleMaximize;
  final VoidCallback? onClose;
  final VoidCallback? onStartDragMove;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final narrow = constraints.maxWidth < 640;
        final useCompactBrand = compact || narrow;

        final dragRegion = GestureDetector(
          behavior: HitTestBehavior.translucent,
          onPanStart: onStartDragMove != null
              ? (_) => onStartDragMove!()
              : null,
          onDoubleTap: showWindowButtons ? onToggleMaximize : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              ReactorEmblem(size: compact ? 54 : (narrow ? 58 : 78)),
              const SizedBox(width: 10),
              Expanded(
                child: CustomPaint(
                  painter: const _HeaderNameplatePainter(),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      14,
                      compact ? 6 : 9,
                      20,
                      compact ? 6 : 9,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: ReactorWordmark(compact: useCompactBrand),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(child: dragRegion),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (!narrow) ...<Widget>[
                      const SizedBox(
                        width: 48,
                        height: 13,
                        child: CustomPaint(painter: _TopLouversPainter()),
                      ),
                      const SizedBox(width: 8),
                    ],
                    if (onToggleCompact != null) ...<Widget>[
                      _MetallicHeaderButton(
                        tooltip: compact
                            ? 'Expand to full dashboard'
                            : 'Switch to compact windowshade mode',
                        label: compact ? 'FULL' : 'COMPACT',
                        onPressed: onToggleCompact!,
                      ),
                      const SizedBox(width: 4),
                    ],
                    if (onOpenPreferences != null) ...<Widget>[
                      _MetallicHeaderButton(
                        tooltip: 'Open preferences',
                        label: 'PREFS',
                        onPressed: onOpenPreferences!,
                      ),
                      const SizedBox(width: 4),
                    ],
                    _MetallicGlyphButton(
                      tooltip: 'Refresh telemetry now',
                      glyph: _HeaderGlyph.refresh,
                      onPressed: onRefresh,
                    ),
                    if (showWindowButtons) ...<Widget>[
                      const SizedBox(width: 6),
                      _WindowControlStrip(
                        isMaximized: isMaximized,
                        onMinimize: onMinimize,
                        onToggleMaximize: onToggleMaximize,
                        onClose: onClose,
                      ),
                    ],
                  ],
                ),
                SizedBox(height: compact ? 4 : 6),
                _StatusJewelHousing(
                  status: overallStatus,
                  label: statusLabel,
                  compact: compact,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _WindowControlStrip extends StatelessWidget {
  const _WindowControlStrip({
    required this.isMaximized,
    this.onMinimize,
    this.onToggleMaximize,
    this.onClose,
  });

  final bool isMaximized;
  final VoidCallback? onMinimize;
  final VoidCallback? onToggleMaximize;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(1.5),
      decoration: BoxDecoration(
        color: ReactorGreenPalette.metalDeepShadow,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: ReactorGreenPalette.metalHighlight.withValues(alpha: 0.7),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _MetallicGlyphButton(
            tooltip: 'Minimize window',
            glyph: _HeaderGlyph.minimize,
            onPressed: onMinimize ?? () {},
          ),
          const SizedBox(width: 2),
          _MetallicGlyphButton(
            tooltip: isMaximized ? 'Restore window' : 'Maximize window',
            glyph: isMaximized ? _HeaderGlyph.restore : _HeaderGlyph.maximize,
            onPressed: onToggleMaximize ?? () {},
          ),
          const SizedBox(width: 2),
          _MetallicGlyphButton(
            tooltip: 'Close Pulse X',
            glyph: _HeaderGlyph.close,
            danger: true,
            onPressed: onClose ?? () {},
          ),
        ],
      ),
    );
  }
}

enum _HeaderGlyph { refresh, minimize, maximize, restore, close }

class _MetallicGlyphButton extends StatefulWidget {
  const _MetallicGlyphButton({
    required this.tooltip,
    required this.glyph,
    required this.onPressed,
    this.danger = false,
  });

  final String tooltip;
  final _HeaderGlyph glyph;
  final VoidCallback onPressed;
  final bool danger;

  @override
  State<_MetallicGlyphButton> createState() => _MetallicGlyphButtonState();
}

class _MetallicGlyphButtonState extends State<_MetallicGlyphButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: true,
      label: widget.tooltip,
      onTap: widget.onPressed,
      excludeSemantics: true,
      child: Tooltip(
        message: widget.tooltip,
        excludeFromSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onPressed,
            onFocusChange: (f) => setState(() => _focused = f),
            borderRadius: BorderRadius.circular(3),
            child: Container(
              width: 24,
              height: 20,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Color(0xFF434C43),
                    Color(0xFF252B25),
                    Color(0xFF171C17),
                  ],
                ),
                borderRadius: BorderRadius.circular(3),
                border: Border.all(
                  color: _focused
                      ? ReactorGreenPalette.reactor
                      : (widget.danger
                            ? const Color(0xFF8A4A4A)
                            : ReactorGreenPalette.metalHighlight.withValues(
                                alpha: 0.65,
                              )),
                  width: _focused ? 1.5 : 0.9,
                ),
              ),
              child: CustomPaint(
                painter: _HeaderGlyphPainter(
                  glyph: widget.glyph,
                  color: widget.danger
                      ? const Color(0xFFFFD0D0)
                      : ReactorGreenPalette.textBright,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderGlyphPainter extends CustomPainter {
  const _HeaderGlyphPainter({required this.glyph, required this.color});

  final _HeaderGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final cx = size.width / 2;
    final cy = size.height / 2;

    switch (glyph) {
      case _HeaderGlyph.minimize:
        canvas.drawLine(Offset(cx - 4.5, cy + 2), Offset(cx + 4.5, cy + 2), p);
      case _HeaderGlyph.maximize:
        canvas.drawRect(
          Rect.fromCenter(center: Offset(cx, cy), width: 8.5, height: 7.5),
          p,
        );
      case _HeaderGlyph.restore:
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(cx - 1.2, cy + 1.2),
            width: 6.5,
            height: 6,
          ),
          p,
        );
        final back = Path()
          ..moveTo(cx - 2, cy - 2.2)
          ..lineTo(cx - 2, cy - 3.8)
          ..lineTo(cx + 4.5, cy - 3.8)
          ..lineTo(cx + 4.5, cy + 1.8)
          ..lineTo(cx + 2.8, cy + 1.8);
        canvas.drawPath(back, p);
      case _HeaderGlyph.close:
        canvas.drawLine(
          Offset(cx - 3.8, cy - 3.8),
          Offset(cx + 3.8, cy + 3.8),
          p,
        );
        canvas.drawLine(
          Offset(cx + 3.8, cy - 3.8),
          Offset(cx - 3.8, cy + 3.8),
          p,
        );
      case _HeaderGlyph.refresh:
        final rect = Rect.fromCircle(center: Offset(cx, cy), radius: 4.5);
        canvas.drawArc(rect, -2.3, 4.7, false, p);
        canvas.drawLine(
          Offset(cx + 2.5, cy - 4.5),
          Offset(cx + 5, cy - 2.5),
          p,
        );
        canvas.drawLine(
          Offset(cx + 2.5, cy - 4.5),
          Offset(cx + 1.5, cy - 1.5),
          p,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _HeaderGlyphPainter oldDelegate) =>
      oldDelegate.glyph != glyph || oldDelegate.color != color;
}

class _MetallicHeaderButton extends StatefulWidget {
  const _MetallicHeaderButton({
    required this.tooltip,
    required this.label,
    required this.onPressed,
  });

  final String tooltip;
  final String label;
  final VoidCallback onPressed;

  @override
  State<_MetallicHeaderButton> createState() => _MetallicHeaderButtonState();
}

class _MetallicHeaderButtonState extends State<_MetallicHeaderButton> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: true,
      label: widget.tooltip,
      onTap: widget.onPressed,
      excludeSemantics: true,
      child: Tooltip(
        message: widget.tooltip,
        excludeFromSemantics: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: widget.onPressed,
            onFocusChange: (f) => setState(() => _focused = f),
            borderRadius: BorderRadius.circular(3),
            child: Container(
              height: 20,
              padding: const EdgeInsets.symmetric(horizontal: 7),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    Color(0xFF4A544A),
                    Color(0xFF283028),
                    Color(0xFF1A201A),
                  ],
                ),
                borderRadius: BorderRadius.circular(3),
                border: Border.all(
                  color: _focused
                      ? ReactorGreenPalette.reactor
                      : ReactorGreenPalette.metalHighlight.withValues(
                          alpha: 0.75,
                        ),
                  width: _focused ? 1.5 : 0.9,
                ),
              ),
              child: Text(
                widget.label,
                style: const TextStyle(
                  color: ReactorGreenPalette.reactorCoreWhite,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusJewelHousing extends StatelessWidget {
  const _StatusJewelHousing({
    required this.status,
    required this.label,
    required this.compact,
  });

  final MetricStatus status;
  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final Color textColor = switch (status) {
      MetricStatus.valid => ReactorGreenPalette.reactor,
      MetricStatus.warmingUp ||
      MetricStatus.stale => ReactorGreenPalette.warning,
      MetricStatus.error => ReactorGreenPalette.critical,
      MetricStatus.unavailable ||
      MetricStatus.unsupported => ReactorGreenPalette.muted,
    };

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 12,
        vertical: compact ? 4 : 5,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0xFF0A1409),
            Color(0xFF10200D),
            Color(0xFF070F06),
          ],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: status == MetricStatus.valid
              ? ReactorGreenPalette.reactorSecondary.withValues(alpha: 0.75)
              : ReactorGreenPalette.metalHighlight.withValues(alpha: 0.5),
          width: 1.3,
        ),
        boxShadow: <BoxShadow>[
          if (status == MetricStatus.valid)
            BoxShadow(
              color: ReactorGreenPalette.reactorSecondary.withValues(
                alpha: 0.2,
              ),
              blurRadius: 8,
            ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ReactorLed(status: status, size: compact ? 14 : 16),
          const SizedBox(width: 7),
          Text(
            label,
            style: TextStyle(
              color: textColor,
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.3,
            ),
          ),
        ],
      ),
    );
  }
}

class _ChassisFooter extends StatelessWidget {
  const _ChassisFooter({
    required this.versionLabel,
    required this.status,
    required this.summary,
    required this.timestampText,
    required this.compact,
  });

  final String versionLabel;
  final MetricStatus status;
  final String summary;
  final String timestampText;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final accent = switch (status) {
      MetricStatus.valid => ReactorGreenPalette.reactor,
      MetricStatus.warmingUp ||
      MetricStatus.stale => ReactorGreenPalette.warning,
      MetricStatus.error => ReactorGreenPalette.critical,
      MetricStatus.unavailable ||
      MetricStatus.unsupported => ReactorGreenPalette.muted,
    };

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: compact ? 5 : 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0xFF090E09),
            Color(0xFF141B14),
            Color(0xFF0B100B),
          ],
        ),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: ReactorGreenPalette.metalHighlight.withValues(alpha: 0.45),
          width: 1,
        ),
      ),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1.0);
          final wideThreshold = 740.0 * textScale.clamp(1.0, 2.2);
          if (constraints.maxWidth < wideThreshold) {
            if (compact) {
              return Row(
                children: <Widget>[
                  Flexible(
                    flex: 0,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * 0.42,
                      ),
                      child: Text(
                        versionLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: ReactorGreenPalette.textBright,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: accent, fontSize: 10.5),
                    ),
                  ),
                ],
              );
            }
            return Wrap(
              spacing: 10,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  versionLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ReactorGreenPalette.textBright,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
                Text(
                  summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: accent, fontSize: 10.5),
                ),
                Text(
                  timestampText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ReactorGreenPalette.textBright,
                    fontSize: 10.5,
                    fontFeatures: ReactorGreenTypography.tabular,
                  ),
                ),
              ],
            );
          }

          return Row(
            children: <Widget>[
              Flexible(
                flex: 0,
                child: Text(
                  versionLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ReactorGreenPalette.textBright,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              const _FooterDivider(),
              _InfoBadgeIcon(color: accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const _FooterDivider(),
              Flexible(
                flex: 0,
                child: Text(
                  timestampText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ReactorGreenPalette.textBright,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    fontFeatures: ReactorGreenTypography.tabular,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FooterDivider extends StatelessWidget {
  const _FooterDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10),
      width: 1,
      height: 13,
      color: ReactorGreenPalette.metalHighlight.withValues(alpha: 0.45),
    );
  }
}

class _InfoBadgeIcon extends StatelessWidget {
  const _InfoBadgeIcon({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 15,
      height: 15,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: 0.14),
        border: Border.all(color: color, width: 1.2),
      ),
      child: Text(
        'i',
        style: TextStyle(
          color: color,
          fontSize: 10,
          height: 1.0,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _TopLouversPainter extends CustomPainter {
  const _TopLouversPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const count = 6;
    const slitW = 2.8;
    const gap = 4.4;
    const slant = 4.5;

    for (var i = 0; i < count; i++) {
      final x = i * (slitW + gap);
      final path = Path()
        ..moveTo(x + slant, 1)
        ..lineTo(x + slant + slitW, 1)
        ..lineTo(x + slitW, size.height - 1)
        ..lineTo(x, size.height - 1)
        ..close();
      canvas.drawPath(
        path,
        Paint()..color = ReactorGreenPalette.metalDeepShadow,
      );
      canvas.drawLine(
        Offset(x + slitW, size.height - 1),
        Offset(x + slant + slitW, 1),
        Paint()
          ..color = ReactorGreenPalette.metalHighlight.withValues(alpha: 0.48)
          ..strokeWidth = 0.8,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _HeaderNameplatePainter extends CustomPainter {
  const _HeaderNameplatePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(6, 0)
      ..lineTo(size.width - 6, 0)
      ..lineTo(size.width, 6)
      ..lineTo(size.width - 14, size.height)
      ..lineTo(0, size.height)
      ..lineTo(0, 6)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0xFF050A04),
            Color(0xFF121C11),
            Color(0xFF060B05),
          ],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            ReactorGreenPalette.metalDeepShadow,
            ReactorGreenPalette.metalHighlight,
            ReactorGreenPalette.metalSpecular,
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _OuterChassisPainter extends CustomPainter {
  const _OuterChassisPainter({
    required this.glowIntensity,
    required this.compact,
  });

  final double glowIntensity;
  final bool compact;

  @override
  void paint(Canvas canvas, Size size) {
    final c = compact ? 13.0 : 16.0;
    final rect = Offset.zero & size;
    final outerPath = _chamferedRect(rect, c);
    final g = glowIntensity.clamp(0.0, 1.0);

    // Subtle radioactive green underglow along top center & bottom grate
    if (g > 0.02) {
      final topGlowRect = Rect.fromLTWH(
        size.width * 0.22,
        -2,
        size.width * 0.56,
        8,
      );
      canvas.drawRect(
        topGlowRect,
        Paint()
          ..shader = LinearGradient(
            colors: <Color>[
              Colors.transparent,
              ReactorGreenPalette.reactor.withValues(alpha: 0.65 * g),
              Colors.transparent,
            ],
          ).createShader(topGlowRect)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );

      final botGlowRect = Rect.fromLTWH(
        size.width * 0.25,
        size.height - 7,
        size.width * 0.50,
        10,
      );
      canvas.drawRect(
        botGlowRect,
        Paint()
          ..shader = LinearGradient(
            colors: <Color>[
              Colors.transparent,
              ReactorGreenPalette.reactor.withValues(alpha: 0.72 * g),
              Colors.transparent,
            ],
          ).createShader(botGlowRect)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
    }

    // Deeper sculpted gunmetal outer shell
    canvas.drawPath(
      outerPath,
      Paint()..shader = ReactorGreenPalette.metallicChassis.createShader(rect),
    );

    canvas.save();
    canvas.clipPath(outerPath);

    // Subtle layered brushed metal micro-texture (static, lightweight)
    final lightGrain = Paint()
      ..color = Colors.white.withValues(alpha: 0.032)
      ..strokeWidth = 1;
    final darkGrain = Paint()
      ..color = Colors.black.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (double y = 3; y < size.height; y += 5) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), lightGrain);
      canvas.drawLine(Offset(0, y + 2), Offset(size.width, y + 2), darkGrain);
    }

    // Layered inner beveled shoulder plate
    final shoulderRect = rect.deflate(4);
    final shoulderPath = _chamferedRect(shoulderRect, c - 3);
    canvas.drawPath(
      shoulderPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0x66B5C0B0),
            Color(0x22343A34),
            Color(0x99080C08),
          ],
        ).createShader(shoulderRect),
    );

    // Side radioactive green edge accents
    if (g > 0.02) {
      final sideGlow = Paint()
        ..color = ReactorGreenPalette.reactorSecondary.withValues(
          alpha: 0.85 * g,
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
      canvas.drawRect(
        Rect.fromLTWH(0, size.height * 0.14, 3, size.height * 0.16),
        sideGlow,
      );
      canvas.drawRect(
        Rect.fromLTWH(
          size.width - 3,
          size.height * 0.14,
          3,
          size.height * 0.16,
        ),
        sideGlow,
      );
    }

    // Bottom glowing ventilation grate
    const ventCount = 12;
    final grateW = (size.width * 0.28).clamp(110.0, 240.0);
    final startX = (size.width - grateW) / 2;
    final toothW = grateW / (ventCount * 1.7);
    final step = grateW / ventCount;
    final ventY = size.height - 9;

    final ventPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: g > 0.02
            ? const <Color>[
                ReactorGreenPalette.reactorCoreWhite,
                ReactorGreenPalette.reactor,
                ReactorGreenPalette.reactorDeep,
              ]
            : const <Color>[
                ReactorGreenPalette.inactive,
                ReactorGreenPalette.metalShadow,
              ],
      ).createShader(Rect.fromLTWH(startX, ventY, grateW, 6.5));

    for (var i = 0; i < ventCount; i++) {
      final vx = startX + i * step;
      final tooth = Path()
        ..moveTo(vx + 2, ventY)
        ..lineTo(vx + 2 + toothW, ventY)
        ..lineTo(vx + toothW, ventY + 6)
        ..lineTo(vx, ventY + 6)
        ..close();
      canvas.drawPath(tooth, ventPaint);
    }
    canvas.restore();

    // Outer metallic specular bevel stroke
    canvas.drawPath(
      outerPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            ReactorGreenPalette.metalSpecular,
            ReactorGreenPalette.chassisMid,
            ReactorGreenPalette.metalHighlight,
            ReactorGreenPalette.metalDeepShadow,
          ],
          stops: <double>[0.0, 0.35, 0.7, 1.0],
        ).createShader(rect),
    );

    // Inner recessed chassis frame line
    final innerRect = rect.deflate(6.5);
    final innerPath = _chamferedRect(innerRect, c - 4);
    canvas.drawPath(
      innerPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = ReactorGreenPalette.metalDeepShadow.withValues(alpha: 0.9),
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
  bool shouldRepaint(covariant _OuterChassisPainter oldDelegate) =>
      oldDelegate.glowIntensity != glowIntensity ||
      oldDelegate.compact != compact;
}

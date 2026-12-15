import 'package:material_ui/material_ui.dart';

import '../../core/models/service_models.dart';
import '../formatters.dart';
import '../theme/reactor_green_theme.dart';
import 'reactor_led.dart';
import 'reactor_module_panel.dart';

/// Reactor Green `NEURAL SUBSYSTEM` panel displaying optional local read-only
/// status for Ollama (runtime, installed vs loaded/resident models, memory &
/// VRAM allocation meters), Hermes Agent (gateway status), and Tailscale
/// (privacy-safe connection state).
class NeuralSubsystemPanel extends StatefulWidget {
  const NeuralSubsystemPanel({
    super.key,
    required this.neural,
    required this.now,
    this.initiallyExpanded = false,
  });

  final NeuralSubsystemSnapshot neural;
  final DateTime now;
  final bool initiallyExpanded;

  @override
  State<NeuralSubsystemPanel> createState() => _NeuralSubsystemPanelState();
}

class _NeuralSubsystemPanelState extends State<NeuralSubsystemPanel> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  @override
  void didUpdateWidget(covariant NeuralSubsystemPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initiallyExpanded != widget.initiallyExpanded) {
      _expanded = widget.initiallyExpanded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ollama = widget.neural.ollama;
    final hermes = widget.neural.hermes;
    final tailscale = widget.neural.tailscale;

    final ollamaDetail = _ollamaSummaryDetail(ollama);
    final hermesDetail = _hermesSummaryDetail(hermes);
    final tailscaleDetail = _tailscaleSummaryDetail(tailscale);

    return ReactorModulePanel(
      title: 'Neural Subsystem',
      trailingBadge: _ExpandButton(
        expanded: _expanded,
        onPressed: () => setState(() => _expanded = !_expanded),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _ServiceRow(
            name: 'Ollama',
            state: ollama.state,
            isStale: ollama.isStale,
            stateLabel: TelemetryFormatters.serviceStateLabel(
              ollama.state,
              isStale: ollama.isStale,
            ),
            detail: ollamaDetail,
          ),
          if (ollama.loadedModels.isNotEmpty) ...<Widget>[
            const SizedBox(height: 5),
            _CompactOllamaAllocationStrip(
              models: ollama.loadedModels,
              now: widget.now,
              showAll: _expanded,
            ),
          ],
          const _ServiceDivider(),
          _ServiceRow(
            name: 'Hermes',
            state: hermes.state,
            isStale: hermes.isStale,
            stateLabel: TelemetryFormatters.serviceStateLabel(
              hermes.state,
              isHermes: true,
              isStale: hermes.isStale,
            ),
            detail: hermesDetail,
          ),
          const _ServiceDivider(),
          _ServiceRow(
            name: 'Tailscale',
            state: tailscale.state,
            isStale: tailscale.isStale,
            stateLabel: TelemetryFormatters.serviceStateLabel(
              tailscale.state,
              isTailscale: true,
              isStale: tailscale.isStale,
            ),
            detail: tailscaleDetail,
          ),
          if (_expanded) ...<Widget>[
            const _ServiceDivider(),
            _ExpandedNeuralDetails(
              ollama: ollama,
              hermes: hermes,
              tailscale: tailscale,
              now: widget.now,
            ),
          ],
        ],
      ),
    );
  }

  String _ollamaSummaryDetail(OllamaStatusSample o) {
    if (o.state != ServiceState.running) {
      return o.diagnostic ?? 'Local API unavailable';
    }
    if (o.loadedModels.isEmpty) {
      if (!o.inventoryAvailable) {
        return '0 loaded • inventory unavailable';
      }
      final inst = o.installedCount;
      final noun = inst == 1 ? 'model' : 'models';
      final partial = o.skippedInvalidInstalledCount > 0
          ? ' (+${o.skippedInvalidInstalledCount} unrecognized)'
          : '';
      return '0 loaded • $inst $noun installed$partial';
    }
    final first = o.loadedModels.first;
    final extra = o.loadedModels.length > 1
        ? ' (+${o.loadedModels.length - 1})'
        : '';
    return 'RESIDENT: ${first.name}$extra';
  }

  String _hermesSummaryDetail(HermesStatusSample h) {
    final parts = <String>[
      if (h.version != null) h.version!,
      if (h.backend != null) h.backend!,
      if (h.state == ServiceState.stopped && h.serviceInstalled == true)
        'service installed'
      else if (h.state == ServiceState.running)
        'gateway active'
      else if (h.diagnostic != null)
        h.diagnostic!,
    ];
    if (parts.isEmpty) return 'Read-only status';
    return parts.join(' • ');
  }

  String _tailscaleSummaryDetail(TailscaleStatusSample t) {
    if (t.state == ServiceState.connected) {
      final parts = <String>[
        if (t.version != null) 'v${t.version}',
        if (t.localDeviceOs != null) t.localDeviceOs!,
        'IPs hidden',
      ];
      return parts.join(' • ');
    }
    return t.diagnostic ??
        (t.daemonAvailable ? 'Daemon ready' : 'Daemon unavailable');
  }
}

class _ServiceRow extends StatelessWidget {
  const _ServiceRow({
    required this.name,
    required this.state,
    required this.isStale,
    required this.stateLabel,
    required this.detail,
  });

  final String name;
  final ServiceState state;
  final bool isStale;
  final String stateLabel;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final Color stateColor = isStale
        ? ReactorGreenPalette.warning
        : switch (state) {
            ServiceState.running ||
            ServiceState.connected => ReactorGreenPalette.reactor,
            ServiceState.stopped ||
            ServiceState.disconnected ||
            ServiceState.unknown => ReactorGreenPalette.warning,
            ServiceState.error => ReactorGreenPalette.critical,
            ServiceState.notInstalled ||
            ServiceState.installedInactive ||
            ServiceState.unavailable => ReactorGreenPalette.muted,
          };

    return Row(
      children: <Widget>[
        ReactorLed.service(state: state, isStale: isStale, size: 15),
        const SizedBox(width: 9),
        SizedBox(
          width: 68,
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: ReactorGreenPalette.textBright,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const Text(
          '|',
          style: TextStyle(color: Color(0xFF455445), fontSize: 12),
        ),
        const SizedBox(width: 7),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 74, maxWidth: 96),
          child: Text(
            stateLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: stateColor,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
        ),
        const SizedBox(width: 7),
        const Text(
          '|',
          style: TextStyle(color: Color(0xFF455445), fontSize: 12),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ReactorGreenTypography.mutedNote.copyWith(
              color:
                  state == ServiceState.running ||
                      state == ServiceState.connected
                  ? ReactorGreenPalette.text
                  : ReactorGreenPalette.muted,
            ),
          ),
        ),
      ],
    );
  }
}

class _CompactOllamaAllocationStrip extends StatelessWidget {
  const _CompactOllamaAllocationStrip({
    required this.models,
    required this.now,
    required this.showAll,
  });

  final List<OllamaLoadedModel> models;
  final DateTime now;
  final bool showAll;

  @override
  Widget build(BuildContext context) {
    final visible = showAll ? models : models.take(2).toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
      decoration: BoxDecoration(
        color: ReactorGreenPalette.displayDeep,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: ReactorGreenPalette.grid.withValues(alpha: 0.75),
          width: 0.9,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < visible.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 5),
            _LoadedModelMeterRow(model: visible[i], now: now),
          ],
          if (!showAll && models.length > visible.length) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              '+${models.length - visible.length} more resident model(s) — open DETAILS',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ReactorGreenTypography.mutedNote.copyWith(fontSize: 10),
            ),
          ],
        ],
      ),
    );
  }
}

class _LoadedModelMeterRow extends StatelessWidget {
  const _LoadedModelMeterRow({required this.model, required this.now});

  final OllamaLoadedModel model;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final specBits = <String>[
      if (model.parameterSize != null) model.parameterSize!,
      if (model.quantization != null) model.quantization!,
      if (model.contextLength != null)
        TelemetryFormatters.formatContextLength(model.contextLength),
    ];

    final memText = model.memoryBytes != null
        ? 'MEM ${TelemetryFormatters.formatBytesIec(model.memoryBytes)}'
        : 'MEM —';
    final vramText = model.vramBytes != null
        ? 'VRAM ${TelemetryFormatters.formatBytesIec(model.vramBytes)}'
        : 'VRAM —';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                specBits.isEmpty
                    ? model.name
                    : '${model.name} (${specBits.join(' • ')})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: ReactorGreenPalette.textBright,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              'LOADED',
              style: TextStyle(
                color: ReactorGreenPalette.reactor.withValues(alpha: 0.9),
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Row(
          children: <Widget>[
            Expanded(
              child: RepaintBoundary(
                child: SizedBox(
                  height: 7,
                  child: CustomPaint(
                    painter: _AllocationMeterPainter(
                      vramSharePercent: model.vramSharePercent,
                      hasMemory: (model.memoryBytes ?? 0) > 0,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$vramText / $memText',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: ReactorGreenPalette.text,
                fontSize: 9.5,
                fontFeatures: ReactorGreenTypography.tabular,
              ),
            ),
          ],
        ),
        if (model.expiresAt != null) ...<Widget>[
          const SizedBox(height: 2),
          Text(
            '${TelemetryFormatters.formatExpiration(model.expiresAt, now)} • Resident allocation (not active generation)',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ReactorGreenTypography.mutedNote.copyWith(fontSize: 9.5),
          ),
        ],
      ],
    );
  }
}

class _ExpandedNeuralDetails extends StatelessWidget {
  const _ExpandedNeuralDetails({
    required this.ollama,
    required this.hermes,
    required this.tailscale,
    required this.now,
  });

  final OllamaStatusSample ollama;
  final HermesStatusSample hermes;
  final TailscaleStatusSample tailscale;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final installedSummary = !ollama.inventoryAvailable
        ? 'Unavailable (${ollama.inventoryDiagnostic ?? 'inventory query failed'})'
        : (ollama.installedModels.isEmpty
              ? (ollama.skippedInvalidInstalledCount > 0
                    ? '0 valid (${ollama.skippedInvalidInstalledCount} unrecognized entries)'
                    : 'None reported')
              : '${ollama.installedModels.take(4).map((m) {
                      final bits = <String>[if (m.parameterSize != null) m.parameterSize!, if (m.quantization != null) m.quantization!, if (m.contextLength != null) TelemetryFormatters.formatContextLength(m.contextLength)];
                      return bits.isEmpty ? m.name : '${m.name} (${bits.join(', ')})';
                    }).join('; ')}'
                    '${ollama.skippedInvalidInstalledCount > 0 ? ' (+${ollama.skippedInvalidInstalledCount} unrecognized)' : ''}');

    final installedCountLabel = ollama.inventoryAvailable
        ? '${ollama.installedCount} installed'
        : 'inventory unavailable';

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: ReactorGreenPalette.displayDeep,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: ReactorGreenPalette.grid.withValues(alpha: 0.7),
          width: 0.9,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Ollama${ollama.version != null ? ' v${ollama.version}' : ''}: '
            '${ollama.loadedCount} resident / $installedCountLabel '
            '(residency ≠ active generation)',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ReactorGreenTypography.mutedNote.copyWith(
              color: ReactorGreenPalette.text,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            'Installed: $installedSummary',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ReactorGreenTypography.mutedNote,
          ),
          const SizedBox(height: 4),
          Text(
            'Hermes: ${hermes.diagnostic ?? hermes.state.name}'
            '${hermes.backend != null ? ' • backend: ${hermes.backend}' : ''}'
            '${hermes.serviceInstalled == true ? ' • service installed' : ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ReactorGreenTypography.mutedNote,
          ),
          const SizedBox(height: 4),
          Text(
            'Tailscale: daemon ${tailscale.daemonAvailable ? 'available' : 'unavailable'}'
            '${tailscale.backendState != null ? ' (${tailscale.backendState})' : ''}'
            ' • IPs, accounts & peers hidden by default',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ReactorGreenTypography.mutedNote,
          ),
        ],
      ),
    );
  }
}

class _ExpandButton extends StatelessWidget {
  const _ExpandButton({required this.expanded, required this.onPressed});

  final bool expanded;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: expanded
          ? 'Hide neural service details'
          : 'Show neural service details',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(3),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
            decoration: BoxDecoration(
              color: const Color(0xFF141E14),
              borderRadius: BorderRadius.circular(3),
              border: Border.all(
                color: ReactorGreenPalette.metalHighlight,
                width: 0.9,
              ),
            ),
            child: Text(
              expanded ? 'HIDE' : 'DETAILS',
              style: const TextStyle(
                color: ReactorGreenPalette.textBright,
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ServiceDivider extends StatelessWidget {
  const _ServiceDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      height: 1,
      color: ReactorGreenPalette.grid.withValues(alpha: 0.55),
    );
  }
}

class _AllocationMeterPainter extends CustomPainter {
  const _AllocationMeterPainter({
    required this.vramSharePercent,
    required this.hasMemory,
  });

  final double? vramSharePercent;
  final bool hasMemory;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(3));

    // Total reported memory track (dim green when model is resident in RAM/VRAM)
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = hasMemory
            ? const Color(0xFF28421B)
            : ReactorGreenPalette.inactive,
    );

    if (vramSharePercent != null && vramSharePercent! > 0) {
      final frac = (vramSharePercent! / 100.0).clamp(0.0, 1.0);
      final fillRect = Rect.fromLTWH(0, 0, size.width * frac, size.height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(fillRect, const Radius.circular(3)),
        Paint()
          ..shader = const LinearGradient(
            colors: <Color>[
              ReactorGreenPalette.reactorSecondary,
              ReactorGreenPalette.reactor,
            ],
          ).createShader(fillRect),
      );
    }

    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = const Color(0xFF455445),
    );
  }

  @override
  bool shouldRepaint(covariant _AllocationMeterPainter oldDelegate) {
    return oldDelegate.vramSharePercent != vramSharePercent ||
        oldDelegate.hasMemory != hasMemory;
  }
}

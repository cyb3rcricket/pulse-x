import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_info.dart';
import '../../core/models/metric_status.dart';
import '../../core/models/service_models.dart';
import '../../core/models/telemetry_models.dart';
import '../../core/sampling/sampling_coordinator.dart';
import '../../core/settings/app_settings.dart';
import '../../windowing/window_adapter.dart';
import '../components/reactor_chassis.dart';
import '../components/reactor_led.dart';
import '../components/reactor_module_panel.dart';
import '../components/slanted_segmented_meter.dart';
import '../components/telemetry_history_graph.dart';
import '../formatters.dart';
import '../theme/reactor_green_theme.dart';

/// Horizontal Reactor Green Compact Windowshade Mode modeled after `2.png`.
///
/// Shares the single [SamplingCoordinator] with full mode so switching never
/// restarts collectors, duplicates polling, or discards graph history.
class CompactDashboardScreen extends StatelessWidget {
  const CompactDashboardScreen({
    super.key,
    required this.coordinator,
    required this.settings,
    required this.showWindowButtons,
    required this.isMaximized,
    required this.onExpandToFull,
    required this.onOpenPreferences,
    this.onMinimize,
    this.onToggleMaximize,
    this.onClose,
    this.onStartDragMove,
    this.onStartResizeDrag,
  });

  final SamplingCoordinator coordinator;
  final AppSettings settings;
  final bool showWindowButtons;
  final bool isMaximized;
  final VoidCallback onExpandToFull;
  final VoidCallback onOpenPreferences;
  final VoidCallback? onMinimize;
  final VoidCallback? onToggleMaximize;
  final VoidCallback? onClose;
  final VoidCallback? onStartDragMove;
  final ValueChanged<WindowResizeEdge>? onStartResizeDrag;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF040704),
      body: SafeArea(
        child: ValueListenableBuilder<TelemetrySnapshot>(
          valueListenable: coordinator.snapshot,
          builder: (BuildContext context, TelemetrySnapshot snapshot, Widget? _) {
            final overall = _deriveOverallStatus(snapshot);
            final statusLabel = switch (overall) {
              MetricStatus.valid => 'ONLINE',
              MetricStatus.warmingUp => 'WARMING UP',
              MetricStatus.stale => 'STALE',
              MetricStatus.error => 'FAULT',
              MetricStatus.unavailable => 'DEGRADED',
              MetricStatus.unsupported => 'UNSUPPORTED',
            };

            final uptimeText = settings.compactShowUptime
                ? (snapshot.systemInfo.uptime.hasValue
                      ? 'Uptime: ${TelemetryFormatters.formatUptime(snapshot.systemInfo.uptime.value)}'
                      : 'Uptime: ${TelemetryFormatters.statusLabel(snapshot.systemInfo.uptime.status)}')
                : 'Compact telemetry strip active';

            final tiles = _buildVisibleTiles(snapshot);

            return ReactorChassis(
              compact: true,
              glowIntensity: settings.glowIntensity,
              overallStatus: overall,
              statusLabel: statusLabel,
              footerSummary: uptimeText,
              timestampText: TelemetryFormatters.formatFullTimestamp(
                snapshot.capturedAt,
              ),
              versionLabel: 'PULSE X ${AppInfo.displayVersion} (COMPACT)',
              showWindowButtons: showWindowButtons,
              isMaximized: isMaximized,
              onRefresh: () {
                coordinator.refreshAll();
              },
              onToggleCompact: onExpandToFull,
              onOpenPreferences: onOpenPreferences,
              onMinimize: onMinimize,
              onToggleMaximize: onToggleMaximize,
              onClose: onClose,
              onStartDragMove: onStartDragMove,
              onStartResizeDrag: onStartResizeDrag,
              body: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  if (tiles.isEmpty) {
                    return const Center(
                      child: Text(
                        'All compact modules hidden — enable modules in Preferences -> Appearance.',
                        style: ReactorGreenTypography.mutedNote,
                      ),
                    );
                  }

                  // Single horizontal windowshade strip matching 2.png on wide
                  // compact windows; responsive wrapping on narrow windows.
                  final fitsSingleRow =
                      constraints.maxWidth >= (tiles.length * 128) &&
                      constraints.maxHeight >= 76;

                  if (fitsSingleRow) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        for (var i = 0; i < tiles.length; i++) ...<Widget>[
                          if (i > 0) const SizedBox(width: 6),
                          Expanded(flex: tiles[i].flex, child: tiles[i].widget),
                        ],
                      ],
                    );
                  }

                  return SingleChildScrollView(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: <Widget>[
                        for (final tile in tiles)
                          SizedBox(
                            width:
                                (constraints.maxWidth >= 420
                                        ? (constraints.maxWidth - 6) / 2
                                        : constraints.maxWidth)
                                    .clamp(140.0, 420.0),
                            child: tile.widget,
                          ),
                      ],
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }

  List<({int flex, Widget widget})> _buildVisibleTiles(
    TelemetrySnapshot snapshot,
  ) {
    final tiles = <({int flex, Widget widget})>[];
    final historyWindow = Duration(seconds: settings.historyDurationSec);

    if (settings.compactShowCpu) {
      tiles.add((
        flex: 19,
        widget: _CompactMeterTile(
          title: 'Processor',
          prefix: 'CPU',
          percent: snapshot.cpu.utilization.value,
          status: snapshot.cpu.utilization.status,
          history: snapshot.cpuHistory,
          windowDuration: historyWindow,
          windowEnd: snapshot.capturedAt,
          showGraph: settings.showHistoryGraphs,
        ),
      ));
    }

    if (settings.compactShowRam) {
      tiles.add((
        flex: 19,
        widget: _CompactMeterTile(
          title: 'Memory',
          prefix: 'RAM',
          percent: snapshot.memory.usedPercent.value,
          status: snapshot.memory.status,
          history: snapshot.memoryHistory,
          windowDuration: historyWindow,
          windowEnd: snapshot.capturedAt,
          showGraph: settings.showHistoryGraphs,
        ),
      ));
    }

    if (settings.compactShowGpu) {
      final dev = snapshot.gpu.selectedDevice;
      tiles.add((
        flex: 17,
        widget: _CompactGpuTile(
          device: dev,
          fallbackStatus: snapshot.gpu.status,
        ),
      ));
    }

    if (settings.compactShowTemp) {
      tiles.add((
        flex: 14,
        widget: _CompactTempTile(
          cpuTemp: snapshot.cpu.temperatureCelsius,
          gpuTemp: snapshot.gpu.selectedDevice?.temperatureCelsius,
        ),
      ));
    }

    if (settings.compactShowNetwork) {
      tiles.add((
        flex: 22,
        widget: _CompactNetworkTile(
          network: snapshot.network,
          rxHistory: snapshot.networkRxHistory,
          txHistory: snapshot.networkTxHistory,
        ),
      ));
    }

    if (settings.compactShowNeural) {
      tiles.add((
        flex: 23,
        widget: _CompactNeuralTile(neural: snapshot.neural),
      ));
    }

    return tiles;
  }

  MetricStatus _deriveOverallStatus(TelemetrySnapshot s) {
    if (!s.platformSupported) return MetricStatus.unsupported;
    final core = <MetricStatus>[
      s.cpu.utilization.status,
      s.memory.status,
      s.storage.status,
      s.systemInfo.status,
    ];
    if (core.contains(MetricStatus.error)) return MetricStatus.error;
    if (core.contains(MetricStatus.warmingUp)) return MetricStatus.warmingUp;
    if (core.contains(MetricStatus.stale)) return MetricStatus.stale;
    if (core.contains(MetricStatus.unavailable)) {
      return MetricStatus.unavailable;
    }
    return MetricStatus.valid;
  }
}

class _CompactMeterTile extends StatelessWidget {
  const _CompactMeterTile({
    required this.title,
    required this.prefix,
    required this.percent,
    required this.status,
    required this.history,
    required this.windowDuration,
    required this.windowEnd,
    required this.showGraph,
  });

  final String title;
  final String prefix;
  final double? percent;
  final MetricStatus status;
  final List<Measurement<double>> history;
  final Duration windowDuration;
  final DateTime windowEnd;
  final bool showGraph;

  @override
  Widget build(BuildContext context) {
    final valueText =
        (status == MetricStatus.valid || status == MetricStatus.stale) &&
            percent != null
        ? '${percent!.round()}%'
        : TelemetryFormatters.statusLabel(status);

    return ReactorModulePanel(
      title: title,
      padding: const EdgeInsets.fromLTRB(7, 5, 7, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                prefix,
                style: ReactorGreenTypography.metricLabel.copyWith(
                  fontSize: 10.5,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  valueText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ReactorGreenTypography.metricValue.copyWith(
                    fontSize: 16,
                  ),
                ),
              ),
              if (showGraph) ...<Widget>[
                const SizedBox(width: 4),
                SizedBox(
                  width: 50,
                  child: TelemetryHistoryGraph(
                    samples: history,
                    windowDuration: windowDuration,
                    windowEnd: windowEnd,
                    height: 30,
                    showAxisLabels: false,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 5),
          SlantedSegmentedMeter(
            percent: percent,
            status: status,
            segmentCount: 12,
            height: 12,
            semanticsLabel: '$title utilization',
          ),
        ],
      ),
    );
  }
}

class _CompactGpuTile extends StatelessWidget {
  const _CompactGpuTile({required this.device, required this.fallbackStatus});

  final GpuDeviceSample? device;
  final MetricStatus fallbackStatus;

  @override
  Widget build(BuildContext context) {
    final util = device?.utilization;
    final temp = device?.temperatureCelsius;
    final status = util?.status ?? fallbackStatus;
    final utilText = (util != null && util.hasValue)
        ? TelemetryFormatters.formatPercent(util.value)
        : TelemetryFormatters.statusLabel(status);
    final tempText = (temp != null && temp.hasValue)
        ? TelemetryFormatters.formatTemperatureC(temp.value)
        : '—';
    final vramText = (device?.vramPercent != null)
        ? 'VRAM ${device!.vramPercent!.toStringAsFixed(0)}%'
        : (device?.vramTotalBytes != null
              ? TelemetryFormatters.formatBytesIec(device!.vramUsedBytes)
              : 'VRAM —');

    return ReactorModulePanel(
      title: 'GPU',
      padding: const EdgeInsets.fromLTRB(7, 5, 7, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  utilText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ReactorGreenTypography.metricValue.copyWith(
                    fontSize: 16.5,
                  ),
                ),
              ),
              Text(
                tempText,
                style: ReactorGreenTypography.metricValueCompact.copyWith(
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            vramText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ReactorGreenTypography.mutedNote.copyWith(fontSize: 10),
          ),
          const SizedBox(height: 4),
          SlantedSegmentedMeter(
            percent: util?.value,
            status: status,
            segmentCount: 10,
            height: 11,
            semanticsLabel: 'GPU utilization',
          ),
        ],
      ),
    );
  }
}

class _CompactTempTile extends StatelessWidget {
  const _CompactTempTile({required this.cpuTemp, required this.gpuTemp});

  final Measurement<double>? cpuTemp;
  final Measurement<double>? gpuTemp;

  @override
  Widget build(BuildContext context) {
    final cpuText = (cpuTemp != null && cpuTemp!.hasValue)
        ? '${cpuTemp!.value!.toStringAsFixed(0)} °C'
        : '—';
    final gpuText = (gpuTemp != null && gpuTemp!.hasValue)
        ? 'GPU ${gpuTemp!.value!.toStringAsFixed(0)}°C'
        : null;

    return ReactorModulePanel(
      title: 'Temp',
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const RepaintBoundary(
                child: SizedBox(
                  width: 16,
                  height: 26,
                  child: CustomPaint(painter: _ThermometerPainter()),
                ),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  cpuText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ReactorGreenTypography.metricValue.copyWith(
                    fontSize: 16.5,
                  ),
                ),
              ),
            ],
          ),
          if (gpuText != null) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              gpuText,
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

class _CompactNetworkTile extends StatelessWidget {
  const _CompactNetworkTile({
    required this.network,
    required this.rxHistory,
    required this.txHistory,
  });

  final NetworkSample network;
  final List<Measurement<double>> rxHistory;
  final List<Measurement<double>> txHistory;

  @override
  Widget build(BuildContext context) {
    final rxText = network.rxBytesPerSec.hasValue
        ? TelemetryFormatters.formatRateBytesPerSec(network.rxBytesPerSec.value)
        : '—';
    final txText = network.txBytesPerSec.hasValue
        ? TelemetryFormatters.formatRateBytesPerSec(network.txBytesPerSec.value)
        : '—';

    return ReactorModulePanel(
      title: 'Network',
      padding: const EdgeInsets.fromLTRB(7, 6, 7, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _CompactRateLine(label: 'RX', rateText: rxText, history: rxHistory),
          const SizedBox(height: 6),
          _CompactRateLine(label: 'TX', rateText: txText, history: txHistory),
        ],
      ),
    );
  }
}

class _CompactRateLine extends StatelessWidget {
  const _CompactRateLine({
    required this.label,
    required this.rateText,
    required this.history,
  });

  final String label;
  final String rateText;
  final List<Measurement<double>> history;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(
          label,
          style: ReactorGreenTypography.metricLabel.copyWith(fontSize: 10.5),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: Text(
            rateText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ReactorGreenTypography.metricValueCompact.copyWith(
              fontSize: 11,
            ),
          ),
        ),
        const SizedBox(width: 4),
        RepaintBoundary(
          child: SizedBox(
            width: 34,
            height: 14,
            child: CustomPaint(
              painter: _MiniEqualizerPainter(samples: history),
            ),
          ),
        ),
      ],
    );
  }
}

class _CompactNeuralTile extends StatelessWidget {
  const _CompactNeuralTile({required this.neural});

  final NeuralSubsystemSnapshot neural;

  @override
  Widget build(BuildContext context) {
    final ollama = neural.ollama;
    final ollamaStateText = TelemetryFormatters.serviceStateLabel(
      ollama.state,
      isStale: ollama.isStale,
    );
    final modelText = ollama.loadedModels.isNotEmpty
        ? ollama.loadedModels.first.name
        : (ollama.state == ServiceState.running
              ? '0 loaded'
              : (ollama.diagnostic ?? 'Inactive'));

    return ReactorModulePanel(
      title: 'Neural',
      padding: const EdgeInsets.fromLTRB(7, 6, 7, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              ReactorLed.service(
                state: ollama.state,
                isStale: ollama.isStale,
                size: 13,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      const TextSpan(
                        text: 'Ollama',
                        style: TextStyle(
                          color: ReactorGreenPalette.textBright,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const TextSpan(
                        text: ' | ',
                        style: TextStyle(color: Color(0xFF455445)),
                      ),
                      TextSpan(
                        text: ollamaStateText,
                        style: TextStyle(
                          color: ollama.state == ServiceState.running
                              ? ReactorGreenPalette.reactor
                              : ReactorGreenPalette.muted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: <Widget>[
              ReactorLed.service(
                state: ollama.loadedModels.isNotEmpty
                    ? ServiceState.running
                    : ServiceState.installedInactive,
                size: 13,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      const TextSpan(
                        text: 'Model',
                        style: TextStyle(
                          color: ReactorGreenPalette.textBright,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const TextSpan(
                        text: ' | ',
                        style: TextStyle(color: Color(0xFF455445)),
                      ),
                      TextSpan(
                        text: modelText,
                        style: ReactorGreenTypography.mutedNote.copyWith(
                          color: ollama.loadedModels.isNotEmpty
                              ? ReactorGreenPalette.textBright
                              : ReactorGreenPalette.muted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ThermometerPainter extends CustomPainter {
  const _ThermometerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final stemRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(cx, size.height * 0.38),
        width: 6.5,
        height: size.height * 0.68,
      ),
      const Radius.circular(3.5),
    );
    final bulbCenter = Offset(cx, size.height * 0.78);

    final outline = Paint()
      ..color = ReactorGreenPalette.reactor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawRRect(stemRect, outline);
    canvas.drawCircle(
      bulbCenter,
      5.2,
      Paint()..color = ReactorGreenPalette.displayDeep,
    );
    canvas.drawCircle(bulbCenter, 5.2, outline);

    // Illuminated mercury column
    canvas.drawLine(
      Offset(cx, size.height * 0.74),
      Offset(cx, size.height * 0.34),
      Paint()
        ..color = ReactorGreenPalette.reactor
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      bulbCenter,
      3.1,
      Paint()..color = ReactorGreenPalette.reactorCoreWhite,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MiniEqualizerPainter extends CustomPainter {
  const _MiniEqualizerPainter({required this.samples});

  final List<Measurement<double>> samples;

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 8;
    const gap = 1.8;
    final barW = (size.width - gap * (bars - 1)) / bars;
    final recent = samples.length > bars
        ? samples.sublist(samples.length - bars)
        : samples;

    var maxRate = 1024.0;
    for (final m in recent) {
      if (m.hasValue && m.value! > maxRate) maxRate = m.value!;
    }

    final dim = Paint()..color = ReactorGreenPalette.inactive;
    final lit = Paint()..color = ReactorGreenPalette.reactor;
    final start = bars - recent.length;

    for (var i = 0; i < bars; i++) {
      final x = i * (barW + gap);
      if (i < start) {
        canvas.drawRect(Rect.fromLTWH(x, size.height - 2.5, barW, 2.5), dim);
        continue;
      }
      final m = recent[i - start];
      if (!m.hasValue || m.value! <= 0) {
        canvas.drawRect(Rect.fromLTWH(x, size.height - 2.5, barW, 2.5), dim);
        continue;
      }
      final ratio = (math.log(m.value! + 1) / math.log(maxRate + 1)).clamp(
        0.18,
        1.0,
      );
      final h = (size.height * ratio).clamp(2.5, size.height);
      canvas.drawRect(Rect.fromLTWH(x, size.height - h, barW, h), lit);
    }
  }

  @override
  bool shouldRepaint(covariant _MiniEqualizerPainter oldDelegate) =>
      oldDelegate.samples != samples;
}

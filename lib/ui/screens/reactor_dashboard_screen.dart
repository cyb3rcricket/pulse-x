import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/app_info.dart';
import '../../core/models/metric_status.dart';
import '../../core/models/telemetry_models.dart';
import '../../core/sampling/sampling_coordinator.dart';
import '../../core/settings/app_settings.dart';
import '../../windowing/window_adapter.dart';
import '../components/neural_subsystem_panel.dart';
import '../components/reactor_chassis.dart';
import '../components/reactor_led.dart';
import '../components/reactor_module_panel.dart';
import '../components/reactor_storage_bar.dart';
import '../components/slanted_segmented_meter.dart';
import '../components/telemetry_history_graph.dart';
import '../formatters.dart';
import '../theme/reactor_green_theme.dart';

/// Full Reactor Green dashboard modeled after `1.png`.
///
/// Displays real Linux hardware telemetry and optional local Neural Subsystem
/// status while honoring live [AppSettings] and desktop window capabilities.
class ReactorDashboardScreen extends StatelessWidget {
  const ReactorDashboardScreen({
    super.key,
    required this.coordinator,
    this.settings = AppSettings.defaults,
    this.showWindowButtons = false,
    this.isMaximized = false,
    this.onSwitchToCompact,
    this.onOpenPreferences,
    this.onToggleEfiPreference,
    this.onSelectGpuPreference,
    this.onSelectNetworkPreference,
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
  final VoidCallback? onSwitchToCompact;
  final VoidCallback? onOpenPreferences;
  final ValueChanged<bool>? onToggleEfiPreference;
  final ValueChanged<String?>? onSelectGpuPreference;
  final ValueChanged<String?>? onSelectNetworkPreference;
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
          builder:
              (BuildContext context, TelemetrySnapshot snapshot, Widget? _) {
                final overall = _deriveOverallStatus(snapshot);
                final statusLabel = _overallHeaderLabel(overall);
                final footerSummary = _buildFooterSummary(snapshot, overall);

                return ReactorChassis(
                  glowIntensity: settings.glowIntensity,
                  overallStatus: overall,
                  statusLabel: statusLabel,
                  footerSummary: footerSummary,
                  timestampText: TelemetryFormatters.formatFullTimestamp(
                    snapshot.capturedAt,
                  ),
                  versionLabel: 'PULSE X ${AppInfo.displayVersion}',
                  showWindowButtons: showWindowButtons,
                  isMaximized: isMaximized,
                  onRefresh: () {
                    coordinator.refreshAll();
                  },
                  onToggleCompact: onSwitchToCompact,
                  onOpenPreferences: onOpenPreferences,
                  onMinimize: onMinimize,
                  onToggleMaximize: onToggleMaximize,
                  onClose: onClose,
                  onStartDragMove: onStartDragMove,
                  onStartResizeDrag: onStartResizeDrag,
                  body: LayoutBuilder(
                    builder:
                        (BuildContext context, BoxConstraints constraints) {
                          final wide = constraints.maxWidth >= 760;
                          final gpuHandler =
                              onSelectGpuPreference ?? coordinator.selectGpu;
                          final netHandler =
                              onSelectNetworkPreference ??
                              coordinator.selectNetworkInterface;
                          final efiHandler =
                              onToggleEfiPreference ??
                              coordinator.setIncludeEfiPartitions;
                          final showGraphs = settings.showHistoryGraphs;
                          final historyWindow = Duration(
                            seconds: settings.historyDurationSec,
                          );

                          return SingleChildScrollView(
                            child: wide
                                ? Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Expanded(
                                        flex: 52,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: <Widget>[
                                            _ProcessorModule(
                                              cpu: snapshot.cpu,
                                              history: snapshot.cpuHistory,
                                              windowDuration: historyWindow,
                                              windowEnd: snapshot.capturedAt,
                                              showGraph: showGraphs,
                                            ),
                                            const SizedBox(height: 9),
                                            _MemoryModule(
                                              memory: snapshot.memory,
                                              history: snapshot.memoryHistory,
                                              windowDuration: historyWindow,
                                              windowEnd: snapshot.capturedAt,
                                              showGraph: showGraphs,
                                            ),
                                            const SizedBox(height: 9),
                                            _GraphicsModule(
                                              gpu: snapshot.gpu,
                                              history: snapshot.gpuHistory,
                                              windowDuration: historyWindow,
                                              windowEnd: snapshot.capturedAt,
                                              showGraph: showGraphs,
                                              onSelectDevice: gpuHandler,
                                            ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 9),
                                      Expanded(
                                        flex: 48,
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: <Widget>[
                                            _SystemStatusModule(
                                              snapshot: snapshot,
                                              overall: overall,
                                            ),
                                            const SizedBox(height: 9),
                                            _MassStorageModule(
                                              storage: snapshot.storage,
                                              diskIo: snapshot.diskIo,
                                              selectedMounts: settings
                                                  .selectedStorageMounts,
                                              onToggleEfi: efiHandler,
                                            ),
                                            const SizedBox(height: 9),
                                            _NetworkModule(
                                              network: snapshot.network,
                                              rxHistory:
                                                  snapshot.networkRxHistory,
                                              txHistory:
                                                  snapshot.networkTxHistory,
                                              onSelectInterface: netHandler,
                                            ),
                                            const SizedBox(height: 9),
                                            NeuralSubsystemPanel(
                                              neural: snapshot.neural,
                                              now: snapshot.capturedAt,
                                              initiallyExpanded: settings
                                                  .showExtendedModelDetails,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: <Widget>[
                                      _SystemStatusModule(
                                        snapshot: snapshot,
                                        overall: overall,
                                      ),
                                      const SizedBox(height: 9),
                                      _ProcessorModule(
                                        cpu: snapshot.cpu,
                                        history: snapshot.cpuHistory,
                                        windowDuration: historyWindow,
                                        windowEnd: snapshot.capturedAt,
                                        showGraph: showGraphs,
                                      ),
                                      const SizedBox(height: 9),
                                      _MemoryModule(
                                        memory: snapshot.memory,
                                        history: snapshot.memoryHistory,
                                        windowDuration: historyWindow,
                                        windowEnd: snapshot.capturedAt,
                                        showGraph: showGraphs,
                                      ),
                                      const SizedBox(height: 9),
                                      _GraphicsModule(
                                        gpu: snapshot.gpu,
                                        history: snapshot.gpuHistory,
                                        windowDuration: historyWindow,
                                        windowEnd: snapshot.capturedAt,
                                        showGraph: showGraphs,
                                        onSelectDevice: gpuHandler,
                                      ),
                                      const SizedBox(height: 9),
                                      _MassStorageModule(
                                        storage: snapshot.storage,
                                        diskIo: snapshot.diskIo,
                                        selectedMounts:
                                            settings.selectedStorageMounts,
                                        onToggleEfi: efiHandler,
                                      ),
                                      const SizedBox(height: 9),
                                      _NetworkModule(
                                        network: snapshot.network,
                                        rxHistory: snapshot.networkRxHistory,
                                        txHistory: snapshot.networkTxHistory,
                                        onSelectInterface: netHandler,
                                      ),
                                      const SizedBox(height: 9),
                                      NeuralSubsystemPanel(
                                        neural: snapshot.neural,
                                        now: snapshot.capturedAt,
                                        initiallyExpanded:
                                            settings.showExtendedModelDetails,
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

  MetricStatus _deriveOverallStatus(TelemetrySnapshot s) {
    if (!s.platformSupported) return MetricStatus.unsupported;
    final coreStatuses = <MetricStatus>[
      s.cpu.utilization.status,
      s.memory.status,
      s.storage.status,
      s.systemInfo.status,
    ];
    if (coreStatuses.contains(MetricStatus.error)) return MetricStatus.error;
    if (coreStatuses.contains(MetricStatus.warmingUp)) {
      return MetricStatus.warmingUp;
    }
    if (coreStatuses.contains(MetricStatus.stale)) return MetricStatus.stale;
    if (coreStatuses.contains(MetricStatus.unavailable)) {
      return MetricStatus.unavailable;
    }
    return MetricStatus.valid;
  }

  String _overallHeaderLabel(MetricStatus status) {
    return switch (status) {
      MetricStatus.valid => 'ONLINE',
      MetricStatus.warmingUp => 'WARMING UP',
      MetricStatus.stale => 'STALE',
      MetricStatus.error => 'FAULT',
      MetricStatus.unavailable => 'DEGRADED',
      MetricStatus.unsupported => 'UNSUPPORTED',
    };
  }

  String _buildFooterSummary(TelemetrySnapshot s, MetricStatus overall) {
    final anyServiceEnabled =
        settings.enableOllama ||
        settings.enableHermes ||
        settings.enableTailscale;
    return switch (overall) {
      MetricStatus.valid =>
        anyServiceEnabled
            ? 'Core hardware telemetry live; optional local service monitors enabled.'
            : 'Core hardware telemetry live; optional service monitors disabled.',
      MetricStatus.warmingUp =>
        'Capturing initial telemetry baseline (waiting for next delta sample).',
      MetricStatus.stale => 'Displaying last known hardware readings; one or more collectors are stale.',
      MetricStatus.error =>
        'One or more core telemetry collectors reported an error.',
      MetricStatus.unavailable =>
        'Some core telemetry sensors are currently unavailable.',
      MetricStatus.unsupported =>
        'Platform "${s.platformName}" telemetry is not implemented yet.',
    };
  }
}

class _ProcessorModule extends StatelessWidget {
  const _ProcessorModule({
    required this.cpu,
    required this.history,
    required this.windowDuration,
    required this.windowEnd,
    required this.showGraph,
  });

  final CpuSample cpu;
  final List<Measurement<double>> history;
  final Duration windowDuration;
  final DateTime windowEnd;
  final bool showGraph;

  @override
  Widget build(BuildContext context) {
    final util = cpu.utilization;
    final temp = cpu.temperatureCelsius;
    final clock = cpu.clockFrequencyHz;

    final usageDisplay = util.hasValue
        ? TelemetryFormatters.formatPercent(util.value)
        : TelemetryFormatters.statusLabel(util.status);
    final tempDisplay = (temp != null && temp.hasValue)
        ? TelemetryFormatters.formatTemperatureC(temp.value)
        : 'Unavailable';
    final clockDisplay = (clock != null && clock.hasValue)
        ? TelemetryFormatters.formatFrequencyHz(clock.value)
        : 'Unavailable';

    final detailParts = <String>[
      if (cpu.modelName != null) cpu.modelName!,
      if (cpu.logicalCores != null) '${cpu.logicalCores} threads',
      if (cpu.temperatureSensorLabel != null) cpu.temperatureSensorLabel!,
    ];

    return ReactorModulePanel(
      title: 'Processor',
      trailingBadge: _CompactStatusTag(status: util.status),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 46,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _MetricLine(
                      label: 'CPU USAGE',
                      value: usageDisplay,
                      highlight: util.hasValue,
                    ),
                    const _HairlineDivider(),
                    _MetricLine(
                      label: 'TEMPERATURE',
                      value: tempDisplay,
                      muted: temp == null || !temp.hasValue,
                    ),
                    const _HairlineDivider(),
                    _MetricLine(
                      label: 'CLOCK SPEED',
                      value: clockDisplay,
                      muted: clock == null || !clock.hasValue,
                    ),
                  ],
                ),
              ),
              if (showGraph) ...<Widget>[
                const SizedBox(width: 10),
                Expanded(
                  flex: 54,
                  child: TelemetryHistoryGraph(
                    samples: history,
                    windowDuration: windowDuration,
                    windowEnd: windowEnd,
                    emptyLabel: util.status == MetricStatus.warmingUp
                        ? 'WARMING UP'
                        : null,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          SlantedSegmentedMeter(
            percent: util.value,
            status: util.status,
            semanticsLabel: 'CPU utilization',
          ),
          if (detailParts.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              detailParts.join(' • '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ReactorGreenTypography.mutedNote,
            ),
          ],
        ],
      ),
    );
  }
}

class _MemoryModule extends StatelessWidget {
  const _MemoryModule({
    required this.memory,
    required this.history,
    required this.windowDuration,
    required this.windowEnd,
    required this.showGraph,
  });

  final MemorySample memory;
  final List<Measurement<double>> history;
  final Duration windowDuration;
  final DateTime windowEnd;
  final bool showGraph;

  @override
  Widget build(BuildContext context) {
    final pct = memory.usedPercent;
    final usageDisplay = pct.hasValue
        ? TelemetryFormatters.formatPercent(pct.value)
        : TelemetryFormatters.statusLabel(memory.status);

    final swapLine = memory.swapTotalBytes == null
        ? 'Swap: Unavailable'
        : memory.swapDisabled
        ? 'Swap: Disabled (0 B)'
        : 'Swap: ${TelemetryFormatters.formatBytesIec(memory.swapUsedBytes)} / '
              '${TelemetryFormatters.formatBytesIec(memory.swapTotalBytes)} '
              '(${TelemetryFormatters.formatPercent(memory.swapPercent)})';

    final swapIn = memory.swapInPagesPerSec;
    final swapOut = memory.swapOutPagesPerSec;
    final swapActivity =
        (swapIn != null &&
            swapOut != null &&
            swapIn.hasValue &&
            swapOut.hasValue)
        ? ' • I/O ${swapIn.value!.toStringAsFixed(0)}/${swapOut.value!.toStringAsFixed(0)} pg/s'
        : '';

    return ReactorModulePanel(
      title: 'Physical Memory',
      trailingBadge: _CompactStatusTag(status: memory.status),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 46,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _MetricLine(
                      label: 'USED',
                      value: TelemetryFormatters.formatBytesIec(
                        memory.usedBytes,
                      ),
                      highlight: memory.status == MetricStatus.valid,
                    ),
                    const _HairlineDivider(),
                    _MetricLine(
                      label: 'AVAILABLE',
                      value: TelemetryFormatters.formatBytesIec(
                        memory.availableBytes,
                      ),
                    ),
                    const _HairlineDivider(),
                    _MetricLine(
                      label: 'TOTAL',
                      value: TelemetryFormatters.formatBytesIec(
                        memory.totalBytes,
                      ),
                    ),
                    const _HairlineDivider(),
                    _MetricLine(
                      label: 'USAGE',
                      value: usageDisplay,
                      highlight: pct.hasValue,
                    ),
                  ],
                ),
              ),
              if (showGraph) ...<Widget>[
                const SizedBox(width: 10),
                Expanded(
                  flex: 54,
                  child: TelemetryHistoryGraph(
                    samples: history,
                    windowDuration: windowDuration,
                    windowEnd: windowEnd,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          SlantedSegmentedMeter(
            percent: pct.value,
            status: memory.status,
            semanticsLabel: 'Memory utilization',
          ),
          const SizedBox(height: 4),
          Text(
            '$swapLine$swapActivity',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ReactorGreenTypography.mutedNote,
          ),
        ],
      ),
    );
  }
}

class _GraphicsModule extends StatelessWidget {
  const _GraphicsModule({
    required this.gpu,
    required this.history,
    required this.windowDuration,
    required this.windowEnd,
    required this.showGraph,
    required this.onSelectDevice,
  });

  final GpuSample gpu;
  final List<Measurement<double>> history;
  final Duration windowDuration;
  final DateTime windowEnd;
  final bool showGraph;
  final ValueChanged<String?> onSelectDevice;

  @override
  Widget build(BuildContext context) {
    final device = gpu.selectedDevice;
    final util = device?.utilization;
    final temp = device?.temperatureCelsius;

    final utilDisplay = (util != null && util.hasValue)
        ? TelemetryFormatters.formatPercent(util.value)
        : TelemetryFormatters.statusLabel(
            util?.status ?? device?.status ?? gpu.status,
          );

    final tempDisplay = (temp != null && temp.hasValue)
        ? TelemetryFormatters.formatTemperatureC(temp.value)
        : 'Unavailable';

    final vramDisplay =
        (device?.vramUsedBytes != null && device?.vramTotalBytes != null)
        ? '${TelemetryFormatters.formatBytesIec(device!.vramUsedBytes)} / '
              '${TelemetryFormatters.formatBytesIec(device.vramTotalBytes)}'
        : 'Unavailable';

    final vramTitle = device?.isIntegrated == true ? 'SHARED / UMA' : 'VRAM';

    Widget? headerAction;
    if (gpu.devices.length > 1 && device != null) {
      final idx = gpu.devices.indexWhere((d) => d.id == device.id);
      final nextIdx = (idx + 1) % gpu.devices.length;
      headerAction = Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _MetallicChipButton(
            label: 'GPU ${idx + 1}/${gpu.devices.length}',
            tooltip: 'Switch discovered graphics device',
            onPressed: () => onSelectDevice(gpu.devices[nextIdx].id),
          ),
          const SizedBox(width: 6),
          _CompactStatusTag(status: device.status),
        ],
      );
    } else {
      headerAction = _CompactStatusTag(status: device?.status ?? gpu.status);
    }

    return ReactorModulePanel(
      title: 'Graphics Core',
      trailingBadge: headerAction,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 46,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _MetricLine(
                      label: 'GPU USAGE',
                      value: utilDisplay,
                      highlight: util != null && util.hasValue,
                      muted: util == null || !util.hasValue,
                    ),
                    const _HairlineDivider(),
                    _MetricLine(
                      label: 'TEMPERATURE',
                      value: tempDisplay,
                      muted: temp == null || !temp.hasValue,
                    ),
                    const _HairlineDivider(),
                    _MetricLine(
                      label: vramTitle,
                      value: vramDisplay,
                      muted: device?.vramTotalBytes == null,
                    ),
                  ],
                ),
              ),
              if (showGraph) ...<Widget>[
                const SizedBox(width: 10),
                Expanded(
                  flex: 54,
                  child: TelemetryHistoryGraph(
                    samples: history,
                    windowDuration: windowDuration,
                    windowEnd: windowEnd,
                    emptyLabel: device == null ? 'NO GPU TELEMETRY' : null,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          SlantedSegmentedMeter(
            percent: util?.value,
            status: util?.status ?? gpu.status,
            semanticsLabel: 'GPU utilization',
          ),
          const SizedBox(height: 4),
          Text(
            device != null
                ? '${device.name} • ${device.driver} • ${device.vramLabel}'
                : (gpu.diagnostic ?? 'No GPU telemetry available'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ReactorGreenTypography.mutedNote,
          ),
        ],
      ),
    );
  }
}

class _SystemStatusModule extends StatelessWidget {
  const _SystemStatusModule({required this.snapshot, required this.overall});

  final TelemetrySnapshot snapshot;
  final MetricStatus overall;

  @override
  Widget build(BuildContext context) {
    final sys = snapshot.systemInfo;
    final peripheralsDegraded =
        snapshot.gpu.status == MetricStatus.error ||
        snapshot.gpu.status == MetricStatus.unavailable ||
        snapshot.network.status == MetricStatus.error ||
        snapshot.network.status == MetricStatus.unavailable;
    final conditionText = switch (overall) {
      MetricStatus.valid =>
        peripheralsDegraded
            ? 'Core Live (Peripheral Partial)'
            : 'Core Nominal (Live)',
      MetricStatus.warmingUp => 'Warming Up',
      MetricStatus.stale => 'Stale Readings',
      MetricStatus.error => 'Collector Fault',
      MetricStatus.unavailable => 'Partial Data',
      MetricStatus.unsupported => 'Unsupported Platform',
    };

    return ReactorModulePanel(
      title: 'Hostname / System Status',
      trailingBadge: _CompactStatusTag(status: sys.status),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _InfoRow(
                  label: 'HOSTNAME',
                  value: sys.hostname ?? 'Unavailable',
                ),
                const _HairlineDivider(),
                _InfoRow(
                  label: 'OPERATING SYSTEM',
                  value: sys.osName != null && sys.kernelVersion != null
                      ? '${sys.osName} (${sys.kernelVersion})'
                      : (sys.osName ?? 'Unavailable'),
                ),
                const _HairlineDivider(),
                _InfoRow(
                  label: 'UPTIME',
                  value: sys.uptime.hasValue
                      ? TelemetryFormatters.formatUptime(sys.uptime.value)
                      : TelemetryFormatters.statusLabel(sys.uptime.status),
                ),
                const _HairlineDivider(),
                _InfoRow(label: 'SYSTEM CONDITION', value: conditionText),
              ],
            ),
          ),
          const SizedBox(width: 10),
          const RepaintBoundary(
            child: SizedBox(
              width: 34,
              height: 82,
              child: CustomPaint(painter: _SideVentPlatePainter()),
            ),
          ),
        ],
      ),
    );
  }
}

class _MassStorageModule extends StatelessWidget {
  const _MassStorageModule({
    required this.storage,
    required this.diskIo,
    required this.selectedMounts,
    required this.onToggleEfi,
  });

  final StorageSample storage;
  final DiskIoSample diskIo;
  final List<String> selectedMounts;
  final ValueChanged<bool> onToggleEfi;

  @override
  Widget build(BuildContext context) {
    final hasSelectionFilter = selectedMounts.isNotEmpty;
    final visibleVolumes = hasSelectionFilter
        ? storage.volumes
              .where((v) => selectedMounts.contains(v.mountPoint))
              .toList()
        : storage.volumes;
    final volumesToShow = visibleVolumes;
    final emptyMessage = (hasSelectionFilter && storage.volumes.isNotEmpty)
        ? 'Selected storage volume(s) not currently mounted (${selectedMounts.join(', ')})'
        : (storage.diagnostic ??
              TelemetryFormatters.statusLabel(storage.status));
    final readDisplay = diskIo.readBytesPerSec.hasValue
        ? TelemetryFormatters.formatRateBytesPerSec(
            diskIo.readBytesPerSec.value,
          )
        : TelemetryFormatters.statusLabel(diskIo.readBytesPerSec.status);
    final writeDisplay = diskIo.writeBytesPerSec.hasValue
        ? TelemetryFormatters.formatRateBytesPerSec(
            diskIo.writeBytesPerSec.value,
          )
        : TelemetryFormatters.statusLabel(diskIo.writeBytesPerSec.status);

    return ReactorModulePanel(
      title: 'Mass Storage',
      trailingBadge: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _MetallicChipButton(
            label: storage.includeEfiPartitions ? 'EFI: ON' : 'EFI: OFF',
            tooltip: 'Toggle EFI boot partition visibility',
            onPressed: () => onToggleEfi(!storage.includeEfiPartitions),
          ),
          const SizedBox(width: 6),
          _CompactStatusTag(status: storage.status),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (volumesToShow.isEmpty)
            Text(emptyMessage, style: ReactorGreenTypography.mutedNote)
          else
            for (var i = 0; i < volumesToShow.length; i++) ...<Widget>[
              if (i > 0) const _HairlineDivider(),
              ReactorStorageRow(volume: volumesToShow[i]),
            ],
          const _HairlineDivider(),
          Row(
            children: <Widget>[
              ReactorLed(
                status: diskIo.isActive
                    ? MetricStatus.valid
                    : MetricStatus.unavailable,
                size: 13,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'DISK I/O (${diskIo.devices.isEmpty ? 'none' : diskIo.devices.join(', ')})  '
                  'R: $readDisplay  W: $writeDisplay',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ReactorGreenTypography.mutedNote.copyWith(
                    color: diskIo.isActive
                        ? ReactorGreenPalette.text
                        : ReactorGreenPalette.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NetworkModule extends StatelessWidget {
  const _NetworkModule({
    required this.network,
    required this.rxHistory,
    required this.txHistory,
    required this.onSelectInterface,
  });

  final NetworkSample network;
  final List<Measurement<double>> rxHistory;
  final List<Measurement<double>> txHistory;
  final ValueChanged<String?> onSelectInterface;

  @override
  Widget build(BuildContext context) {
    final rxDisplay = network.rxBytesPerSec.hasValue
        ? TelemetryFormatters.formatRateBytesPerSec(network.rxBytesPerSec.value)
        : TelemetryFormatters.statusLabel(network.rxBytesPerSec.status);
    final txDisplay = network.txBytesPerSec.hasValue
        ? TelemetryFormatters.formatRateBytesPerSec(network.txBytesPerSec.value)
        : TelemetryFormatters.statusLabel(network.txBytesPerSec.status);

    Widget? ifaceTag;
    if (network.interfaceName != null) {
      if (network.availableInterfaces.length > 1) {
        final idx = network.availableInterfaces.indexOf(network.interfaceName!);
        final nextIdx = (idx + 1) % network.availableInterfaces.length;
        ifaceTag = _MetallicChipButton(
          label: network.interfaceName!,
          tooltip: 'Switch monitored network interface',
          onPressed: () =>
              onSelectInterface(network.availableInterfaces[nextIdx]),
        );
      } else {
        ifaceTag = Text(
          network.interfaceName!,
          style: ReactorGreenTypography.mutedNote.copyWith(
            color: ReactorGreenPalette.displayDeep,
            fontWeight: FontWeight.w800,
          ),
        );
      }
    }

    return ReactorModulePanel(
      title: 'Network Activity',
      trailingBadge: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (ifaceTag != null) ...<Widget>[ifaceTag, const SizedBox(width: 6)],
          _CompactStatusTag(status: network.status),
        ],
      ),
      child: Row(
        children: <Widget>[
          RepaintBoundary(
            child: SizedBox(
              width: 38,
              height: 38,
              child: CustomPaint(
                painter: _SignalIconPainter(
                  active: network.status == MetricStatus.valid,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _MetricLine(
                        label: 'RX / DOWNLINK',
                        value: rxDisplay,
                        highlight: network.rxBytesPerSec.hasValue,
                        muted: !network.rxBytesPerSec.hasValue,
                      ),
                    ),
                    const SizedBox(width: 10),
                    RepaintBoundary(
                      child: SizedBox(
                        width: 68,
                        height: 16,
                        child: CustomPaint(
                          painter: _LiveEqualizerPainter(samples: rxHistory),
                        ),
                      ),
                    ),
                  ],
                ),
                const _HairlineDivider(),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _MetricLine(
                        label: 'TX / UPLINK',
                        value: txDisplay,
                        highlight: network.txBytesPerSec.hasValue,
                        muted: !network.txBytesPerSec.hasValue,
                      ),
                    ),
                    const SizedBox(width: 10),
                    RepaintBoundary(
                      child: SizedBox(
                        width: 68,
                        height: 16,
                        child: CustomPaint(
                          painter: _LiveEqualizerPainter(samples: txHistory),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricLine extends StatelessWidget {
  const _MetricLine({
    required this.label,
    required this.value,
    this.highlight = false,
    this.muted = false,
  });

  final String label;
  final String value;
  final bool highlight;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final maxValueWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth * 0.72
            : double.infinity;
        return Row(
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ReactorGreenTypography.metricLabel,
              ),
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxValueWidth),
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: muted
                    ? ReactorGreenTypography.mutedNote
                    : highlight
                    ? ReactorGreenTypography.metricValue
                    : ReactorGreenTypography.metricValueCompact,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 148,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ReactorGreenTypography.metricLabel,
          ),
        ),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ReactorGreenTypography.metricValueCompact,
          ),
        ),
      ],
    );
  }
}

class _HairlineDivider extends StatelessWidget {
  const _HairlineDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3.5),
      height: 1,
      color: ReactorGreenPalette.grid.withValues(alpha: 0.55),
    );
  }
}

class _MetallicChipButton extends StatelessWidget {
  const _MetallicChipButton({
    required this.label,
    required this.tooltip,
    required this.onPressed,
  });

  final String label;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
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
              label,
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

class _CompactStatusTag extends StatelessWidget {
  const _CompactStatusTag({required this.status});

  final MetricStatus status;

  @override
  Widget build(BuildContext context) {
    final Color color = switch (status) {
      MetricStatus.valid => ReactorGreenPalette.reactor,
      MetricStatus.warmingUp ||
      MetricStatus.stale => ReactorGreenPalette.warning,
      MetricStatus.error => ReactorGreenPalette.critical,
      MetricStatus.unavailable ||
      MetricStatus.unsupported => ReactorGreenPalette.muted,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: ReactorGreenPalette.displayDeep,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: color.withValues(alpha: 0.7), width: 0.9),
      ),
      child: Text(
        TelemetryFormatters.statusLabel(status),
        style: TextStyle(
          color: color,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _SideVentPlatePainter extends CustomPainter {
  const _SideVentPlatePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(8, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..lineTo(0, 14)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF1F2B1E), Color(0xFF0C140B)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = ReactorGreenPalette.reactorSecondary.withValues(alpha: 0.5),
    );

    final slitPaint = Paint()
      ..color = ReactorGreenPalette.metalDeepShadow
      ..strokeWidth = 2.0;
    for (var i = 0; i < 3; i++) {
      final x = 9.0 + i * 7.5;
      canvas.drawLine(
        Offset(x + 6, size.height * 0.34),
        Offset(x, size.height * 0.68),
        slitPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SignalIconPainter extends CustomPainter {
  const _SignalIconPainter({required this.active});

  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.44);
    final color = active
        ? ReactorGreenPalette.reactor
        : ReactorGreenPalette.muted.withValues(alpha: 0.7);
    final arcPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;

    for (final r in const <double>[6.0, 11.0, 16.0]) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        -2.4,
        1.1,
        false,
        arcPaint,
      );
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        -0.7,
        1.1,
        false,
        arcPaint,
      );
    }
    canvas.drawCircle(
      center,
      2.4,
      Paint()..color = active ? ReactorGreenPalette.reactorCoreWhite : color,
    );
    canvas.drawLine(
      Offset(center.dx, center.dy + 2),
      Offset(center.dx, size.height - 4),
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _SignalIconPainter oldDelegate) =>
      oldDelegate.active != active;
}

class _LiveEqualizerPainter extends CustomPainter {
  const _LiveEqualizerPainter({required this.samples});

  final List<Measurement<double>> samples;

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 12;
    const gap = 2.0;
    final barW = (size.width - gap * (bars - 1)) / bars;

    final recent = samples.length > bars
        ? samples.sublist(samples.length - bars)
        : samples;

    var maxRate = 1024.0; // Minimum 1 KiB/s scale floor
    for (final m in recent) {
      if (m.hasValue && m.value! > maxRate) {
        maxRate = m.value!;
      }
    }

    final dimPaint = Paint()..color = ReactorGreenPalette.inactive;
    final litPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          ReactorGreenPalette.reactorCoreWhite,
          ReactorGreenPalette.reactor,
          ReactorGreenPalette.reactorSecondary,
        ],
      ).createShader(Offset.zero & size);

    final startSlot = bars - recent.length;
    for (var i = 0; i < bars; i++) {
      final x = i * (barW + gap);
      if (i < startSlot) {
        canvas.drawRect(Rect.fromLTWH(x, size.height - 3, barW, 3), dimPaint);
        continue;
      }
      final m = recent[i - startSlot];
      if (!m.hasValue || m.value! <= 0) {
        canvas.drawRect(Rect.fromLTWH(x, size.height - 3, barW, 3), dimPaint);
        continue;
      }
      // Log-scaled visual height so both KiB/s and MiB/s activity are visible.
      final ratio = (math.log(m.value! + 1) / math.log(maxRate + 1)).clamp(
        0.15,
        1.0,
      );
      final h = (size.height * ratio).clamp(3.0, size.height);
      canvas.drawRect(Rect.fromLTWH(x, size.height - h, barW, h), litPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _LiveEqualizerPainter oldDelegate) =>
      oldDelegate.samples != samples;
}

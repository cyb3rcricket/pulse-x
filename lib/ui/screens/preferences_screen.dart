import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_info.dart';
import '../../core/models/metric_status.dart';
import '../../core/models/telemetry_models.dart';
import '../../core/settings/app_settings.dart';
import '../../core/settings/settings_controller.dart';
import '../../windowing/autostart_adapter.dart';
import '../../windowing/window_adapter.dart';
import '../components/reactor_chassis.dart';
import '../components/reactor_module_panel.dart';
import '../formatters.dart';
import '../theme/reactor_green_theme.dart';

enum _PrefsTab { appearance, monitoring, integrations, desktop, about }

/// Reactor Green Preferences interface organized into Appearance, Monitoring,
/// Integrations, Desktop, and About categories.
///
/// Unsupported desktop/Wayland capabilities are explicitly disabled and
/// documented rather than presenting nonfunctional controls.
class PreferencesScreen extends StatefulWidget {
  const PreferencesScreen({
    super.key,
    required this.settingsController,
    required this.snapshot,
    this.snapshotListenable,
    required this.capabilities,
    required this.autostartAdapter,
    required this.showWindowButtons,
    required this.isMaximized,
    required this.onClosePreferences,
    required this.onRefresh,
    this.onMinimize,
    this.onToggleMaximize,
    this.onCloseWindow,
    this.onStartDragMove,
    this.onStartResizeDrag,
  });

  final SettingsController settingsController;
  final TelemetrySnapshot snapshot;
  final ValueListenable<TelemetrySnapshot>? snapshotListenable;
  final WindowCapabilities capabilities;
  final AutostartAdapter autostartAdapter;
  final bool showWindowButtons;
  final bool isMaximized;
  final VoidCallback onClosePreferences;
  final VoidCallback onRefresh;
  final VoidCallback? onMinimize;
  final VoidCallback? onToggleMaximize;
  final VoidCallback? onCloseWindow;
  final VoidCallback? onStartDragMove;
  final ValueChanged<WindowResizeEdge>? onStartResizeDrag;

  @override
  State<PreferencesScreen> createState() => _PreferencesScreenState();
}

class _PreferencesScreenState extends State<PreferencesScreen> {
  _PrefsTab _activeTab = _PrefsTab.appearance;
  String? _statusMessage;
  bool _autostartBusy = false;

  @override
  void initState() {
    super.initState();
    _reconcileAutostartState();
  }

  Future<void> _reconcileAutostartState() async {
    if (!widget.autostartAdapter.isSupported) return;
    final actualEnabled = await widget.autostartAdapter.isEnabled(
      verifyExecutableExists: true,
    );
    if (!mounted) return;
    final current = widget.settingsController.value;
    if (current.launchAtLogin != actualEnabled) {
      await widget.settingsController.update(
        current.copyWith(launchAtLogin: actualEnabled),
      );
      if (mounted && !actualEnabled) {
        setState(
          () => _statusMessage = 'Launch-at-login entry was missing or obsolete; preference reconciled.',
        );
      }
    }
  }

  Widget _buildWithSnapshot(AppSettings s, TelemetrySnapshot currentSnapshot) {
    return ReactorChassis(
      glowIntensity: s.glowIntensity,
      overallStatus: MetricStatus.valid,
      statusLabel: 'CONFIG',
      footerSummary:
          _statusMessage ??
          'Preferences are validated locally and stored without secrets.',
      timestampText: TelemetryFormatters.formatFullTimestamp(
        currentSnapshot.capturedAt,
      ),
      versionLabel: 'PULSE X ${AppInfo.displayVersion}',
      showWindowButtons: widget.showWindowButtons,
      isMaximized: widget.isMaximized,
      onRefresh: widget.onRefresh,
      onMinimize: widget.onMinimize,
      onToggleMaximize: widget.onToggleMaximize,
      onClose: widget.onCloseWindow,
      onStartDragMove: widget.onStartDragMove,
      onStartResizeDrag: widget.onStartResizeDrag,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _TabStrip(
            active: _activeTab,
            onSelect: (tab) => setState(() => _activeTab = tab),
            onBack: widget.onClosePreferences,
          ),
          const SizedBox(height: 8),
          Expanded(
            child: SingleChildScrollView(
              child: switch (_activeTab) {
                _PrefsTab.appearance => _buildAppearanceTab(s),
                _PrefsTab.monitoring => _buildMonitoringTab(s, currentSnapshot),
                _PrefsTab.integrations => _buildIntegrationsTab(s),
                _PrefsTab.desktop => _buildDesktopTab(s),
                _PrefsTab.about => _buildAboutTab(currentSnapshot),
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF040704),
      body: SafeArea(
        child: ValueListenableBuilder<AppSettings>(
          valueListenable: widget.settingsController.settings,
          builder: (BuildContext context, AppSettings s, Widget? _) {
            final listenable = widget.snapshotListenable;
            if (listenable != null) {
              return ValueListenableBuilder<TelemetrySnapshot>(
                valueListenable: listenable,
                builder: (BuildContext context, TelemetrySnapshot snap, _) {
                  return _buildWithSnapshot(s, snap);
                },
              );
            }
            return _buildWithSnapshot(s, widget.snapshot);
          },
        ),
      ),
    );
  }

  Widget _buildAppearanceTab(AppSettings s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ReactorModulePanel(
          title: 'Appearance & Visual Identity',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _ToggleSettingRow(
                label: 'Start in compact mode',
                subtitle: 'Launch in horizontal windowshade mode (2.png)',
                value: s.startInCompactMode,
                onChanged: (v) => _update(s.copyWith(startInCompactMode: v)),
              ),
              _ToggleSettingRow(
                label: 'Integrated custom window chrome',
                subtitle: widget.capabilities.canCustomChrome
                    ? 'Use sculpted Reactor Green window controls; disable for native OS title bar'
                    : 'Not supported on this host; native title bar active',
                value: s.useCustomWindowChrome,
                enabled: widget.capabilities.canCustomChrome,
                onChanged: (v) => _update(s.copyWith(useCustomWindowChrome: v)),
              ),
              _SliderSettingRow(
                label: 'Interface scale',
                valueLabel: '${(s.uiScale * 100).round()}%',
                value: s.uiScale,
                min: 0.85,
                max: 1.50,
                divisions: 13,
                onChanged: (v) => _update(s.copyWith(uiScale: v)),
              ),
              _SliderSettingRow(
                label: 'Reactor glow intensity',
                valueLabel: '${(s.glowIntensity * 100).round()}%',
                value: s.glowIntensity,
                min: 0.0,
                max: 1.0,
                divisions: 10,
                onChanged: (v) => _update(s.copyWith(glowIntensity: v)),
              ),
              _ToggleSettingRow(
                label: 'Show historical graphs',
                subtitle: 'Display rolling 0–100% history graphs in full and compact modes',
                value: s.showHistoryGraphs,
                onChanged: (v) => _update(s.copyWith(showHistoryGraphs: v)),
              ),
              _ToggleSettingRow(
                label: 'Optional animation effects',
                subtitle: 'Off by default to keep idle CPU/GPU overhead low',
                value: s.enableAnimations,
                onChanged: (v) => _update(s.copyWith(enableAnimations: v)),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: _ActionButton(
                  label: 'RESTORE APPEARANCE DEFAULTS',
                  onPressed: () async {
                    await widget.settingsController.resetAppearance();
                    if (mounted) {
                      setState(
                        () => _statusMessage =
                            'Appearance settings restored to defaults.',
                      );
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        ReactorModulePanel(
          title: 'Compact Mode Visible Metrics',
          child: Wrap(
            spacing: 14,
            runSpacing: 6,
            children: <Widget>[
              _CompactCheck(
                label: 'CPU',
                value: s.compactShowCpu,
                onChanged: (v) => _update(s.copyWith(compactShowCpu: v)),
              ),
              _CompactCheck(
                label: 'RAM',
                value: s.compactShowRam,
                onChanged: (v) => _update(s.copyWith(compactShowRam: v)),
              ),
              _CompactCheck(
                label: 'GPU / VRAM',
                value: s.compactShowGpu,
                onChanged: (v) => _update(s.copyWith(compactShowGpu: v)),
              ),
              _CompactCheck(
                label: 'Temp',
                value: s.compactShowTemp,
                onChanged: (v) => _update(s.copyWith(compactShowTemp: v)),
              ),
              _CompactCheck(
                label: 'Network',
                value: s.compactShowNetwork,
                onChanged: (v) => _update(s.copyWith(compactShowNetwork: v)),
              ),
              _CompactCheck(
                label: 'Neural AI',
                value: s.compactShowNeural,
                onChanged: (v) => _update(s.copyWith(compactShowNeural: v)),
              ),
              _CompactCheck(
                label: 'Uptime',
                value: s.compactShowUptime,
                onChanged: (v) => _update(s.copyWith(compactShowUptime: v)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMonitoringTab(AppSettings s, TelemetrySnapshot currentSnapshot) {
    final gpus = currentSnapshot.gpu.devices;
    final ifaces = currentSnapshot.network.availableInterfaces;
    final volumes = currentSnapshot.storage.volumes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ReactorModulePanel(
          title: 'Sampling Intervals & History',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  const Text(
                    'PRESETS:',
                    style: ReactorGreenTypography.metricLabel,
                  ),
                  _ActionButton(
                    label: 'LIVE (1s / 2s)',
                    onPressed: () {
                      _update(
                        s.copyWith(
                          coreIntervalSec: 1,
                          gpuIntervalSec: 2,
                          tempIntervalSec: 5,
                          storageIntervalSec: 10,
                          serviceIntervalSec: 10,
                        ),
                      );
                      setState(
                        () => _statusMessage = 'Applied Live refresh preset (1s core / 2s GPU / 10s storage & services).',
                      );
                    },
                  ),
                  _ActionButton(
                    label: 'ECONOMY (3s / 5s)',
                    onPressed: () {
                      _update(
                        s.copyWith(
                          coreIntervalSec: 3,
                          gpuIntervalSec: 5,
                          tempIntervalSec: 10,
                          storageIntervalSec: 30,
                          serviceIntervalSec: 30,
                        ),
                      );
                      setState(
                        () => _statusMessage = 'Applied Economy refresh preset (3s core / 5s GPU / 30s storage & services) for lower idle CPU.',
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _SliderSettingRow(
                label: 'Core telemetry interval (CPU / RAM / Net)',
                valueLabel: '${s.coreIntervalSec} s',
                value: s.coreIntervalSec.toDouble(),
                min: 1,
                max: 30,
                divisions: 29,
                onChanged: (v) =>
                    _update(s.copyWith(coreIntervalSec: v.round())),
              ),
              _SliderSettingRow(
                label: 'GPU & Disk I/O interval',
                valueLabel: '${s.gpuIntervalSec} s',
                value: s.gpuIntervalSec.toDouble(),
                min: 1,
                max: 30,
                divisions: 29,
                onChanged: (v) =>
                    _update(s.copyWith(gpuIntervalSec: v.round())),
              ),
              _SliderSettingRow(
                label: 'Temperature & clock sensor interval',
                valueLabel: '${s.tempIntervalSec} s',
                value: s.tempIntervalSec.toDouble(),
                min: 1,
                max: 60,
                divisions: 59,
                onChanged: (v) =>
                    _update(s.copyWith(tempIntervalSec: v.round())),
              ),
              _SliderSettingRow(
                label: 'Storage capacity interval',
                valueLabel: '${s.storageIntervalSec} s',
                value: s.storageIntervalSec.toDouble(),
                min: 5,
                max: 120,
                divisions: 23,
                onChanged: (v) =>
                    _update(s.copyWith(storageIntervalSec: v.round())),
              ),
              _SliderSettingRow(
                label: 'Optional service polling interval',
                valueLabel: '${s.serviceIntervalSec} s',
                value: s.serviceIntervalSec.toDouble(),
                min: 5,
                max: 120,
                divisions: 23,
                onChanged: (v) =>
                    _update(s.copyWith(serviceIntervalSec: v.round())),
              ),
              _SliderSettingRow(
                label: 'Rolling graph history duration',
                valueLabel: '${s.historyDurationSec} s',
                value: s.historyDurationSec.toDouble(),
                min: 15,
                max: 300,
                divisions: 19,
                onChanged: (v) =>
                    _update(s.copyWith(historyDurationSec: v.round())),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        ReactorModulePanel(
          title: 'Device & Volume Selection',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _ChoiceRow(
                label: 'Preferred GPU',
                options: <({String? id, String label})>[
                  (id: null, label: 'Auto (discrete first)'),
                  for (final g in gpus)
                    (id: g.id, label: '${g.name} (${g.id})'),
                ],
                selectedId: s.preferredGpuId,
                onSelected: (id) => _update(
                  id == null
                      ? s.copyWith(clearPreferredGpu: true)
                      : s.copyWith(preferredGpuId: id),
                ),
              ),
              const SizedBox(height: 8),
              _ChoiceRow(
                label: 'Preferred network interface',
                options: <({String? id, String label})>[
                  (id: null, label: 'Auto (active physical link)'),
                  for (final n in ifaces) (id: n, label: n),
                ],
                selectedId: s.preferredNetworkInterface,
                onSelected: (id) => _update(
                  id == null
                      ? s.copyWith(clearPreferredNetwork: true)
                      : s.copyWith(preferredNetworkInterface: id),
                ),
              ),
              const SizedBox(height: 8),
              _ToggleSettingRow(
                label: 'Include EFI boot partitions',
                subtitle: 'Off by default to keep storage focused on system & data volumes',
                value: s.includeEfiPartitions,
                onChanged: (v) => _update(s.copyWith(includeEfiPartitions: v)),
              ),
              if (volumes.isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                const Text(
                  'VISIBLE STORAGE VOLUMES (leave all checked for automatic discovery)',
                  style: ReactorGreenTypography.mutedNote,
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: <Widget>[
                    for (final v in volumes)
                      _CompactCheck(
                        label: '${v.mountPoint} (${v.filesystemType})',
                        value:
                            s.selectedStorageMounts.isEmpty ||
                            s.selectedStorageMounts.contains(v.mountPoint),
                        onChanged: (checked) {
                          final allMounts = volumes
                              .map((vol) => vol.mountPoint)
                              .toSet();
                          final current = s.selectedStorageMounts.isEmpty
                              ? Set<String>.from(allMounts)
                              : Set<String>.from(s.selectedStorageMounts);
                          if (checked) {
                            current.add(v.mountPoint);
                          } else if (current.length > 1) {
                            current.remove(v.mountPoint);
                          }
                          final nextList = current.containsAll(allMounts)
                              ? const <String>[]
                              : current.toList();
                          _update(s.copyWith(selectedStorageMounts: nextList));
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildIntegrationsTab(AppSettings s) {
    return ReactorModulePanel(
      title: 'Optional Local Service Integrations (Read-Only)',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _ToggleSettingRow(
            label: 'Enable Ollama monitoring',
            subtitle: 'Loopback-only HTTP metadata (/api/ps, /api/tags, /api/version). Disabling stops polling immediately.',
            value: s.enableOllama,
            onChanged: (v) => _update(s.copyWith(enableOllama: v)),
          ),
          _ToggleSettingRow(
            label: 'Enable Hermes Agent monitoring',
            subtitle: 'Read-only `hermes gateway` status checks; never reads credentials or conversations.',
            value: s.enableHermes,
            onChanged: (v) => _update(s.copyWith(enableHermes: v)),
          ),
          _ToggleSettingRow(
            label: 'Enable Tailscale monitoring',
            subtitle: 'Read-only `tailscale status --json`; IP addresses, account IDs, and peers remain hidden.',
            value: s.enableTailscale,
            onChanged: (v) => _update(s.copyWith(enableTailscale: v)),
          ),
          _ToggleSettingRow(
            label: 'Show extended model details by default',
            subtitle: 'Automatically expand the Neural Subsystem details drawer in full mode',
            value: s.showExtendedModelDetails,
            onChanged: (v) => _update(s.copyWith(showExtendedModelDetails: v)),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopTab(AppSettings s) {
    final caps = widget.capabilities;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ReactorModulePanel(
          title:
              'Desktop & Window Capabilities (${caps.platformName} / ${caps.sessionType})',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _ToggleSettingRow(
                label: 'Remember window size',
                subtitle: 'Restore full and compact window dimensions across restarts',
                value: s.rememberWindowSize,
                enabled: caps.canResize,
                onChanged: (v) => _update(s.copyWith(rememberWindowSize: v)),
              ),
              _ToggleSettingRow(
                label: 'Remember window position',
                subtitle: caps.canPosition
                    ? 'Window position restoration is not yet implemented in this release'
                    : (caps.positionReason ??
                          'Unsupported on this desktop session'),
                value: false,
                enabled: false,
                onChanged: (_) {},
              ),
              _ToggleSettingRow(
                label: 'Always-on-top mode',
                subtitle: caps.canAlwaysOnTop
                    ? 'Keep Pulse X above ordinary desktop windows'
                    : (caps.alwaysOnTopReason ??
                          'Unsupported on this desktop session'),
                value: caps.canAlwaysOnTop && s.alwaysOnTop,
                enabled: caps.canAlwaysOnTop,
                onChanged: (v) => _update(s.copyWith(alwaysOnTop: v)),
              ),
              _ToggleSettingRow(
                label: 'Window transparency / opacity',
                subtitle: caps.canTransparency
                    ? 'Adjust compositor window transparency'
                    : (caps.transparencyReason ??
                          'Unsupported on this desktop session'),
                value: false,
                enabled: caps.canTransparency,
                onChanged: (_) {},
              ),
              _ToggleSettingRow(
                label: 'System tray integration',
                subtitle: caps.canSystemTray
                    ? 'Minimize Pulse X to system tray icon'
                    : (caps.systemTrayReason ??
                          'Unsupported on this desktop session'),
                value: caps.canSystemTray && s.minimizeToTray,
                enabled: caps.canSystemTray,
                onChanged: (v) => _update(s.copyWith(minimizeToTray: v)),
              ),
              _ToggleSettingRow(
                label: 'Launch at login (opt-in)',
                subtitle: widget.autostartAdapter.isSupported
                    ? 'Creates/removes user-level ~/.config/autostart/pulse-x.desktop only when toggled here'
                    : (widget.autostartAdapter.unsupportedReason ??
                          'Unsupported on this platform'),
                value: s.launchAtLogin,
                enabled: widget.autostartAdapter.isSupported && !_autostartBusy,
                onChanged: (v) async {
                  if (_autostartBusy) return;
                  setState(() => _autostartBusy = true);
                  try {
                    final ok = await widget.autostartAdapter.setEnabled(v);
                    if (!mounted) return;
                    if (ok) {
                      final latest = widget.settingsController.value;
                      final saved = await _update(
                        latest.copyWith(launchAtLogin: v),
                      );
                      if (mounted && saved) {
                        setState(
                          () => _statusMessage = v
                              ? 'User-level XDG autostart enabled.'
                              : 'User-level XDG autostart removed.',
                        );
                      }
                    } else {
                      final actual = await widget.autostartAdapter.isEnabled(
                        verifyExecutableExists: true,
                      );
                      if (!mounted) return;
                      final latest = widget.settingsController.value;
                      if (latest.launchAtLogin != actual) {
                        await widget.settingsController.update(
                          latest.copyWith(launchAtLogin: actual),
                        );
                      }
                      if (mounted) {
                        setState(
                          () => _statusMessage = 'Could not update login startup entry (refused or permission denied).',
                        );
                      }
                    }
                  } finally {
                    if (mounted) {
                      setState(() => _autostartBusy = false);
                    }
                  }
                },
              ),
              _ToggleSettingRow(
                label: 'Start in compact mode',
                subtitle:
                    'Launch directly into horizontal compact windowshade view',
                value: s.startInCompactMode,
                onChanged: (v) => _update(s.copyWith(startInCompactMode: v)),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: _ActionButton(
                  label: 'RESET ALL SETTINGS TO DEFAULTS',
                  danger: true,
                  onPressed: () async {
                    var autostartRemovalFailed = false;
                    if (widget.autostartAdapter.isSupported) {
                      final activeOnDisk = await widget.autostartAdapter
                          .isEnabled();
                      if (s.launchAtLogin || activeOnDisk) {
                        final removed = await widget.autostartAdapter
                            .setEnabled(false);
                        if (!removed) {
                          autostartRemovalFailed = true;
                        }
                      }
                    }
                    final saved = autostartRemovalFailed
                        ? await widget.settingsController.update(
                            AppSettings.defaults.copyWith(launchAtLogin: true),
                          )
                        : await widget.settingsController.resetAll();
                    if (!mounted) return;
                    if (autostartRemovalFailed) {
                      setState(
                        () => _statusMessage = 'Other settings reset, but login startup entry could not be removed.',
                      );
                    } else if (!saved) {
                      setState(
                        () => _statusMessage =
                            widget.settingsController.lastSaveError.value ??
                            'Could not persist reset preferences.',
                      );
                    } else {
                      setState(
                        () =>
                            _statusMessage = 'All settings reset to defaults.',
                      );
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAboutTab(TelemetrySnapshot currentSnapshot) {
    final caps = widget.capabilities;
    final sys = currentSnapshot.systemInfo;

    return ReactorModulePanel(
      title: 'About ${AppInfo.appName}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _AboutRow(
            label: 'APPLICATION',
            value: '${AppInfo.appName} — ${AppInfo.subtitle}',
          ),
          _AboutRow(label: 'VERSION', value: AppInfo.displayVersion),
          _AboutRow(
            label: 'PLATFORM',
            value:
                '${caps.platformName} (${caps.sessionType}) • ${sys.osName ?? 'OS unavailable'} ${sys.kernelVersion ?? ''}',
          ),
          _AboutRow(label: 'LICENSE', value: AppInfo.licenseSummary),
          const SizedBox(height: 8),
          const Text(
            'PROJECT SUMMARY',
            style: ReactorGreenTypography.metricLabel,
          ),
          const SizedBox(height: 3),
          const Text(
            AppInfo.projectSummary,
            style: ReactorGreenTypography.mutedNote,
          ),
          const SizedBox(height: 8),
          const Text(
            'MONITORING & WINDOWING LIMITATIONS',
            style: ReactorGreenTypography.metricLabel,
          ),
          const SizedBox(height: 3),
          const Text(
            AppInfo.monitoringLimitations,
            style: ReactorGreenTypography.mutedNote,
          ),
          const SizedBox(height: 8),
          const Text(
            'Note: Vertical micro-mode is tracked as a potential post-v1 enhancement.',
            style: ReactorGreenTypography.mutedNote,
          ),
        ],
      ),
    );
  }

  Future<bool> _update(AppSettings next) async {
    final ok = await widget.settingsController.update(next);
    if (!ok && mounted) {
      setState(
        () => _statusMessage =
            widget.settingsController.lastSaveError.value ??
            'Could not save preferences; restored last saved state.',
      );
    }
    return ok;
  }
}

class _TabStrip extends StatelessWidget {
  const _TabStrip({
    required this.active,
    required this.onSelect,
    required this.onBack,
  });

  final _PrefsTab active;
  final ValueChanged<_PrefsTab> onSelect;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        _ActionButton(label: '← BACK TO MONITOR', onPressed: onBack),
        for (final entry in const <(_PrefsTab, String)>[
          (_PrefsTab.appearance, 'APPEARANCE'),
          (_PrefsTab.monitoring, 'MONITORING'),
          (_PrefsTab.integrations, 'INTEGRATIONS'),
          (_PrefsTab.desktop, 'DESKTOP'),
          (_PrefsTab.about, 'ABOUT'),
        ])
          _TabButton(
            label: entry.$2,
            selected: active == entry.$1,
            onPressed: () => onSelect(entry.$1),
          ),
      ],
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(
                    colors: <Color>[Color(0xFF28421A), Color(0xFF15260C)],
                  )
                : ReactorGreenPalette.metallicPanelHeader,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: selected
                  ? ReactorGreenPalette.reactor
                  : ReactorGreenPalette.metalHighlight,
              width: selected ? 1.3 : 1.0,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected
                  ? ReactorGreenPalette.reactor
                  : ReactorGreenPalette.textBright,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
        ),
      ),
    );
  }
}

class _ToggleSettingRow extends StatelessWidget {
  const _ToggleSettingRow({
    required this.label,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  final String label;
  final String subtitle;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: TextStyle(
                    color: enabled
                        ? ReactorGreenPalette.textBright
                        : ReactorGreenPalette.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  subtitle,
                  style: ReactorGreenTypography.mutedNote.copyWith(
                    fontSize: 10.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Switch(
            value: value,
            activeThumbColor: ReactorGreenPalette.reactor,
            activeTrackColor: ReactorGreenPalette.reactorDeep,
            onChanged: enabled ? onChanged : null,
          ),
        ],
      ),
    );
  }
}

class _SliderSettingRow extends StatelessWidget {
  const _SliderSettingRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: ReactorGreenPalette.textBright,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                valueLabel,
                style: ReactorGreenTypography.metricValueCompact,
              ),
            ],
          ),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            activeColor: ReactorGreenPalette.reactor,
            inactiveColor: ReactorGreenPalette.inactive,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.label,
    required this.options,
    required this.selectedId,
    required this.onSelected,
  });

  final String label;
  final List<({String? id, String label})> options;
  final String? selectedId;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: const TextStyle(
            color: ReactorGreenPalette.textBright,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            for (final opt in options)
              _TabButton(
                label: opt.label,
                selected: selectedId == opt.id,
                onPressed: () => onSelected(opt.id),
              ),
          ],
        ),
      ],
    );
  }
}

class _CompactCheck extends StatelessWidget {
  const _CompactCheck({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Checkbox(
            value: value,
            activeColor: ReactorGreenPalette.reactorSecondary,
            checkColor: ReactorGreenPalette.displayDeep,
            onChanged: (v) => onChanged(v ?? false),
          ),
          Text(
            label,
            style: const TextStyle(
              color: ReactorGreenPalette.textBright,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onPressed,
    this.danger = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: danger ? const Color(0xFF2B1212) : const Color(0xFF172614),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: danger
                  ? ReactorGreenPalette.critical
                  : ReactorGreenPalette.reactorSecondary,
              width: 1.1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: danger
                  ? const Color(0xFFFFB0B0)
                  : ReactorGreenPalette.reactor,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.7,
            ),
          ),
        ),
      ),
    );
  }
}

class _AboutRow extends StatelessWidget {
  const _AboutRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 112,
            child: Text(label, style: ReactorGreenTypography.metricLabel),
          ),
          Expanded(
            child: Text(
              value,
              style: ReactorGreenTypography.metricValueCompact,
            ),
          ),
        ],
      ),
    );
  }
}

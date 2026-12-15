import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_info.dart';
import '../core/providers/service_provider_factory.dart';
import '../core/providers/telemetry_provider_factory.dart';
import '../core/sampling/sampling_coordinator.dart';
import '../core/settings/app_settings.dart';
import '../core/settings/settings_controller.dart';
import '../core/settings/settings_store.dart';
import '../ui/screens/compact_dashboard_screen.dart';
import '../ui/screens/preferences_screen.dart';
import '../ui/screens/reactor_dashboard_screen.dart';
import '../ui/theme/reactor_green_theme.dart';
import '../windowing/autostart_adapter.dart';
import '../windowing/window_adapter.dart';

/// Root Pulse X desktop application managing the single shared
/// [SamplingCoordinator], validated [SettingsController], desktop
/// [WindowAdapter], and mode switching between Full, Compact, and Preferences.
class PulseXApp extends StatefulWidget {
  const PulseXApp({
    super.key,
    this.coordinator,
    this.settingsController,
    this.settingsStore,
    this.windowAdapter,
    this.autostartAdapter,
    this.initialMode,
  });

  final SamplingCoordinator? coordinator;
  final SettingsController? settingsController;
  final SettingsStore? settingsStore;
  final WindowAdapter? windowAdapter;
  final AutostartAdapter? autostartAdapter;
  final AppWindowMode? initialMode;

  @override
  State<PulseXApp> createState() => _PulseXAppState();
}

class _PulseXAppState extends State<PulseXApp> with WidgetsBindingObserver {
  late final SamplingCoordinator _coordinator;
  late final bool _ownsCoordinator;
  late final SettingsController _settingsController;
  late final bool _ownsSettings;
  late final WindowAdapter _windowAdapter;
  late final AutostartAdapter _autostartAdapter;

  AppWindowMode _mode = AppWindowMode.full;
  bool _showPreferences = false;
  bool _isMaximized = false;
  WindowCapabilities _capabilities = WindowCapabilities.conservativeFallback();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _windowAdapter = widget.windowAdapter ?? MethodChannelWindowAdapter();
    _windowAdapter.setOnMinimizedChanged(_handleMinimizedChanged);
    _autostartAdapter =
        widget.autostartAdapter ?? createDefaultAutostartAdapter();

    if (widget.settingsController != null) {
      _settingsController = widget.settingsController!;
      _ownsSettings = false;
    } else {
      _settingsController = SettingsController(
        store: widget.settingsStore ?? FileSettingsStore(),
      );
      _ownsSettings = true;
    }

    if (widget.coordinator != null) {
      _coordinator = widget.coordinator!;
      _ownsCoordinator = false;
    } else {
      final providers = TelemetryProviderFactory.create();
      final services = ServiceProviderFactory.create();
      _coordinator = SamplingCoordinator(
        providers: providers,
        services: services,
      );
      _ownsCoordinator = true;
    }

    _mode =
        widget.initialMode ??
        (_settingsController.value.startInCompactMode
            ? AppWindowMode.compact
            : AppWindowMode.full);

    _settingsController.settings.addListener(_onSettingsChanged);
    if (!_ownsSettings && _settingsController.isLoaded) {
      _coordinator.applySettings(_settingsController.value);
      _coordinator.start();
    }

    unawaited(_bootstrapDesktopState());
  }

  Future<void> _bootstrapDesktopState() async {
    if (_ownsSettings || !_settingsController.isLoaded) {
      await _settingsController.load();
      if (!mounted) return;
      _coordinator.applySettings(_settingsController.value);
      _coordinator.start();
    }
    final caps = await _windowAdapter.getCapabilities();
    if (!mounted) return;

    final s = _settingsController.value;
    final startMode =
        widget.initialMode ??
        (s.startInCompactMode ? AppWindowMode.compact : AppWindowMode.full);

    setState(() {
      _capabilities = caps;
      _mode = startMode;
    });

    await _applyWindowChromeAndSize(s, startMode);
    if (caps.canAlwaysOnTop && s.alwaysOnTop) {
      await _windowAdapter.setAlwaysOnTop(true);
    }
  }

  void _onSettingsChanged() {
    final s = _settingsController.value;
    _coordinator.applySettings(s);
    if (_capabilities.canCustomChrome) {
      unawaited(_windowAdapter.setDecorated(!s.useCustomWindowChrome));
    }
    if (_capabilities.canAlwaysOnTop) {
      unawaited(_windowAdapter.setAlwaysOnTop(s.alwaysOnTop));
    }
  }

  Future<void> _applyWindowChromeAndSize(
    AppSettings s,
    AppWindowMode targetMode,
  ) async {
    if (_capabilities.canCustomChrome) {
      await _windowAdapter.setDecorated(!s.useCustomWindowChrome);
    }
    if (targetMode == AppWindowMode.compact) {
      final width = s.rememberWindowSize
          ? s.savedCompactWidth
          : AppSettings.defaults.savedCompactWidth;
      final height = s.rememberWindowSize
          ? s.savedCompactHeight
          : AppSettings.defaults.savedCompactHeight;
      await _windowAdapter.setSize(
        width: width,
        height: height,
        minWidth: 520,
        minHeight: 195,
      );
    } else {
      final width = s.rememberWindowSize
          ? s.savedFullWidth
          : AppSettings.defaults.savedFullWidth;
      final height = s.rememberWindowSize
          ? s.savedFullHeight
          : AppSettings.defaults.savedFullHeight;
      await _windowAdapter.setSize(
        width: width,
        height: height,
        minWidth: 640,
        minHeight: 520,
      );
    }
  }

  Future<void> _captureWindowSizeIfRemembered() async {
    final current = _settingsController.value;
    if (!current.rememberWindowSize || _showPreferences) return;
    final size = await _windowAdapter.getSize();
    if (size == null || !mounted) return;
    final latest = _settingsController.value;
    if (_mode == AppWindowMode.full) {
      await _settingsController.update(
        latest.copyWith(
          savedFullWidth: size.width,
          savedFullHeight: size.height,
        ),
      );
    } else {
      await _settingsController.update(
        latest.copyWith(
          savedCompactWidth: size.width,
          savedCompactHeight: size.height,
        ),
      );
    }
  }

  Future<void> _handleCloseWindow() async {
    await _captureWindowSizeIfRemembered();
    await _windowAdapter.close();
  }

  Future<void> _switchMode(AppWindowMode nextMode) async {
    if (_mode == nextMode && !_showPreferences) return;

    await _captureWindowSizeIfRemembered();

    if (!mounted) return;
    setState(() {
      _showPreferences = false;
      _mode = nextMode;
    });

    await _applyWindowChromeAndSize(_settingsController.value, nextMode);
  }

  void _openPreferences() {
    setState(() => _showPreferences = true);
    if (_mode == AppWindowMode.compact) {
      // Ensure Preferences has room to breathe if opened from Compact mode.
      unawaited(
        _windowAdapter.setSize(
          width: _settingsController.value.savedFullWidth.clamp(760, 1280),
          height: _settingsController.value.savedFullHeight.clamp(600, 900),
          minWidth: 640,
          minHeight: 520,
        ),
      );
    }
  }

  void _closePreferences() {
    setState(() => _showPreferences = false);
    if (_mode == AppWindowMode.compact) {
      unawaited(
        _applyWindowChromeAndSize(
          _settingsController.value,
          AppWindowMode.compact,
        ),
      );
    }
  }

  Future<void> _handleToggleMaximize() async {
    final next = await _windowAdapter.toggleMaximize();
    if (mounted) {
      setState(() => _isMaximized = next);
    }
  }

  void _handleMinimizedChanged(bool minimized) {
    _coordinator.setPausedForMinimized(minimized);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _coordinator.setPausedForMinimized(true);
    } else if (state == AppLifecycleState.resumed) {
      _coordinator.setPausedForMinimized(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _windowAdapter.setOnMinimizedChanged(null);
    _settingsController.settings.removeListener(_onSettingsChanged);
    if (_ownsSettings) {
      _settingsController.dispose();
    }
    if (_ownsCoordinator) {
      _coordinator.dispose();
    } else {
      _coordinator.stop();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppSettings>(
      valueListenable: _settingsController.settings,
      builder: (BuildContext context, AppSettings settings, Widget? _) {
        final showCustomButtons =
            _capabilities.canCustomChrome && settings.useCustomWindowChrome;

        final Widget activeHome;
        if (_showPreferences) {
          activeHome = PreferencesScreen(
            settingsController: _settingsController,
            snapshot: _coordinator.snapshot.value,
            snapshotListenable: _coordinator.snapshot,
            capabilities: _capabilities,
            autostartAdapter: _autostartAdapter,
            showWindowButtons: showCustomButtons,
            isMaximized: _isMaximized,
            onClosePreferences: _closePreferences,
            onRefresh: () => _coordinator.refreshAll(),
            onMinimize: _windowAdapter.minimize,
            onToggleMaximize: _handleToggleMaximize,
            onCloseWindow: _handleCloseWindow,
            onStartDragMove: showCustomButtons
                ? _windowAdapter.startDragMove
                : null,
            onStartResizeDrag: showCustomButtons
                ? _windowAdapter.startResizeDrag
                : null,
          );
        } else if (_mode == AppWindowMode.compact) {
          activeHome = CompactDashboardScreen(
            coordinator: _coordinator,
            settings: settings,
            showWindowButtons: showCustomButtons,
            isMaximized: _isMaximized,
            onExpandToFull: () => _switchMode(AppWindowMode.full),
            onOpenPreferences: _openPreferences,
            onMinimize: _windowAdapter.minimize,
            onToggleMaximize: _handleToggleMaximize,
            onClose: _handleCloseWindow,
            onStartDragMove: showCustomButtons
                ? _windowAdapter.startDragMove
                : null,
            onStartResizeDrag: showCustomButtons
                ? _windowAdapter.startResizeDrag
                : null,
          );
        } else {
          activeHome = ReactorDashboardScreen(
            coordinator: _coordinator,
            settings: settings,
            showWindowButtons: showCustomButtons,
            isMaximized: _isMaximized,
            onSwitchToCompact: () => _switchMode(AppWindowMode.compact),
            onOpenPreferences: _openPreferences,
            onToggleEfiPreference: (include) => _settingsController.update(
              settings.copyWith(includeEfiPartitions: include),
            ),
            onSelectGpuPreference: (id) => _settingsController.update(
              id == null
                  ? settings.copyWith(clearPreferredGpu: true)
                  : settings.copyWith(preferredGpuId: id),
            ),
            onSelectNetworkPreference: (iface) => _settingsController.update(
              iface == null
                  ? settings.copyWith(clearPreferredNetwork: true)
                  : settings.copyWith(preferredNetworkInterface: iface),
            ),
            onMinimize: _windowAdapter.minimize,
            onToggleMaximize: _handleToggleMaximize,
            onClose: _handleCloseWindow,
            onStartDragMove: showCustomButtons
                ? _windowAdapter.startDragMove
                : null,
            onStartResizeDrag: showCustomButtons
                ? _windowAdapter.startResizeDrag
                : null,
          );
        }

        return MaterialApp(
          title: AppInfo.appName,
          debugShowCheckedModeBanner: false,
          theme: ThemeData.dark(useMaterial3: true).copyWith(
            colorScheme: ColorScheme.fromSeed(
              seedColor: ReactorGreenPalette.reactor,
              brightness: Brightness.dark,
            ),
            scaffoldBackgroundColor: const Color(0xFF040704),
          ),
          builder: (BuildContext context, Widget? child) {
            final mq = MediaQuery.of(context);
            final combinedScale = mq.textScaler.scale(1.0) * settings.uiScale;
            return MediaQuery(
              data: mq.copyWith(
                textScaler: TextScaler.linear(combinedScale.clamp(0.8, 2.2)),
                disableAnimations:
                    mq.disableAnimations || !settings.enableAnimations,
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: activeHome,
        );
      },
    );
  }
}

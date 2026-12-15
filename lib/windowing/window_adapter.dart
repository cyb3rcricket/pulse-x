import 'dart:io';

import 'package:flutter/services.dart';

/// Window resize edge identifiers for frameless resize handles.
enum WindowResizeEdge {
  north,
  south,
  east,
  west,
  northWest,
  northEast,
  southWest,
  southEast,
}

/// Explicit desktop windowing capabilities detected for the active OS and
/// display server.
///
/// Unsupported features are exposed truthfully so Preferences can disable or
/// clearly explain them instead of presenting broken controls.
class WindowCapabilities {
  const WindowCapabilities({
    required this.platformName,
    required this.sessionType,
    required this.canResize,
    required this.canCustomChrome,
    required this.canPosition,
    required this.canAlwaysOnTop,
    required this.canTransparency,
    required this.canSystemTray,
    required this.canAutoStart,
    this.positionReason,
    this.alwaysOnTopReason,
    this.transparencyReason,
    this.systemTrayReason,
    this.autoStartReason,
  });

  factory WindowCapabilities.conservativeFallback({
    String? platformName,
    String sessionType = 'unknown',
  }) {
    final os = platformName ?? Platform.operatingSystem;
    return WindowCapabilities(
      platformName: os,
      sessionType: sessionType,
      canResize: true,
      canCustomChrome: false,
      canPosition: false,
      canAlwaysOnTop: false,
      canTransparency: false,
      canSystemTray: false,
      canAutoStart: false,
      positionReason: 'Window positioning adapter not available on this target',
      alwaysOnTopReason: 'Always-on-top is not supported on this target',
      transparencyReason: 'Window transparency is disabled on this target',
      systemTrayReason:
          'System tray integration is not supported on this target',
      autoStartReason: 'Launch at login is not implemented for $os yet',
    );
  }

  final String platformName;
  final String sessionType;
  final bool canResize;
  final bool canCustomChrome;
  final bool canPosition;
  final bool canAlwaysOnTop;
  final bool canTransparency;
  final bool canSystemTray;
  final bool canAutoStart;

  final String? positionReason;
  final String? alwaysOnTopReason;
  final String? transparencyReason;
  final String? systemTrayReason;
  final String? autoStartReason;
}

/// Platform-independent desktop window management interface.
abstract interface class WindowAdapter {
  Future<WindowCapabilities> getCapabilities();
  void setOnMinimizedChanged(void Function(bool minimized)? callback);
  Future<bool> setDecorated(bool decorated);
  Future<void> minimize();
  Future<bool> toggleMaximize();
  Future<bool> isMaximized();
  Future<void> close();
  Future<void> setSize({
    required double width,
    required double height,
    double? minWidth,
    double? minHeight,
  });
  Future<({double width, double height})?> getSize();
  Future<void> startDragMove();
  Future<void> startResizeDrag(WindowResizeEdge edge);
  Future<bool> setAlwaysOnTop(bool enabled);
  Future<bool> setPosition(double x, double y);
  Future<({double x, double y})?> getPosition();
}

/// Native MethodChannel window adapter backed by the Linux GTK3 runner
/// (`pulse_x/window`), with safe fallback to ordinary window behavior if the
/// channel is absent (e.g. unit tests or non-Linux runners).
class MethodChannelWindowAdapter implements WindowAdapter {
  MethodChannelWindowAdapter({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('pulse_x/window');

  final MethodChannel _channel;
  WindowCapabilities? _cachedCapabilities;
  void Function(bool minimized)? _onMinimizedChanged;

  @override
  void setOnMinimizedChanged(void Function(bool minimized)? callback) {
    _onMinimizedChanged = callback;
    _channel.setMethodCallHandler(
      callback != null ? _handleIncomingCall : null,
    );
  }

  Future<void> _handleIncomingCall(MethodCall call) async {
    if (call.method == 'onWindowStateChanged' && call.arguments is Map) {
      final map = call.arguments as Map<Object?, Object?>;
      final minimized = map['minimized'];
      if (minimized is bool) {
        _onMinimizedChanged?.call(minimized);
      }
    }
  }

  @override
  Future<WindowCapabilities> getCapabilities() async {
    if (_cachedCapabilities != null) return _cachedCapabilities!;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getCapabilities',
      );
      if (raw != null) {
        final sessionType = (raw['sessionType'] as String?) ?? 'unknown';
        final isWayland = sessionType.toLowerCase() == 'wayland';
        _cachedCapabilities = WindowCapabilities(
          platformName: Platform.operatingSystem,
          sessionType: sessionType,
          canResize: raw['canResize'] == true,
          canCustomChrome: raw['canCustomChrome'] == true,
          canPosition: raw['canPosition'] == true,
          canAlwaysOnTop: raw['canAlwaysOnTop'] == true,
          canTransparency: raw['canTransparency'] == true,
          canSystemTray: raw['canSystemTray'] == true,
          canAutoStart: raw['canAutoStart'] == true,
          positionReason: raw['canPosition'] == true
              ? null
              : (isWayland
                    ? 'Restricted by GNOME Wayland compositor (normal placement used)'
                    : 'Not supported on this platform'),
          alwaysOnTopReason: raw['canAlwaysOnTop'] == true
              ? null
              : (isWayland
                    ? 'Restricted by GNOME Wayland compositor (use window menu -> Always on Top)'
                    : 'Not supported on this platform'),
          transparencyReason: raw['canTransparency'] == true
              ? null
              : 'Opaque dark chassis enforced for reliable Wayland rendering',
          systemTrayReason: raw['canSystemTray'] == true ? null : 'GNOME 46 Wayland does not provide a native system tray without extensions',
          autoStartReason: raw['canAutoStart'] == true
              ? null
              : 'Autostart not available on this platform',
        );
        return _cachedCapabilities!;
      }
    } on MissingPluginException {
      // Fall through to safe conservative fallback.
    } on PlatformException {
      // Fall through to safe conservative fallback.
    }

    _cachedCapabilities = WindowCapabilities.conservativeFallback();
    return _cachedCapabilities!;
  }

  @override
  Future<bool> setDecorated(bool decorated) async {
    try {
      final result = await _channel.invokeMethod<bool>(
        'setDecorated',
        <String, Object>{'decorated': decorated},
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> minimize() async {
    try {
      await _channel.invokeMethod<void>('minimize');
    } on MissingPluginException {
      // No-op in headless/test hosts.
    } on PlatformException {
      // Ignore safely.
    }
  }

  @override
  Future<bool> toggleMaximize() async {
    try {
      return await _channel.invokeMethod<bool>('toggleMaximize') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> isMaximized() async {
    try {
      return await _channel.invokeMethod<bool>('isMaximized') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> close() async {
    try {
      await _channel.invokeMethod<void>('close');
    } on MissingPluginException {
      // No-op in headless/test hosts.
    } on PlatformException {
      // Ignore safely.
    }
  }

  @override
  Future<void> setSize({
    required double width,
    required double height,
    double? minWidth,
    double? minHeight,
  }) async {
    try {
      await _channel.invokeMethod<void>('setSize', <String, Object>{
        'width': width.round(),
        'height': height.round(),
        if (minWidth != null) 'minWidth': minWidth.round(),
        if (minHeight != null) 'minHeight': minHeight.round(),
      });
    } on MissingPluginException {
      // No-op in headless/test hosts.
    } on PlatformException {
      // Ignore safely.
    }
  }

  @override
  Future<({double width, double height})?> getSize() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getSize');
      if (raw == null) return null;
      final w = (raw['width'] as num?)?.toDouble();
      final h = (raw['height'] as num?)?.toDouble();
      if (w == null || h == null || w <= 0 || h <= 0) return null;
      return (width: w, height: h);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<void> startDragMove() async {
    try {
      await _channel.invokeMethod<void>('startDragMove');
    } on MissingPluginException {
      // No-op in headless/test hosts.
    } on PlatformException {
      // Ignore safely.
    }
  }

  @override
  Future<void> startResizeDrag(WindowResizeEdge edge) async {
    try {
      await _channel.invokeMethod<void>('startResizeDrag', <String, Object>{
        'edge': edge.name,
      });
    } on MissingPluginException {
      // No-op in headless/test hosts.
    } on PlatformException {
      // Ignore safely.
    }
  }

  @override
  Future<bool> setAlwaysOnTop(bool enabled) async {
    try {
      return await _channel.invokeMethod<bool>(
            'setAlwaysOnTop',
            <String, Object>{'enabled': enabled},
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> setPosition(double x, double y) async {
    try {
      return await _channel.invokeMethod<bool>('setPosition', <String, Object>{
            'x': x.round(),
            'y': y.round(),
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<({double x, double y})?> getPosition() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getPosition',
      );
      if (raw == null) return null;
      final x = (raw['x'] as num?)?.toDouble();
      final y = (raw['y'] as num?)?.toDouble();
      if (x == null || y == null) return null;
      return (x: x, y: y);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

/// Deterministic no-op [WindowAdapter] for tests and unimplemented platforms.
class FakeWindowAdapter implements WindowAdapter {
  FakeWindowAdapter({
    required this.capabilities,
    this.currentWidth = 1080,
    this.currentHeight = 790,
  });

  final WindowCapabilities capabilities;
  double currentWidth;
  double currentHeight;
  bool decorated = true;
  bool maximized = false;
  bool alwaysOnTop = false;
  int minimizeCalls = 0;
  int closeCalls = 0;
  int dragMoveCalls = 0;
  final List<({double width, double height})> sizeChanges =
      <({double width, double height})>[];
  void Function(bool minimized)? _onMinimizedChanged;

  @override
  void setOnMinimizedChanged(void Function(bool minimized)? callback) {
    _onMinimizedChanged = callback;
  }

  void simulateMinimized(bool minimized) {
    _onMinimizedChanged?.call(minimized);
  }

  @override
  Future<WindowCapabilities> getCapabilities() async => capabilities;

  @override
  Future<bool> setDecorated(bool decorated) async {
    if (!capabilities.canCustomChrome && !decorated) return false;
    this.decorated = decorated;
    return true;
  }

  @override
  Future<void> minimize() async => minimizeCalls++;

  @override
  Future<bool> toggleMaximize() async {
    maximized = !maximized;
    return maximized;
  }

  @override
  Future<bool> isMaximized() async => maximized;

  @override
  Future<void> close() async => closeCalls++;

  @override
  Future<void> setSize({
    required double width,
    required double height,
    double? minWidth,
    double? minHeight,
  }) async {
    currentWidth = width;
    currentHeight = height;
    sizeChanges.add((width: width, height: height));
  }

  @override
  Future<({double width, double height})?> getSize() async =>
      (width: currentWidth, height: currentHeight);

  @override
  Future<void> startDragMove() async => dragMoveCalls++;

  @override
  Future<void> startResizeDrag(WindowResizeEdge edge) async {}

  @override
  Future<bool> setAlwaysOnTop(bool enabled) async {
    if (!capabilities.canAlwaysOnTop) return false;
    alwaysOnTop = enabled;
    return true;
  }

  @override
  Future<bool> setPosition(double x, double y) async =>
      capabilities.canPosition;

  @override
  Future<({double x, double y})?> getPosition() async => null;
}

import 'dart:ffi' hide Size; // dart:ui's Size is the one used here.
import 'dart:ui';

import 'package:flutter/foundation.dart' show debugPrint;

typedef _ForegroundC = IntPtr Function();
typedef _Foreground = int Function();
typedef _PositionC = Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32);
typedef _Position = int Function(int, int, int, int, int, int, int);
typedef _QueryC = Int32 Function(IntPtr);
typedef _Query = int Function(int);
typedef _MetricC = Int32 Function(Int32);
typedef _ShowC = Int32 Function(IntPtr, Int32);
typedef _Show = int Function(int, int);

/// Shrinks the app window into an always-on-top corner and back.
class MiniWindow {
  int _window = 0;
  bool _maximized = false;
  Size _size = const Size(1280, 720);

  late final _user32 = DynamicLibrary.open('user32.dll');
  int _metric(int index) => _user32.lookupFunction<_MetricC, _Query>('GetSystemMetrics')(index);

  void _place(int order, int x, int y, int width, int height) {
    // 0x4000: do not wait for the window's thread. 0x0040: keep it shown.
    _user32.lookupFunction<_PositionC, _Position>('SetWindowPos')(
        _window, order, x, y, width, height, 0x4040);
  }

  /// Call from a click, so that this app is the foreground window.
  bool shrink(FlutterView view) {
    try {
      _window = _user32.lookupFunction<_ForegroundC, _Foreground>('GetForegroundWindow')();
      if (_window == 0) return false;
      final ratio = view.devicePixelRatio;
      _size = view.physicalSize;
      _maximized = _user32.lookupFunction<_QueryC, _Query>('IsZoomed')(_window) != 0;
      final show = _user32.lookupFunction<_ShowC, _Show>('ShowWindow');
      if (_maximized) show(_window, 9);
      final width = (380 * ratio).round(), height = (210 * ratio).round();
      _place(-1, _metric(0) - width - (24 * ratio).round(),
          _metric(1) - height - (64 * ratio).round(), width, height);
      return true;
    } catch (e) {
      debugPrint('Mini player: $e');
      return false;
    }
  }

  void restore(double ratio) {
    if (_window == 0) return;
    final width = _size.width.round() + (16 * ratio).round();
    final height = _size.height.round() + (39 * ratio).round();
    _place(-2, ((_metric(0) - width) ~/ 2).clamp(0, 10000),
        ((_metric(1) - height) ~/ 2).clamp(0, 10000), width, height);
    if (_maximized) _user32.lookupFunction<_ShowC, _Show>('ShowWindow')(_window, 3);
    _window = 0;
  }
}

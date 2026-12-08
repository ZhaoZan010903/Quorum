import 'window_bridge_stub.dart'
    if (dart.library.io) 'window_bridge_io.dart'
    if (dart.library.js_interop) 'window_bridge_web.dart' as impl;

/// Platform bridge to control the native borderless Windows 11 desktop window.
class DesktopWindowBridge {
  static bool get isDesktopHost => impl.isDesktopHost;
  static void startDrag() => impl.postWindowCommand('win:drag');
  static void minimize() => impl.postWindowCommand('win:minimize');
  static void toggleMaximize() => impl.postWindowCommand('win:maximize');
  static void close() => impl.postWindowCommand('win:close');
  static void syncTheme(bool dark) =>
      impl.postWindowCommand(dark ? 'win:theme:dark' : 'win:theme:light');
}

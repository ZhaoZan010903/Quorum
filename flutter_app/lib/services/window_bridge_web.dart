import 'dart:js_interop';

@JS('__QUORUM_DESKTOP__')
external JSBoolean? get _isQuorumDesktop;

@JS('ipc.postMessage')
external void _ipcPostMessage(JSString msg);

@JS('ipc')
external JSAny? get _ipcObj;

bool get isDesktopHost => _isQuorumDesktop?.toDart == true;

void postWindowCommand(String cmd) {
  if (!isDesktopHost || _ipcObj == null) return;
  try {
    _ipcPostMessage(cmd.toJS);
  } catch (_) {}
}

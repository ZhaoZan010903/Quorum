import 'dart:io';

import 'package:flutter/services.dart';

const MethodChannel _channel = MethodChannel('quorum/window');

bool get isDesktopHost => Platform.isWindows;

void postWindowCommand(String cmd) {
  if (!Platform.isWindows) return;
  _channel.invokeMethod<void>('command', cmd).catchError((_) {});
}

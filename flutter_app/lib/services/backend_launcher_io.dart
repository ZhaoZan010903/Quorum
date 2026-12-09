import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'backend_launcher.dart';

Process? _sidecarProcess;

String? _locateEngineBinary() {
  const envExe = String.fromEnvironment('QUORUM_ENGINE_PATH', defaultValue: '');
  if (envExe.isNotEmpty && File(envExe).existsSync()) return envExe;

  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final cwd = Directory.current.path;
  final candidates = <String>[
    '$exeDir${Platform.pathSeparator}quorum_engine.exe',
    '$exeDir${Platform.pathSeparator}..${Platform.pathSeparator}quorum_engine.exe',
    '$cwd${Platform.pathSeparator}dist${Platform.pathSeparator}quorum_engine.exe',
    '$cwd${Platform.pathSeparator}..${Platform.pathSeparator}dist${Platform.pathSeparator}quorum_engine.exe',
    '$cwd${Platform.pathSeparator}target${Platform.pathSeparator}release${Platform.pathSeparator}quorum_engine.exe',
    '$cwd${Platform.pathSeparator}..${Platform.pathSeparator}target${Platform.pathSeparator}release${Platform.pathSeparator}quorum_engine.exe',
    '$cwd${Platform.pathSeparator}target${Platform.pathSeparator}debug${Platform.pathSeparator}quorum_engine.exe',
  ];
  for (final p in candidates) {
    if (File(p).existsSync()) return p;
  }
  return null;
}

Future<BackendConnection> startBackend() async {
  const overrideUrl = String.fromEnvironment('QUORUM_API_URL', defaultValue: '');
  const overrideToken = String.fromEnvironment('QUORUM_API_TOKEN', defaultValue: '');
  if (overrideUrl.isNotEmpty && overrideToken.isNotEmpty) {
    return const BackendConnection(
      baseUrl: overrideUrl,
      token: overrideToken,
      isManagedSidecar: false,
    );
  }

  final envUrl = Platform.environment['QUORUM_API_URL'] ?? '';
  final envToken = Platform.environment['QUORUM_API_TOKEN'] ?? '';
  if (envUrl.isNotEmpty && envToken.isNotEmpty) {
    return BackendConnection(
      baseUrl: envUrl,
      token: envToken,
      isManagedSidecar: false,
    );
  }

  final bin = _locateEngineBinary();
  if (bin == null) {
    throw StateError('未找到本地引擎 quorum_engine.exe，请先运行 build.ps1 完成构建。');
  }

  // Use an atomic handshake file + --parent-pid kernel watchdog so Windows GUI
  // sidecars never hit overlapped-pipe errors and always auto-exit with Quorum.exe.
  final hsPath =
      '${Directory.systemTemp.path}${Platform.pathSeparator}quorum_hs_${pid}_${DateTime.now().millisecondsSinceEpoch}.json';
  final hsFile = File(hsPath);
  if (hsFile.existsSync()) {
    try {
      hsFile.deleteSync();
    } catch (_) {}
  }

  final proc = await Process.start(
    bin,
    [
      '--sidecar',
      '--port',
      '0',
      '--parent-pid',
      '$pid',
      '--handshake-file',
      hsPath,
    ],
    runInShell: false,
    mode: ProcessStartMode.detached,
  );
  _sidecarProcess = proc;

  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (DateTime.now().isBefore(deadline)) {
    if (hsFile.existsSync()) {
      try {
        final raw = hsFile.readAsStringSync().trim();
        if (raw.startsWith('{')) {
          final json = jsonDecode(raw) as Map<String, dynamic>;
          if (json['ready'] == true) {
            try {
              hsFile.deleteSync();
            } catch (_) {}
            return BackendConnection(
              baseUrl: (json['url'] ?? '').toString(),
              token: (json['token'] ?? '').toString(),
              isManagedSidecar: true,
            );
          }
        }
      } catch (_) {}
    }
    await Future<void>.delayed(const Duration(milliseconds: 60));
  }

  try {
    hsFile.deleteSync();
  } catch (_) {}
  proc.kill();
  throw TimeoutException('启动 quorum_engine.exe 握手超时');
}

Future<void> stopBackend() async {
  final proc = _sidecarProcess;
  _sidecarProcess = null;
  if (proc != null) {
    proc.kill();
  }
}

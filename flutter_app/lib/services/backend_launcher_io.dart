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
    throw StateError('未找到本地引擎 Quorum.exe，请先运行 build.ps1 完成构建。');
  }

  final proc = await Process.start(
    bin,
    const ['--sidecar', '--port', '0'],
    runInShell: false,
  );
  _sidecarProcess = proc;

  final completer = Completer<BackendConnection>();
  final sub = proc.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) {
    if (completer.isCompleted) return;
    final trimmed = line.trim();
    if (!trimmed.startsWith('{')) return;
    try {
      final json = jsonDecode(trimmed) as Map<String, dynamic>;
      if (json['ready'] == true) {
        completer.complete(
          BackendConnection(
            baseUrl: (json['url'] ?? '').toString(),
            token: (json['token'] ?? '').toString(),
            isManagedSidecar: true,
          ),
        );
      }
    } catch (_) {}
  });

  proc.stderr.transform(utf8.decoder).listen((_) {});

  final conn = await completer.future.timeout(
    const Duration(seconds: 15),
    onTimeout: () {
      proc.kill();
      throw TimeoutException('启动 Quorum.exe 握手超时');
    },
  );
  // Keep stdout drained so child process buffer never blocks
  sub.onData((_) {});
  return conn;
}

Future<void> stopBackend() async {
  final proc = _sidecarProcess;
  _sidecarProcess = null;
  if (proc != null) {
    try {
      await proc.stdin.close();
    } catch (_) {}
    proc.kill();
  }
}

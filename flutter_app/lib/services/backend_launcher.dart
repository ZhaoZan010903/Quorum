import 'backend_launcher_stub.dart'
    if (dart.library.io) 'backend_launcher_io.dart'
    if (dart.library.js_interop) 'backend_launcher_web.dart' as impl;

class BackendConnection {
  const BackendConnection({
    required this.baseUrl,
    required this.token,
    this.isManagedSidecar = false,
  });

  final String baseUrl;
  final String token;
  final bool isManagedSidecar;
}

class BackendLauncher {
  Future<BackendConnection> start() => impl.startBackend();
  Future<void> stop() => impl.stopBackend();
}

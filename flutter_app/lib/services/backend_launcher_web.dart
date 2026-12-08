import 'dart:js_interop';

import 'backend_launcher.dart';

@JS('__AGENTWEAVE_TOKEN__')
external JSString? get _injectedToken;

@JS('__AGENTWEAVE_API__')
external JSString? get _injectedApi;

Future<BackendConnection> startBackend() async {
  const defineUrl = String.fromEnvironment('QUORUM_API_URL', defaultValue: '');
  const defineToken = String.fromEnvironment('QUORUM_API_TOKEN', defaultValue: '');

  final winToken = _injectedToken?.toDart ?? '';
  final winApi = _injectedApi?.toDart ?? '';

  final uri = Uri.base;
  final qToken = uri.queryParameters['token'] ?? '';
  final qApi = uri.queryParameters['api'] ?? '';

  final baseUrl = winApi.isNotEmpty
      ? winApi
      : (qApi.isNotEmpty
          ? qApi
          : (defineUrl.isNotEmpty ? defineUrl : uri.origin));
  final token = winToken.isNotEmpty
      ? winToken
      : (qToken.isNotEmpty ? qToken : defineToken);

  return BackendConnection(
    baseUrl: baseUrl,
    token: token,
    isManagedSidecar: false,
  );
}

Future<void> stopBackend() async {}

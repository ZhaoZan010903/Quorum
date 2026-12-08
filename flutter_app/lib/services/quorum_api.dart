import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/quorum_models.dart';

class QuorumApi {
  QuorumApi({required this.baseUrl, required this.token});

  final String baseUrl;
  final String token;
  final http.Client _client = http.Client();

  Map<String, String> _headers({bool json = false}) => {
        'X-AgentWeave-Token': token,
        if (json) 'Content-Type': 'application/json',
      };

  Future<dynamic> _req(String method, String path, [Object? body]) async {
    final uri = Uri.parse('$baseUrl$path');
    late http.Response resp;
    final encoded = body != null ? jsonEncode(body) : null;
    switch (method) {
      case 'GET':
        resp = await _client.get(uri, headers: _headers());
      case 'POST':
        resp = await _client.post(uri,
            headers: _headers(json: body != null), body: encoded);
      case 'PATCH':
        resp = await _client.patch(uri,
            headers: _headers(json: body != null), body: encoded);
      case 'DELETE':
        resp = await _client.delete(uri, headers: _headers());
      default:
        throw UnsupportedError('Unsupported HTTP method $method');
    }

    final text = utf8.decode(resp.bodyBytes);
    dynamic parsed;
    if (text.isNotEmpty) {
      try {
        parsed = jsonDecode(text);
      } catch (_) {
        parsed = {'raw': text};
      }
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      final msg = parsed is Map && parsed['error'] != null
          ? parsed['error'].toString()
          : '请求失败 (HTTP ${resp.statusCode})';
      throw Exception(msg);
    }
    return parsed;
  }

  // Bootstrap & Settings
  Future<Map<String, dynamic>> getBootstrap() async =>
      Map<String, dynamic>.from(await _req('GET', '/api/bootstrap') as Map);

  Future<void> saveSettings(Map<String, dynamic> settings) async =>
      await _req('POST', '/api/settings', settings);

  // Projects
  Future<Map<String, dynamic>> pickProject() async =>
      Map<String, dynamic>.from(await _req('POST', '/api/projects/pick') as Map);

  Future<Map<String, dynamic>> setActiveProject(String id) async =>
      Map<String, dynamic>.from(
          await _req('POST', '/api/projects/active', {'id': id}) as Map);

  Future<Project> saveProjectConfig(String id, ProjectConfig cfg) async {
    final data = await _req(
      'PATCH',
      '/api/projects/${Uri.encodeComponent(id)}/config',
      cfg.toJson(),
    );
    return Project.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> openFolder(String path) async =>
      await _req('POST', '/api/system/open-folder', {'path': path});

  // Providers
  Future<List<AgentProvider>> scanProviders() async {
    final list = await _req('POST', '/api/providers/scan') as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(AgentProvider.fromJson)
        .toList();
  }

  Future<AgentProvider> testProviderOnline(String id) async {
    final data = await _req(
        'POST', '/api/providers/${Uri.encodeComponent(id)}/test');
    return AgentProvider.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<List<AgentProvider>> saveProvider(Map<String, dynamic> raw) async {
    final list = await _req('POST', '/api/providers', raw) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(AgentProvider.fromJson)
        .toList();
  }

  Future<List<AgentProvider>> resetProvider(String id) async {
    final list = await _req(
        'POST', '/api/providers/${Uri.encodeComponent(id)}/reset') as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(AgentProvider.fromJson)
        .toList();
  }

  Future<List<AgentProvider>> deleteProvider(String id) async {
    final list = await _req(
        'DELETE', '/api/providers/${Uri.encodeComponent(id)}') as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(AgentProvider.fromJson)
        .toList();
  }

  // Roundtables
  Future<List<RoundtableParticipant>> roundtableDefaultParticipants(
      int count) async {
    final list = await _req('POST', '/api/roundtables/default-participants',
        {'count': count}) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(RoundtableParticipant.fromJson)
        .toList();
  }

  Future<List<RoundtableParticipant>> roundtablePresetParticipants(
      String preset) async {
    final list = await _req('POST', '/api/roundtables/default-participants',
        {'preset': preset}) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(RoundtableParticipant.fromJson)
        .toList();
  }

  Future<RoundtableRun> startRoundtable(Map<String, dynamic> payload) async {
    final data = await _req('POST', '/api/roundtables', payload);
    return RoundtableRun.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> interjectRoundtable(String id, String message) async =>
      await _req('POST', '/api/roundtables/${Uri.encodeComponent(id)}/interject',
          {'message': message});

  Future<void> concludeRoundtable(String id) async => await _req(
      'POST', '/api/roundtables/${Uri.encodeComponent(id)}/conclude');

  Future<void> cancelRoundtable(String id) async =>
      await _req('POST', '/api/roundtables/${Uri.encodeComponent(id)}/cancel');

  Future<void> deleteRoundtable(String id) async =>
      await _req('DELETE', '/api/roundtables/${Uri.encodeComponent(id)}');

  // Team Build & Visual Workflow
  Future<List<WishTeamMember>> wishTeamPreview(String preset) async {
    final list = await _req('POST', '/api/wishes/team-preview',
        {'roleOverrides': {}, 'preset': preset}) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(WishTeamMember.fromJson)
        .toList();
  }

  Future<List<WishWorkflowNode>> wishWorkflowPreset({
    required String preset,
    required List<WishTeamMember> team,
    bool autopilot = true,
    int maxHealRounds = 2,
  }) async {
    final list = await _req('POST', '/api/wishes/workflow-preset', {
      'preset': preset,
      'team': team.map((e) => e.toJson()).toList(),
      'autopilot': autopilot,
      'maxHealRounds': maxHealRounds,
    }) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(WishWorkflowNode.fromJson)
        .toList();
  }

  Future<List<SavedWishWorkflow>> listWishWorkflows() async {
    final list = await _req('GET', '/api/wish-workflows') as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(SavedWishWorkflow.fromJson)
        .toList();
  }

  Future<SavedWishWorkflow> saveWishWorkflow(SavedWishWorkflow wf) async {
    final data = await _req('POST', '/api/wish-workflows', wf.toJson());
    return SavedWishWorkflow.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> deleteWishWorkflow(String id) async =>
      await _req('DELETE', '/api/wish-workflows/${Uri.encodeComponent(id)}');

  // Standalone Saved Teams (Team 1, Team 2, ...)
  Future<List<SavedTeam>> listTeams() async {
    final list = await _req('GET', '/api/teams') as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(SavedTeam.fromJson)
        .toList();
  }

  Future<SavedTeam> saveTeam(SavedTeam team) async {
    final data = await _req('POST', '/api/teams', team.toJson());
    return SavedTeam.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> deleteTeam(String id) async =>
      await _req('DELETE', '/api/teams/${Uri.encodeComponent(id)}');

  Future<WishRun> startWish(Map<String, dynamic> payload) async {
    final data = await _req('POST', '/api/wishes', payload);
    return WishRun.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<WishRun> updateWishTeam(String id, List<WishTeamMember> team) async {
    final data = await _req(
      'PATCH',
      '/api/wishes/${Uri.encodeComponent(id)}/team',
      {'team': team.map((e) => e.toJson()).toList()},
    );
    return WishRun.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<WishRun> reassignWishModule(
      String wishId, String moduleId, String ownerRole) async {
    final data = await _req(
      'PATCH',
      '/api/wishes/${Uri.encodeComponent(wishId)}/modules/${Uri.encodeComponent(moduleId)}/assign',
      {'ownerRole': ownerRole},
    );
    return WishRun.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<WishRun> updateWishModulePrompt(
      String wishId, String moduleId, String workerPrompt) async {
    final data = await _req(
      'PATCH',
      '/api/wishes/${Uri.encodeComponent(wishId)}/modules/${Uri.encodeComponent(moduleId)}/prompt',
      {'workerPrompt': workerPrompt},
    );
    return WishRun.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<WishRun> retryWish(String id) async {
    final data =
        await _req('POST', '/api/wishes/${Uri.encodeComponent(id)}/retry');
    return WishRun.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> approveWish(String id, String action, String note) async =>
      await _req('POST', '/api/wishes/${Uri.encodeComponent(id)}/approve',
          {'action': action, 'note': note});

  Future<WishRun> addWishBossNote(String id, String note) async {
    final data = await _req(
      'POST',
      '/api/wishes/${Uri.encodeComponent(id)}/note',
      {'note': note},
    );
    return WishRun.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> iterateWish(String id, String prompt) async => await _req(
      'POST',
      '/api/wishes/${Uri.encodeComponent(id)}/iterate',
      {'prompt': prompt});

  Future<void> cancelWish(String id) async =>
      await _req('POST', '/api/wishes/${Uri.encodeComponent(id)}/cancel');

  Future<void> deleteWish(String id) async =>
      await _req('DELETE', '/api/wishes/${Uri.encodeComponent(id)}');

  Future<String> readWishFile(String id, String relPath) async {
    final data = await _req('GET',
        '/api/wishes/${Uri.encodeComponent(id)}/file?path=${Uri.encodeComponent(relPath)}');
    return (data is Map ? (data['content'] ?? '') : '').toString();
  }

  Future<void> launchWish(String id) async =>
      await _req('POST', '/api/wishes/${Uri.encodeComponent(id)}/launch');

  // Sessions
  Future<ChatSession> createSession(Map<String, dynamic> payload) async {
    final data = await _req('POST', '/api/sessions', payload);
    return ChatSession.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<ChatSession> sendSessionTurn(
      String id, Map<String, dynamic> payload) async {
    final data = await _req(
        'POST', '/api/sessions/${Uri.encodeComponent(id)}/turns', payload);
    return ChatSession.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<ChatSession> retrySessionTurn(
      String id, Map<String, dynamic> payload) async {
    final data = await _req(
        'POST', '/api/sessions/${Uri.encodeComponent(id)}/retry', payload);
    return ChatSession.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<ChatSession> forkSession(String id, int turnIndex) async {
    final data = await _req(
        'POST', '/api/sessions/${Uri.encodeComponent(id)}/fork', {'turnIndex': turnIndex});
    return ChatSession.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<ChatSession> compactSession(String id) async {
    final data = await _req('POST',
        '/api/sessions/${Uri.encodeComponent(id)}/compact', {'personaId': null});
    return ChatSession.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> cancelSession(String id) async =>
      await _req('POST', '/api/sessions/${Uri.encodeComponent(id)}/cancel');

  Future<void> deleteSession(String id) async =>
      await _req('DELETE', '/api/sessions/${Uri.encodeComponent(id)}');

  // Git, Files, Shell, Worktrees, Spec, Board
  Future<GitStatusInfo> gitInspect(String path) async {
    final data = await _req('POST', '/api/git/inspect', {'path': path});
    return GitStatusInfo.fromJson(Map<String, dynamic>.from(data as Map));
  }

  Future<void> gitStage(String path, String relPath) async =>
      await _req('POST', '/api/git/stage', {'path': path, 'relPath': relPath});

  Future<void> gitUnstage(String path, String relPath) async => await _req(
      'POST', '/api/git/unstage', {'path': path, 'relPath': relPath});

  Future<void> gitCommit(String path, String message) async => await _req(
      'POST', '/api/git/commit', {'path': path, 'message': message, 'stagedOnly': false});

  Future<List<String>> listFiles(String path, [String query = '']) async {
    final list =
        await _req('POST', '/api/files/list', {'path': path, 'query': query})
            as List;
    return list.map((e) => e.toString()).toList();
  }

  Future<String> readSpec(String path) async {
    final data = await _req('POST', '/api/spec/read', {'path': path});
    return (data is Map ? (data['content'] ?? '') : '').toString();
  }

  Future<void> saveSpec(String path, String content) async =>
      await _req('POST', '/api/spec/save', {'path': path, 'content': content});

  Future<void> execQuickShell(String cwd, String command) async =>
      await _req('POST', '/api/shell/exec', {'cwd': cwd, 'command': command});

  Future<List<WorktreeInfo>> listWorktrees(String path) async {
    final list =
        await _req('POST', '/api/worktrees/list', {'path': path}) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(WorktreeInfo.fromJson)
        .toList();
  }

  Future<void> createWorktree(String path, String label) async => await _req(
      'POST', '/api/worktrees/create', {'path': path, 'label': label});

  Future<void> mergeWorktree(
          String path, String branch, String wtPath) async =>
      await _req('POST', '/api/worktrees/merge',
          {'path': path, 'branch': branch, 'wtPath': wtPath});

  Future<void> removeWorktree(
          String path, String wtPath, String branch) async =>
      await _req('POST', '/api/worktrees/remove',
          {'path': path, 'wtPath': wtPath, 'branch': branch});

  Future<List<BoardCard>> saveBoardCard(Map<String, dynamic> card) async {
    final list = await _req('POST', '/api/board/cards', card) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(BoardCard.fromJson)
        .toList();
  }

  Future<List<BoardCard>> moveBoardCard(String id, String columnId) async {
    final list = await _req(
        'POST',
        '/api/board/cards/${Uri.encodeComponent(id)}/move',
        {'columnId': columnId}) as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(BoardCard.fromJson)
        .toList();
  }

  Future<List<BoardCard>> deleteBoardCard(String id) async {
    final list =
        await _req('DELETE', '/api/board/cards/${Uri.encodeComponent(id)}')
            as List;
    return list
        .whereType<Map<String, dynamic>>()
        .map(BoardCard.fromJson)
        .toList();
  }

  // Real-time WebSocket stream with exponential backoff
  WebSocketChannel connectEvents() {
    final wsBase = baseUrl.replaceFirst(RegExp(r'^http', caseSensitive: false), 'ws');
    return WebSocketChannel.connect(
      Uri.parse('$wsBase/ws?token=${Uri.encodeComponent(token)}'),
    );
  }

  void dispose() {
    _client.close();
  }
}

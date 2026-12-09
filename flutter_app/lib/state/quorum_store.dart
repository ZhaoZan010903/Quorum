import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/quorum_models.dart';
import '../services/backend_launcher.dart';
import '../services/quorum_api.dart';
import '../services/window_bridge.dart';
import '../theme/quorum_theme.dart';
import '../widgets/emil_motion.dart';

enum QuorumNav { workbench, workflow, team, settings }

enum SettingsTab { cli, api, general }

enum FleetFilter { all, active, attention }

enum DrawerTab { logs, shell, diff, worktrees, spec }

class ToastMessage {
  ToastMessage({
    required this.id,
    required this.title,
    this.body = '',
    this.kind = 'info',
  });

  final String id;
  final String title;
  final String body;
  final String kind; // info | success | warning | error
}

class QuorumStore extends ChangeNotifier {
  final BackendLauncher _launcher = BackendLauncher();
  QuorumApi? _api;
  WebSocketChannel? _ws;
  StreamSubscription<dynamic>? _wsSub;
  Timer? _wsReconnectTimer;
  int _wsRetryMs = 600;
  bool _disposed = false;

  bool booting = true;
  String? bootError;
  bool wsConnected = false;
  String version = '6.0.0';
  String baseUrl = '';

  ThemeMode themeMode = ThemeMode.light;
  bool includeAgentsMdByDefault = true;
  bool aiChanTheaterMode = true;

  // Navigation & layout
  QuorumNav activeNav = QuorumNav.workbench;
  SettingsTab activeSettingsTab = SettingsTab.cli;
  Timer? _autoSaveTimer;
  bool savingProjectConfig = false;
  bool projectConfigSaved = false;
  FleetFilter fleetFilter = FleetFilter.all;
  String searchQuery = '';
  bool sidebarOpen = true;
  double sidebarWidth = 264;
  bool drawerOpen = false;
  double drawerWidth = 410;
  DrawerTab drawerTab = DrawerTab.logs;

  // Domain data
  List<Project> projects = [];
  String activeProjectId = '';
  List<AgentProvider> providers = [];
  List<RoundtableRun> roundtables = [];
  List<WishRun> wishes = [];
  List<ChatSession> sessions = [];
  List<PromptSnippet> snippets = [];
  List<BoardColumn> boardColumns = [];
  List<BoardCard> boardCards = [];
  GitStatusInfo activeGit = const GitStatusInfo();
  List<WorktreeInfo> worktrees = [];
  String activeWorktreePath = '';
  String activeWorktreeBranch = '';

  // Active selections
  String activeRoundtableId = '';
  String activeWishId = '';
  String activeSessionId = '';

  // Editable Roundtable launcher draft
  List<RoundtableParticipant> rtDraftParticipants = [];
  String rtScenarioPreset = 'debate';
  String rtSynthesizerId = '';
  int rtMaxRounds = 0; // 0 = unlimited!
  String rtTopicDraft = '';

  // Editable Build & Visual Workflow launcher draft
  List<SavedTeam> savedTeams = [];
  String activeTeamId = '';
  List<WishTeamMember> buildDraftTeam = [];
  String buildPresetKey = 'standard';
  String buildWorkflowMode = 'leader_auto'; // leader_auto | user_defined
  String activeSavedWorkflowId = '';
  List<SavedWishWorkflow> savedWishWorkflows = [];
  String buildWorkflowPreset = 'parallel_fullstack'; // parallel_fullstack | standard | fast | deep_consensus
  List<WishWorkflowNode> buildDraftNodes = [];
  String selectedDraftNodeId = '';
  String buildTargetMode = 'new_dir'; // new_dir | worktree | current_dir
  String buildPromptDraft = '';
  bool buildAutopilot = true;
  int buildMaxHealRounds = 2;

  // Chat composer config
  String chatProviderId = '';
  String chatModel = '';
  String chatEffort = '';
  String chatPerm = 'workspace-write';
  bool chatEnablePlugins = true;
  bool chatUseWorktree = false;
  List<String> chatAttachedFiles = [];
  String chatDraft = '';

  // Engineering drawer buffers
  String rawLogText = '';
  String shellOutputText = '本地 PowerShell 工程终端（仅用于构建、测试与 Git 操作）\n';
  final List<String> shellHistory = [];
  String specText = '';

  // Toast stack
  final List<ToastMessage> toasts = [];
  int _toastSeq = 0;

  QuorumApi get api => _api!;

  Project? get activeProject {
    for (final p in projects) {
      if (p.id == activeProjectId) return p;
    }
    return projects.isNotEmpty ? projects.first : null;
  }

  /// Active workspace directory: isolated Git Worktree if selected, otherwise active project root.
  String get activeWorkspaceDir =>
      activeWorktreePath.isNotEmpty ? activeWorktreePath : (activeProject?.path ?? '');

  bool get isProbingProviders =>
      providers.any((p) => p.onlineStatus == 'probing');

  List<AgentProvider> get aiProviders {
    final list = providers
        .where((p) => p.protocol != 'shell' && p.id != 'shell-runner')
        .toList();
    list.sort((a, b) {
      int rank(AgentProvider p) => p.usable ? 0 : (p.available ? 1 : 2);
      final d = rank(a) - rank(b);
      if (d != 0) return d;
      return a.name.compareTo(b.name);
    });
    return list;
  }

  List<AgentProvider> get usableProviders =>
      aiProviders.where((p) => p.usable).toList();

  List<AgentProvider> get installedProviders =>
      aiProviders.where((p) => p.available).toList();

  /// Strictly separated Local Agent CLIs vs Cloud/Local HTTP Model APIs!
  List<AgentProvider> get cliProviders =>
      aiProviders.where((p) => p.isCli).toList();

  List<AgentProvider> get installedCliProviders =>
      cliProviders.where((p) => p.available).toList();

  List<AgentProvider> get usableCliProviders =>
      cliProviders.where((p) => p.usable).toList();

  List<AgentProvider> get httpApiProviders =>
      aiProviders.where((p) => p.isHttpApi).toList();

  List<AgentProvider> get usableHttpProviders =>
      httpApiProviders.where((p) => p.usable).toList();

  /// Ensures buildDraftTeam always has exactly 1 explicit Leader.
  void ensureSingleBuildLeader() {
    if (buildDraftTeam.isEmpty) return;
    int idx = buildDraftTeam.indexWhere((m) => m.isLeader);
    if (idx < 0) {
      idx = buildDraftTeam.indexWhere((m) => m.roleKey == 'pm');
      if (idx < 0) idx = 0;
    }
    for (int i = 0; i < buildDraftTeam.length; i++) {
      buildDraftTeam[i].isLeader = i == idx;
    }
  }

  void setBuildLeader(int index) {
    if (index < 0 || index >= buildDraftTeam.length) return;
    final newLeaderKey = buildDraftTeam[index].roleKey;
    for (int i = 0; i < buildDraftTeam.length; i++) {
      buildDraftTeam[i].isLeader = i == index;
    }
    // Keep Leader Plan & Roundtable synthesizer nodes automatically synchronized with active Leader!
    for (final n in buildDraftNodes) {
      if (n.kind == 'leader_plan') {
        n.assigneeRole = newLeaderKey;
      } else if (n.kind == 'roundtable') {
        n.synthesizerRole = newLeaderKey;
      }
    }
    scheduleSaveProjectConfig();
    notifyListeners();
  }

  void toggleAiChanTheaterMode() {
    aiChanTheaterMode = !aiChanTheaterMode;
    notifyListeners();
  }

  void openWorkflow() {
    activeNav = QuorumNav.workflow;
    notifyListeners();
  }

  void openTeam() {
    activeNav = QuorumNav.team;
    notifyListeners();
  }

  void openSettings([SettingsTab? tab]) {
    if (tab != null) activeSettingsTab = tab;
    activeNav = QuorumNav.settings;
    notifyListeners();
  }

  void setSettingsTab(SettingsTab tab) {
    activeSettingsTab = tab;
    notifyListeners();
  }

  /// Automatically persists workflow & team configuration changes to the active project (debounced).
  void scheduleSaveProjectConfig() {
    if (activeProject == null || _api == null) return;
    projectConfigSaved = false;
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(milliseconds: 550), () {
      if (!_disposed) {
        unawaited(saveBuildTeamToProject(silent: true));
      }
    });
  }

  AgentProvider? findProvider(String id) {
    for (final p in providers) {
      if (p.id == id) return p;
    }
    return null;
  }

  RoundtableRun? get activeRoundtable {
    if (activeRoundtableId.isEmpty) return null;
    for (final r in roundtables) {
      if (r.id == activeRoundtableId) return r;
    }
    return null;
  }

  SavedTeam? get activeSavedTeam {
    if (activeTeamId.isEmpty) return null;
    for (final t in savedTeams) {
      if (t.id == activeTeamId) return t;
    }
    return null;
  }

  String get activeTeamDisplayName {
    final t = activeSavedTeam;
    if (t != null) return t.name;
    return '当前团队 (${buildDraftTeam.length}人)';
  }

  SavedWishWorkflow? get activeSavedWorkflow {
    if (activeSavedWorkflowId.isEmpty) return null;
    for (final wf in savedWishWorkflows) {
      if (wf.id == activeSavedWorkflowId) return wf;
    }
    return null;
  }

  String get activeWorkflowDisplayName {
    if (buildWorkflowMode == 'leader_auto') return 'Leader 自主规划';
    final saved = activeSavedWorkflow;
    if (saved != null) return saved.name;
    return switch (buildWorkflowPreset) {
      'parallel_fullstack' => '前后端并行流程图',
      'fast' => '极速 3 节点',
      'deep_consensus' => '深度共识 6 节点',
      _ => '标准 5 节点',
    };
  }

  WishRun? get activeWish {
    if (activeWishId.isEmpty) return null;
    for (final w in wishes) {
      if (w.id == activeWishId) return w;
    }
    return null;
  }

  ChatSession? get activeSession {
    if (activeSessionId.isEmpty) return null;
    for (final s in sessions) {
      if (s.id == activeSessionId) return s;
    }
    return null;
  }

  int get runningTotal => wishes
      .where((w) => w.status == 'running' || w.status == 'waiting_approval')
      .length;

  void touch() => notifyListeners();

  void showToast(String title, [String body = '', String kind = 'info']) {
    final id = 't-${++_toastSeq}';
    toasts.add(ToastMessage(id: id, title: title, body: body, kind: kind));
    while (toasts.length > 4) {
      toasts.removeAt(0);
    }
    notifyListeners();
    Future.delayed(const Duration(milliseconds: 3400), () {
      if (_disposed) return;
      toasts.removeWhere((t) => t.id == id);
      notifyListeners();
    });
  }

  void dismissToast(String id) {
    toasts.removeWhere((t) => t.id == id);
    notifyListeners();
  }

  Future<void> init() async {
    booting = true;
    bootError = null;
    notifyListeners();
    try {
      final conn = await _launcher.start();
      baseUrl = conn.baseUrl;
      _api = QuorumApi(baseUrl: conn.baseUrl, token: conn.token);
      await _loadBootstrap();
      _connectWs();
      booting = false;
      notifyListeners();
    } catch (e) {
      booting = false;
      bootError = e.toString();
      notifyListeners();
    }
  }

  Future<void> _loadBootstrap() async {
    final data = await api.getBootstrap();
    version = (data['version'] ?? '6.0.0').toString();
    final settings = data['settings'] as Map<String, dynamic>?;
    if (settings != null) {
      themeMode =
          settings['theme'] == 'dark' ? ThemeMode.dark : ThemeMode.light;
      includeAgentsMdByDefault = settings['includeAgentsMdByDefault'] != false;
    }
    DesktopWindowBridge.syncTheme(themeMode == ThemeMode.dark);
    activeProjectId = (data['activeProjectId'] ?? '').toString();
    projects = ((data['projects'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(Project.fromJson)
        .toList();
    providers = ((data['providers'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(AgentProvider.fromJson)
        .toList();
    roundtables = ((data['roundtableRuns'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(RoundtableRun.fromJson)
        .toList();
    wishes = ((data['wishRuns'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(WishRun.fromJson)
        .toList();
    savedWishWorkflows = ((data['wishWorkflows'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(SavedWishWorkflow.fromJson)
        .toList();
    savedTeams = ((data['savedTeams'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(SavedTeam.fromJson)
        .toList();
    sessions = ((data['sessions'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ChatSession.fromJson)
        .toList();
    snippets = ((data['promptSnippets'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(PromptSnippet.fromJson)
        .toList();
    boardColumns = ((data['boardColumns'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(BoardColumn.fromJson)
        .toList();
    boardCards = ((data['boardCards'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(BoardCard.fromJson)
        .toList();
    activeGit =
        GitStatusInfo.fromJson(data['activeGit'] as Map<String, dynamic>?);

    if (sessions.isNotEmpty && activeSessionId.isEmpty) {
      activeSessionId = sessions.first.id;
    }

    await syncFromActiveProject();
  }

  Future<void> syncFromActiveProject() async {
    final proj = activeProject;
    final cfg = proj?.config;

    // 1. Chat composer defaults
    final firstUsable =
        usableProviders.isNotEmpty ? usableProviders.first : (aiProviders.isNotEmpty ? aiProviders.first : null);
    if (cfg != null && cfg.defaultProviderId.isNotEmpty) {
      chatProviderId = cfg.defaultProviderId;
      chatModel = cfg.defaultModel;
      chatEffort = cfg.defaultEffort;
      chatPerm = cfg.defaultPermissionMode;
      chatEnablePlugins = cfg.defaultEnablePlugins;
    } else if (firstUsable != null) {
      final cur = findProvider(chatProviderId);
      if (chatProviderId.isEmpty || (cur != null && !cur.usable)) {
        chatProviderId = firstUsable.id;
        chatModel = firstUsable.defaultModel.isNotEmpty
            ? firstUsable.defaultModel
            : (firstUsable.cleanModels.isNotEmpty
                ? firstUsable.cleanModels.first.slug
                : '');
        chatEffort = firstUsable.defaultEffortForModel(chatModel);
        chatEnablePlugins = true;
      }
    }

    // 2. Roundtable participants
    if (cfg != null && cfg.roundtableParticipants.length >= 2) {
      rtDraftParticipants =
          cfg.roundtableParticipants.map((p) => p.copy()).toList();
    } else {
      try {
        rtDraftParticipants =
            await api.roundtablePresetParticipants(rtScenarioPreset);
      } catch (_) {}
    }
    if (rtDraftParticipants.isNotEmpty &&
        !rtDraftParticipants.any((p) => p.id == rtSynthesizerId)) {
      rtSynthesizerId = rtDraftParticipants.first.id;
    }

    // 3. Standalone Saved Teams & Build Team + Visual Flowchart nodes
    activeTeamId = cfg?.activeTeamId ?? '';
    if (activeTeamId.isEmpty && savedTeams.isNotEmpty) {
      activeTeamId = savedTeams.first.id;
    }
    if (cfg != null && cfg.wishTeam.isNotEmpty) {
      buildDraftTeam = cfg.wishTeam.map((m) => m.copy()).toList();
      buildAutopilot = cfg.autopilot;
      buildMaxHealRounds = cfg.maxHealRounds;
    } else if (activeSavedTeam != null && activeSavedTeam!.members.isNotEmpty) {
      buildDraftTeam = activeSavedTeam!.members.map((m) => m.copy()).toList();
    } else {
      try {
        buildDraftTeam = await api.wishTeamPreview(buildPresetKey);
      } catch (_) {}
    }
    ensureSingleBuildLeader();

    buildWorkflowMode = (cfg != null && cfg.workflowMode.isNotEmpty)
        ? cfg.workflowMode
        : 'leader_auto';
    activeSavedWorkflowId = cfg?.savedWorkflowId ?? '';

    if (cfg != null && cfg.workflowNodes.isNotEmpty) {
      buildWorkflowPreset =
          cfg.workflowPreset.isNotEmpty ? cfg.workflowPreset : 'standard';
      buildDraftNodes = cfg.workflowNodes.map((n) => n.copy()).toList();
    } else if (activeSavedWorkflow != null &&
        activeSavedWorkflow!.nodes.isNotEmpty) {
      buildDraftNodes =
          activeSavedWorkflow!.nodes.map((n) => n.copy()).toList();
    } else {
      await loadWorkflowPreset(buildWorkflowPreset, silent: true);
    }
    if (buildDraftNodes.isNotEmpty &&
        !buildDraftNodes.any((n) => n.id == selectedDraftNodeId)) {
      selectedDraftNodeId = buildDraftNodes.first.id;
    }

    // 4. Worktrees & AGENTS.md
    if (proj != null) {
      unawaited(refreshWorktrees());
      unawaited(refreshSpec());
    }
    notifyListeners();
  }

  Future<void> selectWorktree(WorktreeInfo? wt) async {
    if (wt == null || wt.isMain) {
      activeWorktreePath = '';
      activeWorktreeBranch = '';
    } else {
      activeWorktreePath = wt.path;
      activeWorktreeBranch = wt.branch;
    }
    notifyListeners();
    await Future.wait([refreshGit(), refreshSpec()]);
    showToast(
      activeWorktreeBranch.isNotEmpty
          ? '已切换到隔离 Worktree'
          : '已切回主工作区',
      activeWorktreeBranch.isNotEmpty
          ? '$activeWorktreeBranch · $activeWorktreePath'
          : (activeProject?.path ?? ''),
      'info',
    );
  }

  void _connectWs() {
    if (_disposed || _api == null) return;
    _wsSub?.cancel();
    try {
      _ws = api.connectEvents();
      wsConnected = true;
      _wsRetryMs = 600;
      notifyListeners();
      _wsSub = _ws!.stream.listen(
        (raw) {
          try {
            final ev = jsonDecode(raw.toString()) as Map<String, dynamic>;
            _handleEvent(ev);
          } catch (_) {}
        },
        onDone: _scheduleWsReconnect,
        onError: (_) => _scheduleWsReconnect(),
      );
    } catch (_) {
      _scheduleWsReconnect();
    }
  }

  void _scheduleWsReconnect() {
    if (_disposed) return;
    wsConnected = false;
    notifyListeners();
    _wsReconnectTimer?.cancel();
    _wsReconnectTimer = Timer(Duration(milliseconds: _wsRetryMs), () {
      _wsRetryMs = (_wsRetryMs * 1.6).round().clamp(600, 5000);
      _connectWs();
    });
  }

  void _handleEvent(Map<String, dynamic> ev) {
    final kind = (ev['kind'] ?? '').toString();
    switch (kind) {
      case 'providers_updated':
        providers = ((ev['providers'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(AgentProvider.fromJson)
            .toList();
        unawaited(syncFromActiveProject());
        return;

      case 'roundtable_updated':
        final run = RoundtableRun.fromJson(
            Map<String, dynamic>.from(ev['run'] as Map));
        final prevIdx = roundtables.indexWhere((r) => r.id == run.id);
        final justAgreed = prevIdx >= 0 &&
            roundtables[prevIdx].status != 'consensus' &&
            run.status == 'consensus';
        if (prevIdx >= 0) {
          roundtables[prevIdx] = run;
        } else {
          roundtables.insert(0, run);
        }
        if (justAgreed) {
          showToast('圆桌会议达成共识', '${run.title} · 最终定案已自动生成', 'success');
        }
        notifyListeners();
        return;

      case 'roundtable_turn_delta':
        final ch = (ev['channel'] ?? '').toString();
        final delta = (ev['delta'] ?? '').toString();
        if (ch == 'log') {
          _appendRawLog(delta);
          return;
        }
        final rtId = (ev['roundtable_id'] ?? '').toString();
        final turnId = (ev['turn_id'] ?? '').toString();
        for (final r in roundtables) {
          if (r.id != rtId) continue;
          for (final t in r.turns) {
            if (t.id != turnId) continue;
            if (ch == 'text') t.content += delta;
            if (ch == 'replace_text') t.content = delta;
            if (ch == 'thinking') t.thinking += delta;
            notifyListeners();
            return;
          }
        }
        return;

      case 'roundtable_turn_tool':
        final rtId = (ev['roundtable_id'] ?? '').toString();
        final turnId = (ev['turn_id'] ?? '').toString();
        final tc = ToolCallItem.fromJson(
            Map<String, dynamic>.from(ev['tool_call'] as Map));
        for (final r in roundtables) {
          if (r.id != rtId) continue;
          for (final t in r.turns) {
            if (t.id != turnId) continue;
            t.toolCalls.add(tc);
            notifyListeners();
            return;
          }
        }
        return;

      case 'wish_updated':
        final run =
            WishRun.fromJson(Map<String, dynamic>.from(ev['run'] as Map));
        final idx = wishes.indexWhere((w) => w.id == run.id);
        final justDone =
            idx >= 0 && wishes[idx].status != 'completed' && run.status == 'completed';
        if (idx >= 0) {
          wishes[idx] = run;
        } else {
          wishes.insert(0, run);
        }
        if (justDone) {
          showToast(
              '协作开发成品已交付', '${run.title} · 共 ${run.deliverableFiles.length} 个文件', 'success');
        }
        notifyListeners();
        return;

      case 'wish_message_delta':
        final wId = (ev['wish_id'] ?? '').toString();
        final mId = (ev['message_id'] ?? '').toString();
        final ch = (ev['channel'] ?? '').toString();
        final delta = (ev['delta'] ?? '').toString();
        for (final w in wishes) {
          if (w.id != wId) continue;
          for (final m in w.messages) {
            if (m.id != mId) continue;
            if (ch == 'replace_text') {
              m.content = delta;
            } else {
              m.content += delta;
            }
            notifyListeners();
            return;
          }
        }
        return;

      case 'wish_module_delta':
        final wId = (ev['wish_id'] ?? '').toString();
        final mId = (ev['module_id'] ?? '').toString();
        final ch = (ev['channel'] ?? '').toString();
        final delta = (ev['delta'] ?? '').toString();
        for (final w in wishes) {
          if (w.id != wId) continue;
          for (final mod in w.modules) {
            if (mod.id != mId) continue;
            if (ch == 'replace_text') {
              mod.output = delta;
            } else {
              mod.output += delta;
            }
            notifyListeners();
            return;
          }
        }
        return;

      case 'session_updated':
        final s = ChatSession.fromJson(
            Map<String, dynamic>.from(ev['session'] as Map));
        final idx = sessions.indexWhere((x) => x.id == s.id);
        if (idx >= 0) {
          sessions[idx] = s;
        } else {
          sessions.insert(0, s);
        }
        notifyListeners();
        return;

      case 'session_turn_delta':
        final ch = (ev['channel'] ?? '').toString();
        final delta = (ev['delta'] ?? '').toString();
        if (ch == 'log') {
          _appendRawLog(delta);
          return;
        }
        final sId = (ev['session_id'] ?? '').toString();
        final tId = (ev['turn_id'] ?? '').toString();
        for (final s in sessions) {
          if (s.id != sId) continue;
          for (final t in s.turns) {
            if (t.id != tId) continue;
            if (ch == 'text') t.response += delta;
            if (ch == 'replace_text') t.response = delta;
            if (ch == 'thinking') t.thinking += delta;
            notifyListeners();
            return;
          }
        }
        return;

      case 'session_turn_tool':
        final sId = (ev['session_id'] ?? '').toString();
        final tId = (ev['turn_id'] ?? '').toString();
        final tc = ToolCallItem.fromJson(
            Map<String, dynamic>.from(ev['tool_call'] as Map));
        for (final s in sessions) {
          if (s.id != sId) continue;
          for (final t in s.turns) {
            if (t.id != tId) continue;
            t.toolCalls.add(tc);
            notifyListeners();
            return;
          }
        }
        return;

      case 'git_updated':
        final proj = activeProject;
        final path = (ev['project_path'] ?? '').toString();
        if (proj != null &&
            proj.path.toLowerCase() == path.toLowerCase()) {
          activeGit = GitStatusInfo.fromJson(
              Map<String, dynamic>.from(ev['status'] as Map));
          notifyListeners();
        }
        return;

      case 'board_updated':
        boardColumns = ((ev['columns'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(BoardColumn.fromJson)
            .toList();
        boardCards = ((ev['cards'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(BoardCard.fromJson)
            .toList();
        notifyListeners();
        return;

      case 'shell_output':
        final chunk = (ev['chunk'] ?? '').toString();
        final done = ev['done'] == true;
        final code = ev['exit_code'];
        shellOutputText += chunk;
        if (done) shellOutputText += '\n[exit ${code ?? 0}]\n';
        if (shellOutputText.length > 160000) {
          shellOutputText = shellOutputText.substring(shellOutputText.length - 80000);
        }
        notifyListeners();
        return;
    }
  }

  void _appendRawLog(String line) {
    if (line.isEmpty) return;
    rawLogText += (rawLogText.isEmpty ? '' : '\n') + line;
    if (rawLogText.length > 160000) {
      rawLogText = rawLogText.substring(rawLogText.length - 80000);
    }
    notifyListeners();
  }

  // ─── Navigation & Chrome Actions ──────────────────────────────────────────

  void setNav(QuorumNav nav) {
    activeNav = nav;
    notifyListeners();
  }

  void setFleetFilter(FleetFilter f) {
    fleetFilter = f;
    notifyListeners();
  }

  void setSearchQuery(String q) {
    searchQuery = q;
    notifyListeners();
  }

  void toggleSidebar() {
    sidebarOpen = !sidebarOpen;
    notifyListeners();
  }

  void resizeSidebar(double next) {
    sidebarWidth = next.clamp(220.0, 360.0);
    notifyListeners();
  }

  void openDrawer([DrawerTab? tab]) {
    drawerOpen = true;
    if (tab != null) drawerTab = tab;
    if (drawerTab == DrawerTab.diff) unawaited(refreshGit());
    if (drawerTab == DrawerTab.worktrees) unawaited(refreshWorktrees());
    if (drawerTab == DrawerTab.spec) unawaited(refreshSpec());
    notifyListeners();
  }

  void toggleDrawer([DrawerTab? tab]) {
    if (tab != null && (!drawerOpen || drawerTab != tab)) {
      openDrawer(tab);
    } else {
      drawerOpen = !drawerOpen;
      if (drawerOpen) openDrawer(drawerTab);
      notifyListeners();
    }
  }

  void resizeDrawer(double next) {
    drawerWidth = next.clamp(300.0, 720.0);
    notifyListeners();
  }

  Future<void> toggleTheme() async {
    themeMode =
        themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    DesktopWindowBridge.syncTheme(themeMode == ThemeMode.dark);
    notifyListeners();
    try {
      await api.saveSettings({
        'theme': themeMode == ThemeMode.dark ? 'dark' : 'light',
        'autoCompactTurns': 12,
        'watchGitFiles': true,
        'includeAgentsMdByDefault': includeAgentsMdByDefault,
      });
    } catch (_) {}
  }

  // ─── Project, Git, Worktree, Shell & Spec ─────────────────────────────────

  Future<void> switchProject(String id) async {
    try {
      final res = await api.setActiveProject(id);
      activeProjectId = id;
      activeWorktreePath = '';
      activeWorktreeBranch = '';
      if (res['git'] is Map) {
        activeGit =
            GitStatusInfo.fromJson(Map<String, dynamic>.from(res['git'] as Map));
      }
      await syncFromActiveProject();
    } catch (e) {
      showToast('切换项目失败', e.toString(), 'error');
    }
  }

  Future<void> pickAndAddProject() async {
    try {
      final res = await api.pickProject();
      if (res['cancelled'] == true) return;
      if (res['project'] is Map) {
        final proj = Project.fromJson(
            Map<String, dynamic>.from(res['project'] as Map));
        final idx = projects.indexWhere((p) => p.id == proj.id);
        if (idx >= 0) {
          projects[idx] = proj;
        } else {
          projects.insert(0, proj);
        }
        activeProjectId = proj.id;
        activeGit = await api.gitInspect(proj.path);
        showToast('已切换项目目录', proj.path, 'success');
        await syncFromActiveProject();
      }
    } catch (e) {
      showToast('添加项目失败', e.toString(), 'error');
    }
  }

  Future<void> refreshGit() async {
    final cwd = activeWorkspaceDir;
    if (cwd.isEmpty) return;
    try {
      activeGit = await api.gitInspect(cwd);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> refreshWorktrees() async {
    final proj = activeProject;
    if (proj == null) return;
    try {
      worktrees = await api.listWorktrees(proj.path);
      if (activeWorktreePath.isNotEmpty &&
          !worktrees.any((w) => w.path == activeWorktreePath)) {
        activeWorktreePath = '';
        activeWorktreeBranch = '';
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> refreshSpec() async {
    final cwd = activeWorkspaceDir;
    if (cwd.isEmpty) return;
    try {
      specText = await api.readSpec(cwd);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> saveSpec(String content) async {
    final cwd = activeWorkspaceDir;
    if (cwd.isEmpty) return;
    try {
      await api.saveSpec(cwd, content);
      specText = content;
      showToast('AGENTS.md 已保存', cwd, 'success');
      notifyListeners();
    } catch (e) {
      showToast('保存失败', e.toString(), 'error');
    }
  }

  Future<void> runShellCommand(String cmd) async {
    final clean = cmd.trim();
    if (clean.isEmpty) return;
    final cwd = activeSession?.worktreePath.isNotEmpty == true
        ? activeSession!.worktreePath
        : activeWorkspaceDir;
    shellHistory.remove(clean);
    shellHistory.insert(0, clean);
    if (shellHistory.length > 40) shellHistory.removeLast();
    shellOutputText += '\n\$ $clean\n';
    notifyListeners();
    try {
      await api.execQuickShell(cwd, clean);
    } catch (e) {
      shellOutputText += '[错误] $e\n';
      notifyListeners();
    }
  }

  Future<void> rescanProviders() async {
    showToast('正在并发实测所有 AI CLI 可用性、订阅额度与官方插件...', '', 'info');
    try {
      providers = await api.scanProviders();
      showToast('探测完成', '${usableProviders.length} 个 AI 引擎立即可用', 'success');
      await syncFromActiveProject();
    } catch (e) {
      showToast('探测失败', e.toString(), 'error');
    }
  }

  Future<void> testProvider(String id) async {
    showToast('正在实测可用性、订阅额度与官方插件...', id, 'info');
    try {
      final tested = await api.testProviderOnline(id);
      final idx = providers.indexWhere((p) => p.id == tested.id);
      if (idx >= 0) providers[idx] = tested;
      showToast(
        '${tested.name} · ${onlineStatusLabel(tested.onlineStatus)}',
        tested.onlineDetail.isNotEmpty ? tested.onlineDetail : tested.statusNote,
        tested.usable
            ? 'success'
            : (tested.onlineStatus == 'unconfigured' ||
                    tested.onlineStatus == 'auth_required'
                ? 'warning'
                : 'error'),
      );
      notifyListeners();
    } catch (e) {
      showToast('测试失败', e.toString(), 'error');
    }
  }

  /// Injects Git Diff review feedback directly into the unified Workbench.
  void injectFeedbackToActiveView(String snippet) {
    activeNav = QuorumNav.workbench;
    final run = activeWish;
    if (run != null &&
        (run.status == 'running' || run.status == 'waiting_approval')) {
      unawaited(api.addWishBossNote(run.id, snippet));
      showToast('已作为实时指导发送给当前工作流', '', 'success');
      notifyListeners();
      return;
    }
    buildPromptDraft =
        buildPromptDraft.isEmpty ? snippet : '$buildPromptDraft\n\n$snippet';
    if (run != null) {
      activeWishId = '';
    }
    showToast('已将 Diff 批注写入工作台需求框', '可直接启动工作流修复', 'success');
    notifyListeners();
  }

  // ─── Unified Workbench & Visual Workflow Actions ──────────────────────────

  void startNewBuild() {
    activeNav = QuorumNav.workbench;
    activeWishId = '';
    notifyListeners();
  }

  void openBuild(String id) {
    activeNav = QuorumNav.workbench;
    activeWishId = id;
    notifyListeners();
  }

  Future<void> loadBuildPreset(String preset) async {
    try {
      buildPresetKey = preset;
      buildDraftTeam = await api.wishTeamPreview(preset);
      ensureSingleBuildLeader();
      await loadWorkflowPreset(buildWorkflowPreset, silent: true);
      scheduleSaveProjectConfig();
      notifyListeners();
    } catch (e) {
      showToast('切换团队编制失败', e.toString(), 'error');
    }
  }

  // ─── Standalone Saved Teams Library (Team 1, Team 2, ...) ─────────────────

  void selectSavedTeam(SavedTeam team) {
    activeTeamId = team.id;
    buildDraftTeam = team.members.map((m) => m.copy()).toList();
    ensureSingleBuildLeader();
    scheduleSaveProjectConfig();
    showToast('已切换团队', '${team.name}（${team.members.length} 人）', 'info');
    notifyListeners();
  }

  Future<SavedTeam?> saveCurrentAsNewTeam({
    required String name,
    String description = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      showToast('请输入团队名称', '', 'warning');
      return null;
    }
    ensureSingleBuildLeader();
    final t = SavedTeam(
      id: '',
      name: cleanName,
      description: description.trim(),
      members: buildDraftTeam.map((m) => m.copy()).toList(),
    );
    try {
      final saved = await api.saveTeam(t);
      savedTeams.removeWhere((x) => x.id == saved.id);
      savedTeams.add(saved);
      activeTeamId = saved.id;
      scheduleSaveProjectConfig();
      showToast('已新建独立团队', saved.name, 'success');
      notifyListeners();
      return saved;
    } catch (e) {
      showToast('保存团队失败', e.toString(), 'error');
      return null;
    }
  }

  Future<void> updateActiveSavedTeam({String? newName, String? newDesc}) async {
    final cur = activeSavedTeam;
    if (cur == null) return;
    ensureSingleBuildLeader();
    final next = SavedTeam(
      id: cur.id,
      name: (newName ?? cur.name).trim(),
      description: (newDesc ?? cur.description).trim(),
      members: buildDraftTeam.map((m) => m.copy()).toList(),
    );
    try {
      final saved = await api.saveTeam(next);
      final idx = savedTeams.indexWhere((x) => x.id == saved.id);
      if (idx >= 0) {
        savedTeams[idx] = saved;
      } else {
        savedTeams.add(saved);
      }
      scheduleSaveProjectConfig();
      showToast('已保存「${saved.name}」', '${saved.members.length} 名成员', 'success');
      notifyListeners();
    } catch (e) {
      showToast('保存团队失败', e.toString(), 'error');
    }
  }

  Future<void> deleteSavedTeam(String id) async {
    if (savedTeams.length <= 1) {
      showToast('至少保留 1 支团队', '', 'warning');
      return;
    }
    try {
      await api.deleteTeam(id);
      savedTeams.removeWhere((x) => x.id == id);
      if (activeTeamId == id && savedTeams.isNotEmpty) {
        selectSavedTeam(savedTeams.first);
      } else {
        scheduleSaveProjectConfig();
        notifyListeners();
      }
      showToast('已删除团队', '', 'info');
    } catch (e) {
      showToast('删除团队失败', e.toString(), 'error');
    }
  }

  void quickAddRoleToTeam(String preset) {
    final prov = usableProviders.isNotEmpty
        ? usableProviders.first
        : (aiProviders.isNotEmpty ? aiProviders.first : null);
    final provId = prov?.id ?? 'agy';
    final models = prov?.cleanModels ?? const <ModelOption>[];
    final usedModels = buildDraftTeam.map((m) => m.model).toSet();
    final freshModel = models.where((m) => !usedModels.contains(m.slug)).firstOrNull;
    final modelSlug = freshModel?.slug ??
        (models.isNotEmpty
            ? models[buildDraftTeam.length % models.length].slug
            : (prov?.defaultModel ?? ''));
    final effort = prov?.defaultEffortForModel(modelSlug) ?? 'high';
    final seq = buildDraftTeam.length + 1;

    final ({
      String key,
      String title,
      String perm,
      String color,
      String resp,
      String deliv
    }) spec = switch (preset) {
      'frontend' => (
          key: 'frontend_$seq',
          title: '前端工程师',
          perm: 'workspace-write',
          color: '#4f46e5',
          resp: '负责页面架构、视觉交互、样式系统与前端状态联动，与后端并行开发。',
          deliv: '页面视图、样式与交互脚本',
        ),
      'backend' => (
          key: 'backend_$seq',
          title: '后端与逻辑工程师',
          perm: 'workspace-write',
          color: '#0f766e',
          resp: '负责核心业务引擎、API/数据结构、存储与算法逻辑实现，遵守共享接口契约。',
          deliv: '核心逻辑与数据模块',
        ),
      'designer' => (
          key: 'designer_$seq',
          title: '视觉与交互设计',
          perm: 'workspace-write',
          color: '#db2777',
          resp: '负责设计系统、同心圆角、响应式布局与顺滑微动效，杜绝模板感。',
          deliv: 'UI 原型与样式规范',
        ),
      'qa' => (
          key: 'qa_$seq',
          title: '独立测试验收',
          perm: 'read-only',
          color: '#b45309',
          resp: '独立审查代码质量、构建命令、静态引用与边界异常并给出打分和修复指引。',
          deliv: '结构化验收报告',
        ),
      _ => (
          key: 'worker_$seq',
          title: '专员 #$seq',
          perm: 'workspace-write',
          color: '#0284c7',
          resp: '负责承担指定节点或模块的开发、联调与重构任务。',
          deliv: '对应模块可运行代码',
        ),
    };

    buildDraftTeam.add(WishTeamMember(
      roleKey: spec.key,
      roleTitle: spec.title,
      isLeader: buildDraftTeam.isEmpty,
      providerId: provId,
      model: modelSlug,
      effort: effort,
      permissionMode: spec.perm,
      enablePlugins: true,
      responsibility: spec.resp,
      deliverables: spec.deliv,
      color: spec.color,
    ));
    ensureSingleBuildLeader();
    scheduleSaveProjectConfig();
    notifyListeners();
  }

  /// Smartly distributes distinct available model families (e.g. Claude / Gemini / GPT / DeepSeek)
  /// across the active team members using real usable providers & models on this machine.
  void diversifyTeamModels() {
    if (buildDraftTeam.isEmpty) return;
    final pool = <({String providerId, String model, String effort})>[];
    final seenFamily = <String>{};

    // Gather distinct model families from usable providers first, then remaining clean models
    final orderedProvs = usableProviders.isNotEmpty ? usableProviders : aiProviders;
    for (final p in orderedProvs) {
      for (final m in p.cleanModels) {
        final slug = m.slug.toLowerCase();
        final fam = slug.contains('claude') || slug.contains('opus') || slug.contains('sonnet')
            ? 'claude'
            : (slug.contains('gemini') || slug.contains('neon') || slug.contains('carbon')
                ? 'gemini'
                : (slug.contains('gpt') || slug.contains('codex') || slug.contains('o3') || slug.contains('o4')
                    ? 'gpt'
                    : (slug.contains('deepseek')
                        ? 'deepseek'
                        : (slug.contains('grok')
                            ? 'grok'
                            : (slug.contains('qwen')
                                ? 'qwen'
                                : (slug.contains('glm')
                                    ? 'glm'
                                    : (slug.contains('kimi') ? 'kimi' : m.slug)))))));
        if (seenFamily.add(fam)) {
          pool.add((
            providerId: p.id,
            model: m.slug,
            effort: p.defaultEffortForModel(m.slug),
          ));
        }
      }
    }
    if (pool.length <= 1) {
      // Fallback: rotate distinct clean model slugs even within same family
      for (final p in orderedProvs) {
        for (final m in p.cleanModels) {
          if (!pool.any((x) => x.providerId == p.id && x.model == m.slug)) {
            pool.add((
              providerId: p.id,
              model: m.slug,
              effort: p.defaultEffortForModel(m.slug),
            ));
          }
        }
      }
    }
    if (pool.isEmpty) return;

    for (int i = 0; i < buildDraftTeam.length; i++) {
      final pick = pool[i % pool.length];
      final m = buildDraftTeam[i];
      m.providerId = pick.providerId;
      m.model = pick.model;
      if (pick.effort.isNotEmpty) m.effort = pick.effort;
    }
    scheduleSaveProjectConfig();
    showToast('已按本机可用模型混编团队', '共分配 ${pool.length} 组可用模型', 'success');
    notifyListeners();
  }

  /// Ensures every node in `buildDraftNodes` has explicit `dependsOn` before adding a parallel branch.
  void _materializeExplicitDepsIfLinear() {
    final ids = buildDraftNodes.map((n) => n.id).toSet();
    final hasExplicit = buildDraftNodes.any(
      (n) => n.dependsOn.any((d) => d != n.id && ids.contains(d)),
    );
    if (!hasExplicit && buildDraftNodes.length > 1) {
      for (int i = 1; i < buildDraftNodes.length; i++) {
        buildDraftNodes[i].dependsOn = [buildDraftNodes[i - 1].id];
      }
    }
  }

  /// 1-click Fork: adds a parallel sibling node sharing the exact same upstream `dependsOn`!
  /// Any downstream node that depended on `sibling` automatically merges the new branch too!
  void addParallelBranchNode(WishWorkflowNode sibling) {
    _materializeExplicitDepsIfLinear();
    final coderKey = buildDraftTeam
            .where((m) => !m.isLeader && m.roleKey != sibling.assigneeRole)
            .firstOrNull
            ?.roleKey ??
        (buildDraftTeam.isNotEmpty ? buildDraftTeam.first.roleKey : 'coder');
    final seq = buildDraftNodes.length + 1;
    final newId = 'branch_${DateTime.now().millisecondsSinceEpoch % 10000}_$seq';
    final branch = WishWorkflowNode(
      id: newId,
      name: '并行分支 #$seq',
      kind: 'agent_step',
      dependsOn: List<String>.from(sibling.dependsOn),
      granularity: sibling.granularity,
      leaderAuthoredPrompt: true,
      assigneeRole: coderKey,
      participantRoles: [coderKey],
      permissionMode: 'workspace-write',
      instruction: '与「${sibling.name}」同步并行执行，遵守共享接口契约互不覆盖文件',
    );
    final sibIdx = buildDraftNodes.indexWhere((n) => n.id == sibling.id);
    if (sibIdx >= 0) {
      buildDraftNodes.insert(sibIdx + 1, branch);
    } else {
      buildDraftNodes.add(branch);
    }
    // Automatically join into immediate downstream node(s) that depended on sibling!
    for (final n in buildDraftNodes) {
      if (n.id != newId && n.dependsOn.contains(sibling.id)) {
        n.dependsOn.add(newId);
      }
    }
    selectedDraftNodeId = newId;
    scheduleSaveProjectConfig();
    notifyListeners();
  }

  /// 1-click Append Downstream node connected directly from `parent`.
  void addDownstreamNode(WishWorkflowNode parent, [String kind = 'agent_step']) {
    _materializeExplicitDepsIfLinear();
    final prevLen = buildDraftNodes.length;
    addWorkflowNode(kind);
    if (buildDraftNodes.length > prevLen) {
      final created = buildDraftNodes.last;
      created.dependsOn = [parent.id];
      scheduleSaveProjectConfig();
      notifyListeners();
    }
  }

  /// Cycle check: returns true if making `nodeId` depend on `upstreamId` would form a cycle.
  bool _wouldCreateCycle(String nodeId, String upstreamId) {
    if (nodeId == upstreamId) return true;
    final byId = {for (final n in buildDraftNodes) n.id: n};
    final visited = <String>{};
    final stack = <String>[upstreamId];
    while (stack.isNotEmpty) {
      final cur = stack.removeLast();
      if (cur == nodeId) return true;
      if (!visited.add(cur)) continue;
      final n = byId[cur];
      if (n != null) {
        stack.addAll(n.dependsOn);
      }
    }
    return false;
  }

  void toggleNodeDependency(WishWorkflowNode node, String upstreamId) {
    if (upstreamId == node.id) return;
    _materializeExplicitDepsIfLinear();
    if (node.dependsOn.contains(upstreamId)) {
      node.dependsOn.remove(upstreamId);
    } else {
      if (_wouldCreateCycle(node.id, upstreamId)) {
        showToast('无法连接该上游', '会产生循环依赖（需要打回重做请在检验/人工节点配置「不通过跳转」）', 'warning');
        return;
      }
      node.dependsOn.add(upstreamId);
    }
    scheduleSaveProjectConfig();
    notifyListeners();
  }

  /// Frees a node into an independent parallel root/start node (zero upstream dependencies).
  void clearNodeDependencies(WishWorkflowNode node) {
    _materializeExplicitDepsIfLinear();
    node.dependsOn = [];
    scheduleSaveProjectConfig();
    notifyListeners();
  }

  /// Freely switches a node's execution kind in-place while preserving name, wiring, and granularity.
  void changeWorkflowNodeKind(WishWorkflowNode node, String newKind) {
    if (node.kind == newKind) return;
    final leaderKey = buildDraftTeam
            .where((m) => m.isLeader)
            .firstOrNull
            ?.roleKey ??
        (buildDraftTeam.isNotEmpty ? buildDraftTeam.first.roleKey : 'pm');
    final workerKeys = buildDraftTeam
        .where((m) => !m.isLeader)
        .map((m) => m.roleKey)
        .toList();
    final qaKey = buildDraftTeam
            .where((m) => m.roleKey == 'qa')
            .firstOrNull
            ?.roleKey ??
        leaderKey;
    final coderKey = buildDraftTeam
            .where((m) => m.roleKey == 'coder' || m.roleKey == 'dev')
            .firstOrNull
            ?.roleKey ??
        (workerKeys.isNotEmpty ? workerKeys.first : leaderKey);

    node.kind = newKind;
    switch (newKind) {
      case 'roundtable':
        if (node.participantRoles.isEmpty) {
          node.participantRoles = buildDraftTeam.map((m) => m.roleKey).toList();
        }
        if (node.synthesizerRole.isEmpty) node.synthesizerRole = leaderKey;
        node.permissionMode = 'read-only';
      case 'leader_plan':
        node.assigneeRole = leaderKey;
        node.permissionMode = 'read-only';
      case 'parallel_dev':
        if (node.participantRoles.isEmpty) {
          node.participantRoles =
              workerKeys.isNotEmpty ? workerKeys : [leaderKey];
        }
        node.permissionMode = 'workspace-write';
      case 'verify_gate':
        if (node.assigneeRole.isEmpty) node.assigneeRole = qaKey;
        if (node.fixRole.isEmpty) node.fixRole = coderKey;
        node.permissionMode = 'read-only';
      case 'human_gate':
        node.leaderAuthoredPrompt = false;
        node.permissionMode = 'read-only';
      default: // agent_step
        if (node.participantRoles.isEmpty) {
          node.participantRoles = [
            node.assigneeRole.isNotEmpty ? node.assigneeRole : coderKey,
          ];
        }
        if (node.assigneeRole.isEmpty) {
          node.assigneeRole = node.participantRoles.first;
        }
        node.permissionMode = 'workspace-write';
    }
    scheduleSaveProjectConfig();
    notifyListeners();
  }

  /// Duplicates an existing node right beside it (as a parallel sibling sharing the same upstream!).
  void duplicateWorkflowNode(WishWorkflowNode source) {
    _materializeExplicitDepsIfLinear();
    final seq = buildDraftNodes.length + 1;
    final copy = source.copy();
    copy.id = '${source.kind}_${DateTime.now().millisecondsSinceEpoch % 10000}_$seq';
    copy.name = '${source.name} (副本)';
    final idx = buildDraftNodes.indexWhere((n) => n.id == source.id);
    if (idx >= 0) {
      buildDraftNodes.insert(idx + 1, copy);
    } else {
      buildDraftNodes.add(copy);
    }
    selectedDraftNodeId = copy.id;
    scheduleSaveProjectConfig();
    showToast('已复制节点', copy.name, 'success');
    notifyListeners();
  }

  /// Starts a completely blank custom workflow canvas with a single editable starting node.
  void resetBlankWorkflow() {
    final leaderKey = buildDraftTeam
            .where((m) => m.isLeader)
            .firstOrNull
            ?.roleKey ??
        (buildDraftTeam.isNotEmpty ? buildDraftTeam.first.roleKey : 'pm');
    final coderKey = buildDraftTeam
            .where((m) => !m.isLeader)
            .firstOrNull
            ?.roleKey ??
        leaderKey;
    final id = 'start_${DateTime.now().millisecondsSinceEpoch % 10000}';
    activeSavedWorkflowId = '';
    buildWorkflowMode = 'user_defined';
    buildDraftNodes = [
      WishWorkflowNode(
        id: id,
        name: '起始节点',
        kind: 'agent_step',
        dependsOn: const [],
        granularity: 'standard',
        leaderAuthoredPrompt: true,
        assigneeRole: coderKey,
        participantRoles: [coderKey],
        permissionMode: 'workspace-write',
      ),
    ];
    selectedDraftNodeId = id;
    scheduleSaveProjectConfig();
    showToast('已切换为空白自定义画布', '可自由添加节点、设置并行分支与连线', 'info');
    notifyListeners();
  }

  /// Fully free custom node creation (custom name, kind, upstream wiring, granularity, members, prompt).
  WishWorkflowNode addCustomWorkflowNode({
    required String name,
    required String kind,
    List<String> dependsOn = const [],
    String granularity = 'standard',
    List<String> participantRoles = const [],
    String assigneeRole = '',
    String workerPrompt = '',
    bool leaderAuthoredPrompt = true,
    String instruction = '',
    String permissionMode = '',
    bool pauseForReview = false,
  }) {
    _materializeExplicitDepsIfLinear();
    final leaderKey = buildDraftTeam
            .where((m) => m.isLeader)
            .firstOrNull
            ?.roleKey ??
        (buildDraftTeam.isNotEmpty ? buildDraftTeam.first.roleKey : 'pm');
    final workerKeys = buildDraftTeam
        .where((m) => !m.isLeader)
        .map((m) => m.roleKey)
        .toList();
    final qaKey = buildDraftTeam
            .where((m) => m.roleKey == 'qa')
            .firstOrNull
            ?.roleKey ??
        leaderKey;
    final coderKey = buildDraftTeam
            .where((m) => m.roleKey == 'coder' || m.roleKey == 'dev')
            .firstOrNull
            ?.roleKey ??
        (workerKeys.isNotEmpty ? workerKeys.first : leaderKey);
    final devNodeId = buildDraftNodes
            .where((n) => n.kind == 'parallel_dev' || n.kind == 'agent_step')
            .lastOrNull
            ?.id ??
        (buildDraftNodes.isNotEmpty ? buildDraftNodes.first.id : '');

    final seq = buildDraftNodes.length + 1;
    final id = '${kind}_${DateTime.now().millisecondsSinceEpoch % 10000}_$seq';
    final cleanName = name.trim().isEmpty ? '自定义节点 #$seq' : name.trim();
    final roles = participantRoles.isNotEmpty
        ? List<String>.from(participantRoles)
        : (kind == 'roundtable'
            ? buildDraftTeam.map((m) => m.roleKey).toList()
            : kind == 'parallel_dev'
                ? (workerKeys.isNotEmpty ? workerKeys : [leaderKey])
                : [assigneeRole.isNotEmpty ? assigneeRole : coderKey]);
    final effAssignee = assigneeRole.isNotEmpty
        ? assigneeRole
        : (kind == 'leader_plan'
            ? leaderKey
            : kind == 'verify_gate'
                ? qaKey
                : roles.first);
    final effPerm = permissionMode.isNotEmpty
        ? permissionMode
        : ((kind == 'agent_step' || kind == 'parallel_dev')
            ? 'workspace-write'
            : 'read-only');

    final node = WishWorkflowNode(
      id: id,
      name: cleanName,
      kind: kind,
      dependsOn: List<String>.from(dependsOn),
      granularity: granularity,
      leaderAuthoredPrompt:
          kind == 'human_gate' || kind == 'leader_plan' ? false : leaderAuthoredPrompt,
      assigneeRole: effAssignee,
      participantRoles: roles,
      synthesizerRole: kind == 'roundtable' ? leaderKey : '',
      consensusMode: kind == 'roundtable' ? 'unanimous' : 'single_pass',
      maxRounds: kind == 'roundtable' ? 3 : 3,
      pauseForReview: pauseForReview,
      requireApproval: kind == 'leader_plan' ? !buildAutopilot : false,
      runStaticChecks: kind == 'verify_gate',
      useAiJudge: kind == 'verify_gate',
      minScore: 85,
      failStrategy: 'by_owner',
      fixRole: coderKey,
      gotoNodeId:
          (kind == 'verify_gate' || kind == 'human_gate') ? devNodeId : '',
      maxLoops: 2,
      workerPrompt: workerPrompt.trim(),
      instruction: instruction.trim(),
      permissionMode: effPerm,
    );
    buildDraftNodes.add(node);
    selectedDraftNodeId = node.id;
    scheduleSaveProjectConfig();
    showToast('已添加节点', node.name, 'success');
    notifyListeners();
    return node;
  }

  void setBuildWorkflowMode(String mode) {
    buildWorkflowMode =
        mode == 'user_defined' ? 'user_defined' : 'leader_auto';
    scheduleSaveProjectConfig();
    notifyListeners();
  }

  void selectSavedWorkflow(SavedWishWorkflow wf) {
    buildWorkflowMode = 'user_defined';
    activeSavedWorkflowId = wf.id;
    buildDraftNodes = wf.nodes.map((n) => n.copy()).toList();
    if (buildDraftNodes.isNotEmpty) {
      selectedDraftNodeId = buildDraftNodes.first.id;
    }
    scheduleSaveProjectConfig();
    notifyListeners();
  }

  Future<SavedWishWorkflow?> saveCurrentAsNewWorkflow({
    required String name,
    String description = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      showToast('请输入工作流名称', '', 'warning');
      return null;
    }
    final wf = SavedWishWorkflow(
      id: '',
      name: cleanName,
      description: description.trim(),
      nodes: buildDraftNodes.map((n) => n.copy()).toList(),
    );
    try {
      final saved = await api.saveWishWorkflow(wf);
      savedWishWorkflows.removeWhere((x) => x.id == saved.id);
      savedWishWorkflows.insert(0, saved);
      activeSavedWorkflowId = saved.id;
      buildWorkflowMode = 'user_defined';
      scheduleSaveProjectConfig();
      showToast('已保存自定义工作流', saved.name, 'success');
      notifyListeners();
      return saved;
    } catch (e) {
      showToast('保存工作流失败', e.toString(), 'error');
      return null;
    }
  }

  Future<void> updateActiveSavedWorkflow() async {
    final cur = activeSavedWorkflow;
    if (cur == null) return;
    final next = SavedWishWorkflow(
      id: cur.id,
      name: cur.name,
      description: cur.description,
      nodes: buildDraftNodes.map((n) => n.copy()).toList(),
    );
    try {
      final saved = await api.saveWishWorkflow(next);
      final idx = savedWishWorkflows.indexWhere((x) => x.id == saved.id);
      if (idx >= 0) {
        savedWishWorkflows[idx] = saved;
      } else {
        savedWishWorkflows.insert(0, saved);
      }
      scheduleSaveProjectConfig();
      showToast('已更新模板「${saved.name}」', '${saved.nodes.length} 个节点', 'success');
      notifyListeners();
    } catch (e) {
      showToast('更新模板失败', e.toString(), 'error');
    }
  }

  Future<void> deleteSavedWorkflow(String id) async {
    try {
      await api.deleteWishWorkflow(id);
      savedWishWorkflows.removeWhere((x) => x.id == id);
      if (activeSavedWorkflowId == id) {
        activeSavedWorkflowId = '';
      }
      scheduleSaveProjectConfig();
      showToast('已删除自定义工作流', '', 'info');
      notifyListeners();
    } catch (e) {
      showToast('删除工作流失败', e.toString(), 'error');
    }
  }

  Future<void> retryWishRun(String id) async {
    try {
      final resumed = await api.retryWish(id);
      final idx = wishes.indexWhere((w) => w.id == resumed.id);
      if (idx >= 0) {
        wishes[idx] = resumed;
      } else {
        wishes.insert(0, resumed);
      }
      activeWishId = resumed.id;
      showToast('已从断点继续执行', resumed.title, 'success');
      notifyListeners();
    } catch (e) {
      showToast('重试失败', e.toString(), 'error');
    }
  }

  Future<void> loadWorkflowPreset(String preset, {bool silent = false}) async {
    try {
      buildWorkflowPreset = preset;
      if (!silent) {
        buildWorkflowMode = 'user_defined';
        activeSavedWorkflowId = '';
      }
      buildDraftNodes = await api.wishWorkflowPreset(
        preset: preset,
        team: buildDraftTeam,
        autopilot: buildAutopilot,
        maxHealRounds: buildMaxHealRounds,
      );
      if (buildDraftNodes.isNotEmpty) {
        selectedDraftNodeId = buildDraftNodes.first.id;
      }
      if (!silent) {
        scheduleSaveProjectConfig();
        notifyListeners();
      }
    } catch (e) {
      if (!silent) {
        showToast('载入工作流模板失败', e.toString(), 'error');
      }
    }
  }

  void addWorkflowNode(
    String kind, {
    bool asRoot = false,
    String? afterNodeId,
    String? customName,
  }) {
    _materializeExplicitDepsIfLinear();
    final leaderKey = buildDraftTeam
            .where((m) => m.isLeader)
            .firstOrNull
            ?.roleKey ??
        (buildDraftTeam.isNotEmpty ? buildDraftTeam.first.roleKey : 'pm');
    final workerKeys = buildDraftTeam
        .where((m) => !m.isLeader)
        .map((m) => m.roleKey)
        .toList();
    final qaKey = buildDraftTeam
            .where((m) => m.roleKey == 'qa')
            .firstOrNull
            ?.roleKey ??
        leaderKey;
    final coderKey = buildDraftTeam
            .where((m) => m.roleKey == 'coder' || m.roleKey == 'dev')
            .firstOrNull
            ?.roleKey ??
        (workerKeys.isNotEmpty ? workerKeys.first : leaderKey);
    final devNodeId = buildDraftNodes
            .where((n) => n.kind == 'parallel_dev' || n.kind == 'agent_step')
            .lastOrNull
            ?.id ??
        (buildDraftNodes.isNotEmpty ? buildDraftNodes.first.id : '');

    // Smart upstream attachment: root if requested, else explicit parent, else selected node or last node!
    final attachId = asRoot
        ? ''
        : (afterNodeId != null &&
                buildDraftNodes.any((n) => n.id == afterNodeId)
            ? afterNodeId
            : (selectedDraftNodeId.isNotEmpty &&
                    buildDraftNodes.any((n) => n.id == selectedDraftNodeId)
                ? selectedDraftNodeId
                : (buildDraftNodes.isNotEmpty
                    ? buildDraftNodes.last.id
                    : '')));
    final initDeps = attachId.isNotEmpty ? <String>[attachId] : <String>[];
    final seq = buildDraftNodes.length + 1;
    final id = '${kind}_${DateTime.now().millisecondsSinceEpoch % 10000}_$seq';
    final node = switch (kind) {
      'roundtable' => WishWorkflowNode(
          id: id,
          name: customName ?? '圆桌共议 #$seq',
          kind: 'roundtable',
          dependsOn: initDeps,
          granularity: 'coarse',
          leaderAuthoredPrompt: true,
          participantRoles: buildDraftTeam.map((m) => m.roleKey).toList(),
          synthesizerRole: leaderKey,
          consensusMode: 'unanimous',
          maxRounds: 3,
          permissionMode: 'read-only',
        ),
      'leader_plan' => WishWorkflowNode(
          id: id,
          name: customName ?? 'Leader 拆解派工',
          kind: 'leader_plan',
          dependsOn: initDeps,
          granularity: 'coarse',
          leaderAuthoredPrompt: false,
          assigneeRole: leaderKey,
          requireApproval: !buildAutopilot,
          permissionMode: 'read-only',
        ),
      'parallel_dev' => WishWorkflowNode(
          id: id,
          name: customName ?? '并行模块开发',
          kind: 'parallel_dev',
          dependsOn: initDeps,
          granularity: 'standard',
          leaderAuthoredPrompt: true,
          participantRoles: workerKeys.isNotEmpty ? workerKeys : [leaderKey],
          permissionMode: 'workspace-write',
        ),
      'verify_gate' => WishWorkflowNode(
          id: id,
          name: customName ?? '质量检验与回环',
          kind: 'verify_gate',
          dependsOn: initDeps,
          granularity: 'standard',
          leaderAuthoredPrompt: true,
          assigneeRole: qaKey,
          runStaticChecks: true,
          useAiJudge: true,
          minScore: 85,
          failStrategy: 'by_owner',
          fixRole: coderKey,
          gotoNodeId: devNodeId,
          maxLoops: 2,
          permissionMode: 'read-only',
        ),
      'human_gate' => WishWorkflowNode(
          id: id,
          name: customName ?? '人工审阅闸门',
          kind: 'human_gate',
          dependsOn: initDeps,
          granularity: 'coarse',
          leaderAuthoredPrompt: false,
          gotoNodeId: devNodeId,
          instruction: '核对当前阶段产出与文件变更后放行，或填意见打回。',
          permissionMode: 'read-only',
        ),
      _ => WishWorkflowNode(
          id: id,
          name: customName ?? (asRoot ? '并行起点 #$seq' : '专员协作节点 #$seq'),
          kind: 'agent_step',
          dependsOn: initDeps,
          granularity: 'standard',
          leaderAuthoredPrompt: true,
          assigneeRole: coderKey,
          participantRoles: [coderKey],
          permissionMode: 'workspace-write',
        ),
    };
    buildDraftNodes.add(node);
    selectedDraftNodeId = node.id;
    scheduleSaveProjectConfig();
    showToast('已添加节点', node.name, 'success');
    notifyListeners();
  }

  void removeWorkflowNode(String id) {
    if (buildDraftNodes.length <= 1) {
      showToast('工作流至少需要保留 1 个节点', '', 'warning');
      return;
    }
    buildDraftNodes.removeWhere((n) => n.id == id);
    for (final n in buildDraftNodes) {
      n.dependsOn.remove(id);
    }
    if (selectedDraftNodeId == id && buildDraftNodes.isNotEmpty) {
      selectedDraftNodeId = buildDraftNodes.first.id;
    }
    scheduleSaveProjectConfig();
    notifyListeners();
  }

  void moveWorkflowNode(int index, int delta) {
    final target = index + delta;
    if (index < 0 ||
        index >= buildDraftNodes.length ||
        target < 0 ||
        target >= buildDraftNodes.length) {
      return;
    }
    final item = buildDraftNodes.removeAt(index);
    buildDraftNodes.insert(target, item);
    scheduleSaveProjectConfig();
    notifyListeners();
  }

  Future<void> saveBuildTeamToProject({bool silent = false}) async {
    final proj = activeProject;
    if (proj == null || _api == null) return;
    savingProjectConfig = true;
    notifyListeners();
    final old = proj.config;
    final nextCfg = ProjectConfig(
      defaultProviderId: old.defaultProviderId,
      defaultModel: old.defaultModel,
      defaultEffort: old.defaultEffort,
      defaultPermissionMode: old.defaultPermissionMode,
      defaultEnablePlugins: old.defaultEnablePlugins,
      roundtableParticipants: old.roundtableParticipants,
      activeTeamId: activeTeamId,
      wishTeam: buildDraftTeam,
      workflowMode: buildWorkflowMode,
      savedWorkflowId: activeSavedWorkflowId,
      workflowPreset: buildWorkflowPreset,
      workflowNodes: buildDraftNodes,
      autopilot: buildAutopilot,
      maxHealRounds: buildMaxHealRounds,
    );
    try {
      final updated = await api.saveProjectConfig(proj.id, nextCfg);
      final idx = projects.indexWhere((p) => p.id == updated.id);
      if (idx >= 0) projects[idx] = updated;
      savingProjectConfig = false;
      projectConfigSaved = true;
      if (!silent) {
        showToast('已保存到项目配置', proj.name, 'success');
      }
      notifyListeners();
    } catch (e) {
      savingProjectConfig = false;
      if (!silent) {
        showToast('保存失败', e.toString(), 'error');
      }
      notifyListeners();
    }
  }

  Future<void> launchBuild(String prompt) async {
    final clean = prompt.trim();
    if (clean.isEmpty) {
      showToast('请先输入软件目标描述', '', 'warning');
      return;
    }
    if (buildWorkflowMode == 'user_defined' &&
        buildDraftNodes.where((n) => n.enabled).isEmpty) {
      showToast('请至少启用 1 个工作流节点', '', 'warning');
      return;
    }
    final proj = activeProject;
    try {
      final run = await api.startWish({
        'wishPrompt': clean,
        'projectId': proj?.id ?? '',
        'outputBaseDir': activeWorkspaceDir,
        'useExistingDir': buildTargetMode == 'current_dir',
        'useWorktree': buildTargetMode == 'worktree',
        'autopilot': buildAutopilot,
        'maxHealRounds': buildMaxHealRounds,
        'workflowMode': buildWorkflowMode,
        'workflowName': activeWorkflowDisplayName,
        'workflowPreset': buildWorkflowPreset,
        'workflowNodes': buildDraftNodes.map((n) => n.toJson()).toList(),
        'team': buildDraftTeam.map((m) => m.toJson()).toList(),
      });
      wishes.insert(0, run);
      activeWishId = run.id;
      buildPromptDraft = '';
      if (run.worktreeBranch.isNotEmpty) {
        unawaited(refreshWorktrees());
      }
      showToast(
        buildWorkflowMode == 'leader_auto' ? 'Leader 已接管规划并启动' : '工作流已启动',
        run.title,
        'success',
      );
      notifyListeners();
    } catch (e) {
      showToast('启动失败', e.toString(), 'error');
    }
  }

  // ─── Shared QuorumSelect Option Builders (Strict CLI vs HTTP API Separation!) ─

  List<QuorumSelectOption<String>> buildEngineSelectOptions(QuorumColors c) {
    final opts = <QuorumSelectOption<String>>[];

    // 1. Usable Local Agent CLIs
    for (final p in cliProviders.where((e) => e.usable)) {
      opts.add(QuorumSelectOption(
        value: p.id,
        label: p.name,
        subtitle: 'CLI · 文件读写 / 命令 / 插件',
        badge: p.quotaSummary.isNotEmpty ? p.quotaSummary : '立即可用',
        dotColor: c.success,
        group: '本地 Agent CLI · 立即可用',
      ));
    }

    // 2. Usable HTTP Model APIs
    for (final p in httpApiProviders.where((e) => e.usable)) {
      opts.add(QuorumSelectOption(
        value: p.id,
        label: p.name,
        subtitle: 'HTTP API · 纯模型推理',
        badge: '已连通',
        dotColor: c.success,
        group: '模型 HTTP API · 立即可用',
      ));
    }

    // 3. Installed CLIs needing setup/fix
    for (final p in cliProviders.where((e) => e.available && !e.usable)) {
      opts.add(QuorumSelectOption(
        value: p.id,
        label: p.name,
        subtitle: p.statusNote,
        badge: onlineStatusLabel(p.onlineStatus),
        dotColor: statusColorFor(p.onlineStatus, c),
        group: '本地 CLI · 需配置或异常',
      ));
    }

    // 4. Unconfigured HTTP APIs (collapsed behind toggle)
    for (final p in httpApiProviders.where((e) => !e.usable)) {
      opts.add(QuorumSelectOption(
        value: p.id,
        label: p.name,
        subtitle: p.httpBaseUrl.isNotEmpty ? p.httpBaseUrl : '未配置 API Key',
        badge: p.isLocalHttp ? '本地未启动' : '未配置 Key',
        dotColor: c.warning,
        group: '模型 HTTP API · 未配置',
        secondary: true,
      ));
    }

    // 5. Uninstalled CLIs (collapsed behind toggle)
    for (final p in cliProviders.where((e) => !e.available)) {
      opts.add(QuorumSelectOption(
        value: p.id,
        label: p.name,
        subtitle: p.installHint.isNotEmpty ? p.installHint : p.category,
        badge: '未安装 CLI',
        dotColor: c.textMuted,
        group: '其他本地 CLI 配方 · 未安装',
        secondary: true,
      ));
    }
    return opts;
  }

  List<QuorumSelectOption<String>> buildModelSelectOptions(String providerId) {
    final prov = findProvider(providerId);
    if (prov == null) {
      return const [QuorumSelectOption(value: '', label: '默认模型')];
    }
    final models = prov.cleanModels;
    final opts = <QuorumSelectOption<String>>[
      QuorumSelectOption(
        value: '',
        label: prov.defaultModel.isNotEmpty
            ? '默认 (${prov.modelDisplayName(prov.defaultModel)})'
            : '默认模型',
      ),
      ...models.map(
        (m) => QuorumSelectOption(
          value: m.slug,
          label: m.displayName.isNotEmpty ? m.displayName : m.slug,
          subtitle: m.displayName != m.slug ? m.slug : null,
        ),
      ),
    ];
    return opts;
  }

  List<QuorumSelectOption<String>> buildEffortSelectOptions(
      String providerId, String modelSlug) {
    final prov = findProvider(providerId);
    final effs = prov != null
        ? prov.effortsForModel(modelSlug)
        : const ['low', 'medium', 'high', 'xhigh', 'max'];
    return [
      const QuorumSelectOption(value: '', label: '自动'),
      ...effs.map(
        (e) => QuorumSelectOption(value: e, label: effortLabel(e)),
      ),
    ];
  }

  @override
  void dispose() {
    _disposed = true;
    _autoSaveTimer?.cancel();
    _wsReconnectTimer?.cancel();
    _wsSub?.cancel();
    _ws?.sink.close();
    _api?.dispose();
    unawaited(_launcher.stop());
    super.dispose();
  }
}

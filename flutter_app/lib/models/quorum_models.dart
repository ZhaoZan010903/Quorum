// Strongly-typed Dart models matching Quorum Rust backend (`src/model.rs`).

class ModelOption {
  const ModelOption({
    required this.slug,
    required this.displayName,
    this.defaultEffort = '',
    this.supportedEfforts = const [],
  });

  final String slug;
  final String displayName;
  final String defaultEffort;
  final List<String> supportedEfforts;

  factory ModelOption.fromJson(Map<String, dynamic> j) => ModelOption(
        slug: (j['slug'] ?? '').toString(),
        displayName: (j['displayName'] ?? j['slug'] ?? '').toString(),
        defaultEffort: (j['defaultEffort'] ?? '').toString(),
        supportedEfforts: ((j['supportedEfforts'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
      );
}

class QuotaItem {
  const QuotaItem({
    required this.label,
    this.remainingPercent,
    this.resetAt = '',
    this.detail = '',
  });

  final String label;
  final double? remainingPercent;
  final String resetAt;
  final String detail;

  factory QuotaItem.fromJson(Map<String, dynamic> j) => QuotaItem(
        label: (j['label'] ?? '').toString(),
        remainingPercent: (j['remainingPercent'] is num)
            ? (j['remainingPercent'] as num).toDouble()
            : null,
        resetAt: (j['resetAt'] ?? '').toString(),
        detail: (j['detail'] ?? '').toString(),
      );
}

class PluginSummary {
  const PluginSummary({
    required this.name,
    this.kind = 'plugin',
    this.enabled = true,
    this.detail = '',
  });

  final String name;
  final String kind;
  final bool enabled;
  final String detail;

  factory PluginSummary.fromJson(Map<String, dynamic> j) => PluginSummary(
        name: (j['name'] ?? '').toString(),
        kind: (j['kind'] ?? 'plugin').toString(),
        enabled: j['enabled'] != false,
        detail: (j['detail'] ?? '').toString(),
      );
}

class AgentProvider {
  const AgentProvider({
    required this.id,
    required this.name,
    required this.protocol,
    this.category = '',
    this.description = '',
    this.installHint = '',
    this.capabilities = const [],
    this.defaultModel = '',
    this.models = const [],
    this.builtin = false,
    this.enabled = true,
    this.available = false,
    this.usable = false,
    this.resolvedPath = '',
    this.version = '',
    this.statusNote = '',
    this.onlineStatus = 'unknown',
    this.onlineDetail = '',
    this.setupCommand = '',
    this.accountPlan = '',
    this.quotaItems = const [],
    this.installedPlugins = const [],
    this.latencyMs,
    this.rawJson = const {},
  });

  final String id;
  final String name;
  final String protocol; // cli | openai_http | anthropic_http
  final String category;
  final String description;
  final String installHint;
  final List<String> capabilities;
  final String defaultModel;
  final List<ModelOption> models;
  final bool builtin;
  final bool enabled;
  final bool available;
  final bool usable;
  final String resolvedPath;
  final String version;
  final String statusNote;
  final String onlineStatus;
  final String onlineDetail;
  final String setupCommand;
  final String accountPlan;
  final List<QuotaItem> quotaItems;
  final List<PluginSummary> installedPlugins;
  final int? latencyMs;
  final Map<String, dynamic> rawJson;

  List<PluginSummary> get enabledPlugins =>
      installedPlugins.where((p) => p.enabled).toList();

  bool get isCli => protocol == 'cli';

  bool get isHttpApi =>
      protocol == 'openai_http' || protocol == 'anthropic_http';

  Map<String, dynamic> get httpConfig =>
      rawJson['http'] is Map
          ? Map<String, dynamic>.from(rawJson['http'] as Map)
          : const {};

  String get httpBaseUrl => (httpConfig['baseUrl'] ?? resolvedPath).toString();
  String get httpApiKey => (httpConfig['apiKey'] ?? '').toString();
  String get httpApiKeyEnv => (httpConfig['apiKeyEnv'] ?? '').toString();
  bool get isLocalHttp =>
      httpBaseUrl.contains('127.0.0.1') || httpBaseUrl.contains('localhost');

  String get quotaSummary {
    if (quotaItems.isEmpty) return '';
    final rem = quotaItems.first.remainingPercent;
    if (rem == null) return '';
    return '剩余 ${rem.round()}%';
  }

  List<ModelOption> get cleanModels {
    final seen = <String>{};
    final out = <ModelOption>[];
    for (final m in models) {
      if (m.slug.isEmpty || !seen.add(m.slug)) continue;
      out.add(m);
    }
    if (defaultModel.isNotEmpty && seen.add(defaultModel)) {
      out.insert(0, ModelOption(slug: defaultModel, displayName: defaultModel));
    }
    return out;
  }

  String modelDisplayName(String slug) {
    if (slug.isEmpty) {
      if (defaultModel.isNotEmpty) return modelDisplayName(defaultModel);
      return '默认模型';
    }
    for (final m in models) {
      if (m.slug == slug && m.displayName.isNotEmpty) return m.displayName;
    }
    return slug;
  }

  List<String> effortsForModel(String slug) {
    for (final m in models) {
      if (m.slug == slug && m.supportedEfforts.isNotEmpty) {
        return m.supportedEfforts;
      }
    }
    for (final m in models) {
      if (m.supportedEfforts.isNotEmpty) return m.supportedEfforts;
    }
    return const ['low', 'medium', 'high', 'xhigh', 'max'];
  }

  String defaultEffortForModel(String slug) {
    for (final m in models) {
      if (m.slug == slug && m.defaultEffort.isNotEmpty) {
        return m.defaultEffort;
      }
    }
    final effs = effortsForModel(slug);
    if (effs.contains('high')) return 'high';
    return effs.isNotEmpty ? effs.first : '';
  }

  factory AgentProvider.fromJson(Map<String, dynamic> j) => AgentProvider(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        protocol: (j['protocol'] ?? 'cli').toString(),
        category: (j['category'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
        installHint: (j['installHint'] ?? '').toString(),
        capabilities: ((j['capabilities'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        defaultModel: (j['defaultModel'] ?? '').toString(),
        models: ((j['models'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ModelOption.fromJson)
            .toList(),
        builtin: j['builtin'] == true,
        enabled: j['enabled'] != false,
        available: j['available'] == true,
        usable: j['usable'] == true,
        resolvedPath: (j['resolvedPath'] ?? '').toString(),
        version: (j['version'] ?? '').toString(),
        statusNote: (j['statusNote'] ?? '').toString(),
        onlineStatus: (j['onlineStatus'] ?? 'unknown').toString(),
        onlineDetail: (j['onlineDetail'] ?? '').toString(),
        setupCommand: (j['setupCommand'] ?? '').toString(),
        accountPlan: (j['accountPlan'] ?? '').toString(),
        quotaItems: ((j['quotaItems'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(QuotaItem.fromJson)
            .toList(),
        installedPlugins: ((j['installedPlugins'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(PluginSummary.fromJson)
            .toList(),
        latencyMs: j['latencyMs'] is num ? (j['latencyMs'] as num).toInt() : null,
        rawJson: Map<String, dynamic>.from(j),
      );
}

class ProjectConfig {
  const ProjectConfig({
    this.defaultProviderId = '',
    this.defaultModel = '',
    this.defaultEffort = '',
    this.defaultPermissionMode = 'workspace-write',
    this.defaultEnablePlugins = true,
    this.roundtableParticipants = const [],
    this.activeTeamId = '',
    this.wishTeam = const [],
    this.workflowMode = '',
    this.savedWorkflowId = '',
    this.workflowPreset = 'standard',
    this.workflowNodes = const [],
    this.autopilot = true,
    this.maxHealRounds = 2,
  });

  final String defaultProviderId;
  final String defaultModel;
  final String defaultEffort;
  final String defaultPermissionMode;
  final bool defaultEnablePlugins;
  final List<RoundtableParticipant> roundtableParticipants;
  final String activeTeamId;
  final List<WishTeamMember> wishTeam;
  final String workflowMode; // '' | 'leader_auto' | 'user_defined'
  final String savedWorkflowId;
  final String workflowPreset;
  final List<WishWorkflowNode> workflowNodes;
  final bool autopilot;
  final int maxHealRounds;

  factory ProjectConfig.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const ProjectConfig();
    return ProjectConfig(
      defaultProviderId: (j['defaultProviderId'] ?? '').toString(),
      defaultModel: (j['defaultModel'] ?? '').toString(),
      defaultEffort: (j['defaultEffort'] ?? '').toString(),
      defaultPermissionMode:
          (j['defaultPermissionMode'] ?? 'workspace-write').toString(),
      defaultEnablePlugins: j['defaultEnablePlugins'] != false,
      roundtableParticipants: ((j['roundtableParticipants'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RoundtableParticipant.fromJson)
          .toList(),
      activeTeamId: (j['activeTeamId'] ?? '').toString(),
      wishTeam: ((j['wishTeam'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(WishTeamMember.fromJson)
          .toList(),
      workflowMode: (j['workflowMode'] ?? '').toString(),
      savedWorkflowId: (j['savedWorkflowId'] ?? '').toString(),
      workflowPreset: (j['workflowPreset'] ?? 'standard').toString(),
      workflowNodes: ((j['workflowNodes'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(WishWorkflowNode.fromJson)
          .toList(),
      autopilot: j['autopilot'] != false,
      maxHealRounds:
          j['maxHealRounds'] is num ? (j['maxHealRounds'] as num).toInt() : 2,
    );
  }

  Map<String, dynamic> toJson() => {
        'defaultProviderId': defaultProviderId,
        'defaultModel': defaultModel,
        'defaultEffort': defaultEffort,
        'defaultPermissionMode': defaultPermissionMode,
        'defaultEnablePlugins': defaultEnablePlugins,
        'roundtableParticipants':
            roundtableParticipants.map((e) => e.toJson()).toList(),
        'activeTeamId': activeTeamId,
        'wishTeam': wishTeam.map((e) => e.toJson()).toList(),
        'workflowMode': workflowMode,
        'savedWorkflowId': savedWorkflowId,
        'workflowPreset': workflowPreset,
        'workflowNodes': workflowNodes.map((e) => e.toJson()).toList(),
        'autopilot': autopilot,
        'maxHealRounds': maxHealRounds,
      };
}

class Project {
  const Project({
    required this.id,
    required this.name,
    required this.path,
    this.config = const ProjectConfig(),
  });

  final String id;
  final String name;
  final String path;
  final ProjectConfig config;

  factory Project.fromJson(Map<String, dynamic> j) => Project(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        path: (j['path'] ?? '').toString(),
        config: ProjectConfig.fromJson(j['config'] as Map<String, dynamic>?),
      );
}

class ToolCallItem {
  const ToolCallItem({
    required this.name,
    this.summary = '',
    this.path = '',
    this.ok = true,
    this.durationMs = 0,
  });

  final String name;
  final String summary;
  final String path;
  final bool ok;
  final int durationMs;

  factory ToolCallItem.fromJson(Map<String, dynamic> j) => ToolCallItem(
        name: (j['name'] ?? '').toString(),
        summary: (j['summary'] ?? '').toString(),
        path: (j['path'] ?? '').toString(),
        ok: j['ok'] != false,
        durationMs:
            j['durationMs'] is num ? (j['durationMs'] as num).toInt() : 0,
      );
}

class RoundtableParticipant {
  RoundtableParticipant({
    required this.id,
    required this.alias,
    this.name = '',
    this.role = '',
    required this.providerId,
    this.model = '',
    this.effort = '',
    this.permissionMode = 'read-only',
    this.enablePlugins = true,
    List<String>? selectedPlugins,
    this.responsibility = '',
    this.systemPrompt = '',
    this.color = '#2563eb',
    this.stance = 'pending',
  }) : selectedPlugins = selectedPlugins ?? [];

  String id;
  String alias;
  String name;
  String role;
  String providerId;
  String model;
  String effort;
  String permissionMode;
  bool enablePlugins;
  List<String> selectedPlugins;
  String responsibility;
  String systemPrompt;
  String color;
  String stance;

  RoundtableParticipant copy() => RoundtableParticipant(
        id: id,
        alias: alias,
        name: name,
        role: role,
        providerId: providerId,
        model: model,
        effort: effort,
        permissionMode: permissionMode,
        enablePlugins: enablePlugins,
        selectedPlugins: List<String>.from(selectedPlugins),
        responsibility: responsibility,
        systemPrompt: systemPrompt,
        color: color,
        stance: stance,
      );

  factory RoundtableParticipant.fromJson(Map<String, dynamic> j) =>
      RoundtableParticipant(
        id: (j['id'] ?? '').toString(),
        alias: (j['alias'] ?? 'A').toString(),
        name: (j['name'] ?? '').toString(),
        role: (j['role'] ?? '').toString(),
        providerId: (j['providerId'] ?? '').toString(),
        model: (j['model'] ?? '').toString(),
        effort: (j['effort'] ?? '').toString(),
        permissionMode: (j['permissionMode'] ?? 'read-only').toString(),
        enablePlugins: j['enablePlugins'] != false,
        selectedPlugins: ((j['selectedPlugins'] as List?) ?? const [])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList(),
        responsibility: (j['responsibility'] ?? '').toString(),
        systemPrompt: (j['systemPrompt'] ?? '').toString(),
        color: (j['color'] ?? '#2563eb').toString(),
        stance: (j['stance'] ?? 'pending').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'alias': alias,
        'name': name,
        'role': role,
        'providerId': providerId,
        'model': model,
        'effort': effort,
        'permissionMode': permissionMode,
        'enablePlugins': enablePlugins,
        'selectedPlugins': selectedPlugins,
        'responsibility': responsibility,
        'systemPrompt': systemPrompt,
        'color': color,
        'stance': stance,
      };
}

class RoundtableTurn {
  RoundtableTurn({
    required this.id,
    required this.round,
    required this.turnIndex,
    this.participantId = '',
    this.alias = '',
    this.speakerName = '',
    this.role = '',
    this.providerId = '',
    this.model = '',
    this.effort = '',
    this.color = '#2563eb',
    this.kind = 'speech',
    this.stance = 'discussing',
    this.replyTo = '',
    this.content = '',
    this.thinking = '',
    List<ToolCallItem>? toolCalls,
    this.activePlugins = const [],
    this.dispatchedPrompt = '',
    this.status = 'completed',
    this.elapsedMs = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.error = '',
    this.createdAt = '',
  }) : toolCalls = toolCalls ?? [];

  final String id;
  final int round;
  final int turnIndex;
  final String participantId;
  final String alias;
  final String speakerName;
  final String role;
  final String providerId;
  final String model;
  final String effort;
  final String color;
  final String kind; // speech | moderator | consensus | system
  final String stance; // discussing | agreed | objecting | neutral
  final String replyTo;
  String content;
  String thinking;
  final List<ToolCallItem> toolCalls;
  final List<String> activePlugins;
  final String dispatchedPrompt;
  final String status; // running | completed | failed
  final int elapsedMs;
  final int inputTokens;
  final int outputTokens;
  final String error;
  final String createdAt;

  factory RoundtableTurn.fromJson(Map<String, dynamic> j) => RoundtableTurn(
        id: (j['id'] ?? '').toString(),
        round: j['round'] is num ? (j['round'] as num).toInt() : 1,
        turnIndex: j['turnIndex'] is num ? (j['turnIndex'] as num).toInt() : 0,
        participantId: (j['participantId'] ?? '').toString(),
        alias: (j['alias'] ?? '').toString(),
        speakerName: (j['speakerName'] ?? '').toString(),
        role: (j['role'] ?? '').toString(),
        providerId: (j['providerId'] ?? '').toString(),
        model: (j['model'] ?? '').toString(),
        effort: (j['effort'] ?? '').toString(),
        color: (j['color'] ?? '#2563eb').toString(),
        kind: (j['kind'] ?? 'speech').toString(),
        stance: (j['stance'] ?? 'discussing').toString(),
        replyTo: (j['replyTo'] ?? '').toString(),
        content: (j['content'] ?? '').toString(),
        thinking: (j['thinking'] ?? '').toString(),
        toolCalls: ((j['toolCalls'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ToolCallItem.fromJson)
            .toList(),
        activePlugins: ((j['activePlugins'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        dispatchedPrompt: (j['dispatchedPrompt'] ?? '').toString(),
        status: (j['status'] ?? 'completed').toString(),
        elapsedMs: j['elapsedMs'] is num ? (j['elapsedMs'] as num).toInt() : 0,
        inputTokens:
            j['inputTokens'] is num ? (j['inputTokens'] as num).toInt() : 0,
        outputTokens:
            j['outputTokens'] is num ? (j['outputTokens'] as num).toInt() : 0,
        error: (j['error'] ?? '').toString(),
        createdAt: (j['createdAt'] ?? '').toString(),
      );
}

class RoundtableRun {
  RoundtableRun({
    required this.id,
    this.projectId = '',
    this.cwd = '',
    required this.title,
    required this.topic,
    this.participants = const [],
    this.synthesizerParticipantId = '',
    this.maxRounds = 0,
    this.currentRound = 0,
    this.status = 'running',
    List<RoundtableTurn>? turns,
    this.finalConsensus = '',
    this.totalInputTokens = 0,
    this.totalOutputTokens = 0,
    this.totalElapsedMs = 0,
    this.error = '',
    this.updatedAt = '',
  }) : turns = turns ?? [];

  final String id;
  final String projectId;
  final String cwd;
  final String title;
  final String topic;
  final List<RoundtableParticipant> participants;
  final String synthesizerParticipantId;
  final int maxRounds;
  final int currentRound;
  final String status; // running | consensus | stopped | failed
  final List<RoundtableTurn> turns;
  final String finalConsensus;
  final int totalInputTokens;
  final int totalOutputTokens;
  final int totalElapsedMs;
  final String error;
  final String updatedAt;

  factory RoundtableRun.fromJson(Map<String, dynamic> j) => RoundtableRun(
        id: (j['id'] ?? '').toString(),
        projectId: (j['projectId'] ?? '').toString(),
        cwd: (j['cwd'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        topic: (j['topic'] ?? '').toString(),
        participants: ((j['participants'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(RoundtableParticipant.fromJson)
            .toList(),
        synthesizerParticipantId:
            (j['synthesizerParticipantId'] ?? '').toString(),
        maxRounds: j['maxRounds'] is num ? (j['maxRounds'] as num).toInt() : 0,
        currentRound:
            j['currentRound'] is num ? (j['currentRound'] as num).toInt() : 0,
        status: (j['status'] ?? 'running').toString(),
        turns: ((j['turns'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(RoundtableTurn.fromJson)
            .toList(),
        finalConsensus: (j['finalConsensus'] ?? '').toString(),
        totalInputTokens: j['totalInputTokens'] is num
            ? (j['totalInputTokens'] as num).toInt()
            : 0,
        totalOutputTokens: j['totalOutputTokens'] is num
            ? (j['totalOutputTokens'] as num).toInt()
            : 0,
        totalElapsedMs: j['totalElapsedMs'] is num
            ? (j['totalElapsedMs'] as num).toInt()
            : 0,
        error: (j['error'] ?? '').toString(),
        updatedAt: (j['updatedAt'] ?? '').toString(),
      );
}

class SavedTeam {
  SavedTeam({
    required this.id,
    required this.name,
    this.description = '',
    List<WishTeamMember>? members,
    this.builtin = false,
    this.updatedAt = '',
  }) : members = members ?? [];

  String id;
  String name;
  String description;
  List<WishTeamMember> members;
  bool builtin;
  String updatedAt;

  WishTeamMember? get leader =>
      members.where((m) => m.isLeader).firstOrNull ??
      (members.isNotEmpty ? members.first : null);

  SavedTeam copy() => SavedTeam(
        id: id,
        name: name,
        description: description,
        members: members.map((m) => m.copy()).toList(),
        builtin: builtin,
        updatedAt: updatedAt,
      );

  factory SavedTeam.fromJson(Map<String, dynamic> j) => SavedTeam(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
        members: ((j['members'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WishTeamMember.fromJson)
            .toList(),
        builtin: j['builtin'] == true,
        updatedAt: (j['updatedAt'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'members': members.map((m) => m.toJson()).toList(),
        'builtin': builtin,
      };
}

class WishTeamMember {
  WishTeamMember({
    required this.roleKey,
    required this.roleTitle,
    this.isLeader = false,
    this.personaId = '',
    this.personaName = '',
    required this.providerId,
    this.model = '',
    this.effort = '',
    this.permissionMode = 'workspace-write',
    this.enablePlugins = true,
    List<String>? selectedPlugins,
    this.responsibility = '',
    this.deliverables = '',
    List<String>? ownedPaths,
    this.systemPrompt = '',
    this.color = '#0f766e',
    this.rationale = '',
  })  : selectedPlugins = selectedPlugins ?? [],
        ownedPaths = ownedPaths ?? [];

  String roleKey;
  String roleTitle;
  bool isLeader;
  String personaId;
  String personaName;
  String providerId;
  String model;
  String effort;
  String permissionMode;
  bool enablePlugins;
  List<String> selectedPlugins;
  String responsibility;
  String deliverables;
  List<String> ownedPaths;
  String systemPrompt;
  String color;
  String rationale;

  WishTeamMember copy() => WishTeamMember(
        roleKey: roleKey,
        roleTitle: roleTitle,
        isLeader: isLeader,
        personaId: personaId,
        personaName: personaName,
        providerId: providerId,
        model: model,
        effort: effort,
        permissionMode: permissionMode,
        enablePlugins: enablePlugins,
        selectedPlugins: List<String>.from(selectedPlugins),
        responsibility: responsibility,
        deliverables: deliverables,
        ownedPaths: List<String>.from(ownedPaths),
        systemPrompt: systemPrompt,
        color: color,
        rationale: rationale,
      );

  factory WishTeamMember.fromJson(Map<String, dynamic> j) => WishTeamMember(
        roleKey: (j['roleKey'] ?? '').toString(),
        roleTitle: (j['roleTitle'] ?? '').toString(),
        isLeader: j['isLeader'] == true,
        personaId: (j['personaId'] ?? '').toString(),
        personaName: (j['personaName'] ?? '').toString(),
        providerId: (j['providerId'] ?? '').toString(),
        model: (j['model'] ?? '').toString(),
        effort: (j['effort'] ?? '').toString(),
        permissionMode: (j['permissionMode'] ?? 'workspace-write').toString(),
        enablePlugins: j['enablePlugins'] != false,
        selectedPlugins: ((j['selectedPlugins'] as List?) ?? const [])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList(),
        responsibility: (j['responsibility'] ?? '').toString(),
        deliverables: (j['deliverables'] ?? '').toString(),
        ownedPaths: ((j['ownedPaths'] as List?) ?? const [])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList(),
        systemPrompt: (j['systemPrompt'] ?? '').toString(),
        color: (j['color'] ?? '#0f766e').toString(),
        rationale: (j['rationale'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'roleKey': roleKey,
        'roleTitle': roleTitle,
        'isLeader': isLeader,
        'personaId': personaId,
        'personaName': personaName,
        'providerId': providerId,
        'model': model,
        'effort': effort,
        'permissionMode': permissionMode,
        'enablePlugins': enablePlugins,
        'selectedPlugins': selectedPlugins,
        'responsibility': responsibility,
        'deliverables': deliverables,
        'ownedPaths': ownedPaths,
        'systemPrompt': systemPrompt,
        'color': color,
        'rationale': rationale,
      };
}

class WishMessage {
  WishMessage({
    required this.id,
    this.nodeId = '',
    this.roleTitle = '',
    this.personaName = '',
    this.color = '#64748b',
    this.phase = '',
    this.kind = '',
    this.round = 1,
    this.replyTo = '',
    this.content = '',
    this.thinking = '',
    this.dispatchedPrompt = '',
    this.elapsedMs = 0,
    this.createdAt = '',
  });

  final String id;
  final String nodeId;
  final String roleTitle;
  final String personaName;
  final String color;
  final String phase;
  final String kind;
  final int round;
  final String replyTo;
  String content;
  String thinking;
  final String dispatchedPrompt;
  final int elapsedMs;
  final String createdAt;

  /// Matches Rust `src/model.rs` WishMessage (`nodeId`, `speakerRole`, `speakerName`, `replyTo`, `dispatchedPrompt`).
  factory WishMessage.fromJson(Map<String, dynamic> j) => WishMessage(
        id: (j['id'] ?? '').toString(),
        nodeId: (j['nodeId'] ?? '').toString(),
        roleTitle: (j['speakerRole'] ?? j['roleTitle'] ?? '').toString(),
        personaName: (j['speakerName'] ?? j['personaName'] ?? '').toString(),
        color: (j['color'] ?? '#64748b').toString(),
        phase: (j['phase'] ?? '').toString(),
        kind: (j['kind'] ?? '').toString(),
        round: j['round'] is num ? (j['round'] as num).toInt() : 1,
        replyTo: (j['replyTo'] ?? '').toString(),
        content: (j['content'] ?? '').toString(),
        thinking: (j['thinking'] ?? '').toString(),
        dispatchedPrompt: (j['dispatchedPrompt'] ?? '').toString(),
        elapsedMs: j['elapsedMs'] is num ? (j['elapsedMs'] as num).toInt() : 0,
        createdAt: (j['createdAt'] ?? '').toString(),
      );
}

class WishModule {
  WishModule({
    required this.id,
    required this.title,
    this.description = '',
    this.ownerRole = '',
    this.assignReason = '',
    this.workerPrompt = '',
    this.assignedName = '',
    this.providerId = '',
    this.model = '',
    this.effort = '',
    this.contract = '',
    this.acceptanceCriteria = '',
    this.dispatchedPrompt = '',
    this.status = 'pending',
    this.output = '',
    this.error = '',
    this.elapsedMs = 0,
    this.dependsOn = const [],
    this.targetFiles = const [],
    this.writtenFiles = const [],
  });

  final String id;
  final String title;
  final String description;
  final String ownerRole;
  final String assignReason;
  final String workerPrompt;
  final String assignedName;
  final String providerId;
  final String model;
  final String effort;
  final String contract;
  final String acceptanceCriteria;
  final String dispatchedPrompt;
  final String status;
  String output;
  final String error;
  final int elapsedMs;
  final List<String> dependsOn;
  final List<String> targetFiles;
  final List<String> writtenFiles;

  /// Matches Rust `src/model.rs` WishModule (`ownerRole`, `assignReason`, `workerPrompt`, `personaName`, `materializedFiles`, `touchedFiles`).
  factory WishModule.fromJson(Map<String, dynamic> j) {
    final mat = ((j['materializedFiles'] as List?) ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty);
    final touched = ((j['touchedFiles'] as List?) ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty);
    final legacy = ((j['writtenFiles'] as List?) ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty);
    final merged = <String>{...mat, ...touched, ...legacy}.toList();

    final pName = (j['personaName'] ?? j['assignedName'] ?? '').toString();
    final prov = (j['providerId'] ?? '').toString();
    final mod = (j['model'] ?? '').toString();
    final eff = (j['effort'] ?? '').toString();
    final label = pName.isNotEmpty
        ? pName
        : (mod.isNotEmpty
            ? '$prov / $mod${eff.isNotEmpty ? ' · $eff' : ''}'
            : prov);

    return WishModule(
      id: (j['id'] ?? '').toString(),
      title: (j['title'] ?? '').toString(),
      description: (j['description'] ?? '').toString(),
      ownerRole: (j['ownerRole'] ?? '').toString(),
      assignReason: (j['assignReason'] ?? '').toString(),
      workerPrompt: (j['workerPrompt'] ?? '').toString(),
      assignedName: label,
      providerId: prov,
      model: mod,
      effort: eff,
      contract: (j['contract'] ?? '').toString(),
      acceptanceCriteria: (j['acceptanceCriteria'] ?? '').toString(),
      dispatchedPrompt: (j['dispatchedPrompt'] ?? '').toString(),
      status: (j['status'] ?? 'pending').toString(),
      output: (j['output'] ?? '').toString(),
      error: (j['error'] ?? '').toString(),
      elapsedMs: j['elapsedMs'] is num ? (j['elapsedMs'] as num).toInt() : 0,
      dependsOn: ((j['dependsOn'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      targetFiles: ((j['targetFiles'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList(),
      writtenFiles: merged,
    );
  }
}

class WishQaIssue {
  const WishQaIssue({
    this.severity = 'major',
    this.file = '',
    required this.description,
    this.fixHint = '',
  });

  final String severity;
  final String file;
  final String description;
  final String fixHint;

  factory WishQaIssue.fromJson(Map<String, dynamic> j) => WishQaIssue(
        severity: (j['severity'] ?? 'major').toString(),
        file: (j['file'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
        fixHint: (j['fixHint'] ?? '').toString(),
      );
}

class WishQaRound {
  const WishQaRound({
    required this.round,
    this.passed = false,
    this.score = 0,
    this.summary = '',
    this.qaPersonaName = '',
    this.staticChecks = const [],
    this.issues = const [],
    this.fixSummary = '',
    this.buildCmd = '',
    this.buildExitCode,
    this.testCmd = '',
    this.testExitCode,
  });

  final int round;
  final bool passed;
  final int score;
  final String summary;
  final String qaPersonaName;
  final List<String> staticChecks;
  final List<WishQaIssue> issues;
  final String fixSummary;
  final String buildCmd;
  final int? buildExitCode;
  final String testCmd;
  final int? testExitCode;

  /// Matches Rust `src/model.rs` WishQaRound (`score`, `issues`, `staticChecks`, `fixSummary`).
  factory WishQaRound.fromJson(Map<String, dynamic> j) => WishQaRound(
        round: j['round'] is num ? (j['round'] as num).toInt() : 1,
        passed: j['passed'] == true,
        score: j['score'] is num ? (j['score'] as num).toInt() : 0,
        summary: (j['summary'] ?? j['report'] ?? '').toString(),
        qaPersonaName: (j['qaPersonaName'] ?? '').toString(),
        staticChecks: ((j['staticChecks'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        issues: ((j['issues'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WishQaIssue.fromJson)
            .toList(),
        fixSummary: (j['fixSummary'] ?? '').toString(),
        buildCmd: (j['buildCmd'] ?? '').toString(),
        buildExitCode: j['buildExitCode'] is num
            ? (j['buildExitCode'] as num).toInt()
            : null,
        testCmd: (j['testCmd'] ?? '').toString(),
        testExitCode: j['testExitCode'] is num
            ? (j['testExitCode'] as num).toInt()
            : null,
      );
}

class DeliverableFile {
  const DeliverableFile({
    required this.relPath,
    this.bytes = 0,
    this.ext = '',
  });

  final String relPath;
  final int bytes;
  final String ext;

  /// Matches Rust `src/model.rs` WishDeliverableFile (`path`, `sizeBytes`, `ext`).
  factory DeliverableFile.fromJson(Map<String, dynamic> j) => DeliverableFile(
        relPath: (j['path'] ?? j['relPath'] ?? '').toString(),
        bytes: j['sizeBytes'] is num
            ? (j['sizeBytes'] as num).toInt()
            : (j['bytes'] is num ? (j['bytes'] as num).toInt() : 0),
        ext: (j['ext'] ?? '').toString(),
      );
}

class WishBlueprintInfo {
  const WishBlueprintInfo({
    this.projectName = '',
    this.summary = '',
    this.techStack = '',
    this.entryFile = '',
    this.buildCommand = '',
    this.testCommand = '',
    this.architectureNotes = '',
  });

  final String projectName;
  final String summary;
  final String techStack;
  final String entryFile;
  final String buildCommand;
  final String testCommand;
  final String architectureNotes;

  factory WishBlueprintInfo.fromJson(Map<String, dynamic> j) =>
      WishBlueprintInfo(
        projectName: (j['projectName'] ?? '').toString(),
        summary: (j['summary'] ?? '').toString(),
        techStack: (j['techStack'] ?? '').toString(),
        entryFile: (j['entryFile'] ?? '').toString(),
        buildCommand: (j['buildCommand'] ?? '').toString(),
        testCommand: (j['testCommand'] ?? '').toString(),
        architectureNotes: (j['architectureNotes'] ?? '').toString(),
      );
}

class SavedWishWorkflow {
  SavedWishWorkflow({
    required this.id,
    required this.name,
    this.description = '',
    List<WishWorkflowNode>? nodes,
    this.builtin = false,
    this.updatedAt = '',
  }) : nodes = nodes ?? [];

  String id;
  String name;
  String description;
  List<WishWorkflowNode> nodes;
  bool builtin;
  String updatedAt;

  SavedWishWorkflow copy() => SavedWishWorkflow(
        id: id,
        name: name,
        description: description,
        nodes: nodes.map((n) => n.copy()).toList(),
        builtin: builtin,
        updatedAt: updatedAt,
      );

  factory SavedWishWorkflow.fromJson(Map<String, dynamic> j) =>
      SavedWishWorkflow(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
        nodes: ((j['nodes'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WishWorkflowNode.fromJson)
            .toList(),
        builtin: j['builtin'] == true,
        updatedAt: (j['updatedAt'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'nodes': nodes.map((n) => n.toJson()).toList(),
        'builtin': builtin,
      };
}

class WishWorkflowNode {
  WishWorkflowNode({
    required this.id,
    required this.name,
    required this.kind,
    this.enabled = true,
    List<String>? dependsOn,
    this.granularity = 'standard',
    this.leaderAuthoredPrompt = true,
    this.assigneeRole = '',
    List<String>? participantRoles,
    this.synthesizerRole = '',
    this.consensusMode = 'single_pass',
    this.maxRounds = 4,
    this.requireApproval = false,
    this.pauseForReview = false,
    this.instruction = '',
    this.workerPrompt = '',
    this.assignReason = '',
    this.permissionMode = 'workspace-write',
    this.runStaticChecks = true,
    this.shellCommand = '',
    this.useAiJudge = true,
    this.minScore = 85,
    this.passKeyword = '',
    this.failStrategy = 'by_owner',
    this.fixRole = '',
    this.gotoNodeId = '',
    this.maxLoops = 2,
  })  : dependsOn = dependsOn ?? [],
        participantRoles = participantRoles ?? [];

  String id;
  String name;
  /// roundtable | leader_plan | parallel_dev | agent_step | verify_gate | human_gate
  String kind;
  bool enabled;
  /// Upstream DAG node IDs; multiple nodes sharing the same `dependsOn` execute in PARALLEL!
  List<String> dependsOn;
  /// coarse (宏观阶段) | standard (标准模块) | fine (细粒度任务)
  String granularity;
  /// When true on a fixed/custom node, Leader automatically authors a tailored `workerPrompt`!
  bool leaderAuthoredPrompt;
  String assigneeRole;
  List<String> participantRoles;
  String synthesizerRole;
  String consensusMode; // unanimous | single_pass
  int maxRounds;
  bool requireApproval;
  bool pauseForReview;
  String instruction;
  String workerPrompt;
  String assignReason;
  String permissionMode;
  bool runStaticChecks;
  String shellCommand;
  bool useAiJudge;
  int minScore;
  String passKeyword;
  String failStrategy; // by_owner | specific_role | goto_node | stop
  String fixRole;
  String gotoNodeId;
  int maxLoops;

  WishWorkflowNode copy() => WishWorkflowNode(
        id: id,
        name: name,
        kind: kind,
        enabled: enabled,
        dependsOn: List<String>.from(dependsOn),
        granularity: granularity,
        leaderAuthoredPrompt: leaderAuthoredPrompt,
        assigneeRole: assigneeRole,
        participantRoles: List<String>.from(participantRoles),
        synthesizerRole: synthesizerRole,
        consensusMode: consensusMode,
        maxRounds: maxRounds,
        requireApproval: requireApproval,
        pauseForReview: pauseForReview,
        instruction: instruction,
        workerPrompt: workerPrompt,
        assignReason: assignReason,
        permissionMode: permissionMode,
        runStaticChecks: runStaticChecks,
        shellCommand: shellCommand,
        useAiJudge: useAiJudge,
        minScore: minScore,
        passKeyword: passKeyword,
        failStrategy: failStrategy,
        fixRole: fixRole,
        gotoNodeId: gotoNodeId,
        maxLoops: maxLoops,
      );

  factory WishWorkflowNode.fromJson(Map<String, dynamic> j) => WishWorkflowNode(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        kind: (j['kind'] ?? 'agent_step').toString(),
        enabled: j['enabled'] != false,
        dependsOn: ((j['dependsOn'] as List?) ?? const [])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList(),
        granularity: (j['granularity'] ?? 'standard').toString(),
        leaderAuthoredPrompt: j['leaderAuthoredPrompt'] != false,
        assigneeRole: (j['assigneeRole'] ?? '').toString(),
        participantRoles: ((j['participantRoles'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        synthesizerRole: (j['synthesizerRole'] ?? '').toString(),
        consensusMode: (j['consensusMode'] ?? 'single_pass').toString(),
        maxRounds:
            j['maxRounds'] is num ? (j['maxRounds'] as num).toInt() : 4,
        requireApproval: j['requireApproval'] == true,
        pauseForReview: j['pauseForReview'] == true,
        instruction: (j['instruction'] ?? '').toString(),
        workerPrompt: (j['workerPrompt'] ?? '').toString(),
        assignReason: (j['assignReason'] ?? '').toString(),
        permissionMode:
            (j['permissionMode'] ?? 'workspace-write').toString(),
        runStaticChecks: j['runStaticChecks'] != false,
        shellCommand: (j['shellCommand'] ?? '').toString(),
        useAiJudge: j['useAiJudge'] != false,
        minScore: j['minScore'] is num ? (j['minScore'] as num).toInt() : 85,
        passKeyword: (j['passKeyword'] ?? '').toString(),
        failStrategy: (j['failStrategy'] ?? 'by_owner').toString(),
        fixRole: (j['fixRole'] ?? '').toString(),
        gotoNodeId: (j['gotoNodeId'] ?? '').toString(),
        maxLoops: j['maxLoops'] is num ? (j['maxLoops'] as num).toInt() : 2,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind,
        'enabled': enabled,
        'dependsOn': dependsOn,
        'granularity': granularity,
        'leaderAuthoredPrompt': leaderAuthoredPrompt,
        'assigneeRole': assigneeRole,
        'participantRoles': participantRoles,
        'synthesizerRole': synthesizerRole,
        'consensusMode': consensusMode,
        'maxRounds': maxRounds,
        'requireApproval': requireApproval,
        'pauseForReview': pauseForReview,
        'instruction': instruction,
        'workerPrompt': workerPrompt,
        'assignReason': assignReason,
        'permissionMode': permissionMode,
        'runStaticChecks': runStaticChecks,
        'shellCommand': shellCommand,
        'useAiJudge': useAiJudge,
        'minScore': minScore,
        'passKeyword': passKeyword,
        'failStrategy': failStrategy,
        'fixRole': fixRole,
        'gotoNodeId': gotoNodeId,
        'maxLoops': maxLoops,
      };
}

class WishWorkflowNodeRun {
  const WishWorkflowNodeRun({
    required this.nodeId,
    required this.nodeName,
    required this.kind,
    this.status = 'pending',
    this.attempts = 0,
    this.score,
    this.verdict = '',
    this.routedTo = '',
    this.outputPreview = '',
    this.elapsedMs = 0,
  });

  final String nodeId;
  final String nodeName;
  final String kind;
  final String status; // pending | running | waiting_gate | looping | passed | failed | skipped
  final int attempts;
  final int? score;
  final String verdict;
  final String routedTo;
  final String outputPreview;
  final int elapsedMs;

  factory WishWorkflowNodeRun.fromJson(Map<String, dynamic> j) =>
      WishWorkflowNodeRun(
        nodeId: (j['nodeId'] ?? '').toString(),
        nodeName: (j['nodeName'] ?? '').toString(),
        kind: (j['kind'] ?? '').toString(),
        status: (j['status'] ?? 'pending').toString(),
        attempts: j['attempts'] is num ? (j['attempts'] as num).toInt() : 0,
        score: j['score'] is num ? (j['score'] as num).toInt() : null,
        verdict: (j['verdict'] ?? '').toString(),
        routedTo: (j['routedTo'] ?? '').toString(),
        outputPreview: (j['outputPreview'] ?? '').toString(),
        elapsedMs:
            j['elapsedMs'] is num ? (j['elapsedMs'] as num).toInt() : 0,
      );
}

class WishRun {
  WishRun({
    required this.id,
    required this.title,
    required this.wishPrompt,
    this.projectDir = '',
    this.worktreeBranch = '',
    this.leaderRoleKey = '',
    this.phase = 'roundtable',
    this.status = 'running',
    this.activeNodeId = '',
    this.waitingGateReason = '',
    this.workflowMode = 'user_defined',
    this.workflowName = '',
    this.workflowRationale = '',
    this.iteration = 1,
    this.previewEntry = '',
    this.error = '',
    this.updatedAt = '',
    this.blueprint,
    this.workflowNodes = const [],
    this.nodeRuns = const [],
    this.team = const [],
    List<WishMessage>? messages,
    List<WishModule>? modules,
    this.qaRounds = const [],
    this.deliverableFiles = const [],
  })  : messages = messages ?? [],
        modules = modules ?? [];

  final String id;
  final String title;
  final String wishPrompt;
  final String projectDir;
  final String worktreeBranch;
  final String leaderRoleKey;
  final String phase;
  final String status;
  final String activeNodeId;
  final String waitingGateReason;
  final String workflowMode; // leader_auto | user_defined
  final String workflowName;
  final String workflowRationale;
  final int iteration;
  final String previewEntry;
  final String error;
  final String updatedAt;
  final WishBlueprintInfo? blueprint;
  final List<WishWorkflowNode> workflowNodes;
  final List<WishWorkflowNodeRun> nodeRuns;
  final List<WishTeamMember> team;
  final List<WishMessage> messages;
  final List<WishModule> modules;
  final List<WishQaRound> qaRounds;
  final List<DeliverableFile> deliverableFiles;

  factory WishRun.fromJson(Map<String, dynamic> j) => WishRun(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        wishPrompt: (j['wishPrompt'] ?? '').toString(),
        projectDir: (j['projectDir'] ?? '').toString(),
        worktreeBranch: (j['worktreeBranch'] ?? '').toString(),
        leaderRoleKey: (j['leaderRoleKey'] ?? '').toString(),
        phase: (j['phase'] ?? 'roundtable').toString(),
        status: (j['status'] ?? 'running').toString(),
        activeNodeId: (j['activeNodeId'] ?? '').toString(),
        waitingGateReason: (j['waitingGateReason'] ?? '').toString(),
        workflowMode: (j['workflowMode'] ?? 'user_defined').toString(),
        workflowName: (j['workflowName'] ?? '').toString(),
        workflowRationale: (j['workflowRationale'] ?? '').toString(),
        iteration: j['iteration'] is num ? (j['iteration'] as num).toInt() : 1,
        previewEntry: (j['previewEntry'] ?? '').toString(),
        error: (j['error'] ?? '').toString(),
        updatedAt: (j['updatedAt'] ?? '').toString(),
        blueprint: j['blueprint'] is Map<String, dynamic>
            ? WishBlueprintInfo.fromJson(j['blueprint'] as Map<String, dynamic>)
            : null,
        workflowNodes: ((j['workflowNodes'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WishWorkflowNode.fromJson)
            .toList(),
        nodeRuns: ((j['nodeRuns'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WishWorkflowNodeRun.fromJson)
            .toList(),
        team: ((j['team'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WishTeamMember.fromJson)
            .toList(),
        messages: ((j['messages'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WishMessage.fromJson)
            .toList(),
        modules: ((j['modules'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WishModule.fromJson)
            .toList(),
        qaRounds: ((j['qaRounds'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(WishQaRound.fromJson)
            .toList(),
        deliverableFiles: ((j['deliverableFiles'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(DeliverableFile.fromJson)
            .toList(),
      );
}

class SessionTurn {
  SessionTurn({
    required this.id,
    required this.index,
    required this.prompt,
    this.personaName = '',
    this.providerId = '',
    this.model = '',
    this.effort = '',
    this.status = 'completed',
    this.response = '',
    this.thinking = '',
    this.error = '',
    this.handoffInjected = false,
    this.nativeSessionId = '',
    this.elapsedMs = 0,
    this.inputTokens = 0,
    this.outputTokens = 0,
    this.attachedFiles = const [],
    List<ToolCallItem>? toolCalls,
    this.touchedFiles = const [],
    this.createdAt = '',
  }) : toolCalls = toolCalls ?? [];

  final String id;
  final int index;
  final String prompt;
  final String personaName;
  final String providerId;
  final String model;
  final String effort;
  final String status;
  String response;
  String thinking;
  final String error;
  final bool handoffInjected;
  final String nativeSessionId;
  final int elapsedMs;
  final int inputTokens;
  final int outputTokens;
  final List<String> attachedFiles;
  final List<ToolCallItem> toolCalls;
  final List<String> touchedFiles;
  final String createdAt;

  factory SessionTurn.fromJson(Map<String, dynamic> j) => SessionTurn(
        id: (j['id'] ?? '').toString(),
        index: j['index'] is num ? (j['index'] as num).toInt() : 0,
        prompt: (j['prompt'] ?? '').toString(),
        personaName: (j['personaName'] ?? '').toString(),
        providerId: (j['providerId'] ?? '').toString(),
        model: (j['model'] ?? '').toString(),
        effort: (j['effort'] ?? '').toString(),
        status: (j['status'] ?? 'completed').toString(),
        response: (j['response'] ?? '').toString(),
        thinking: (j['thinking'] ?? '').toString(),
        error: (j['error'] ?? '').toString(),
        handoffInjected: j['handoffInjected'] == true,
        nativeSessionId: (j['nativeSessionId'] ?? '').toString(),
        elapsedMs: j['elapsedMs'] is num ? (j['elapsedMs'] as num).toInt() : 0,
        inputTokens:
            j['inputTokens'] is num ? (j['inputTokens'] as num).toInt() : 0,
        outputTokens:
            j['outputTokens'] is num ? (j['outputTokens'] as num).toInt() : 0,
        attachedFiles: ((j['attachedFiles'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        toolCalls: ((j['toolCalls'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(ToolCallItem.fromJson)
            .toList(),
        touchedFiles: ((j['touchedFiles'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        createdAt: (j['createdAt'] ?? '').toString(),
      );
}

class ChatSession {
  ChatSession({
    required this.id,
    required this.title,
    this.projectId = '',
    this.cwd = '',
    this.worktreePath = '',
    this.worktreeBranch = '',
    this.status = 'idle',
    this.includeProjectSpec = true,
    this.compactedSummary = '',
    this.pinnedFiles = const [],
    List<SessionTurn>? turns,
    this.updatedAt = '',
  }) : turns = turns ?? [];

  final String id;
  final String title;
  final String projectId;
  final String cwd;
  final String worktreePath;
  final String worktreeBranch;
  final String status;
  final bool includeProjectSpec;
  final String compactedSummary;
  final List<String> pinnedFiles;
  final List<SessionTurn> turns;
  final String updatedAt;

  factory ChatSession.fromJson(Map<String, dynamic> j) => ChatSession(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        projectId: (j['projectId'] ?? '').toString(),
        cwd: (j['cwd'] ?? '').toString(),
        worktreePath: (j['worktreePath'] ?? '').toString(),
        worktreeBranch: (j['worktreeBranch'] ?? '').toString(),
        status: (j['status'] ?? 'idle').toString(),
        includeProjectSpec: j['includeProjectSpec'] != false,
        compactedSummary: (j['compactedSummary'] ?? '').toString(),
        pinnedFiles: ((j['pinnedFiles'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList(),
        turns: ((j['turns'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SessionTurn.fromJson)
            .toList(),
        updatedAt: (j['updatedAt'] ?? '').toString(),
      );
}

class GitFileChange {
  const GitFileChange({
    required this.path,
    this.status = 'modified',
    this.staged = false,
    this.insertions = 0,
    this.deletions = 0,
    this.diff = '',
  });

  final String path;
  final String status;
  final bool staged;
  final int insertions;
  final int deletions;
  final String diff;

  /// Matches Rust `src/model.rs` GitFileDiff (`added`, `removed`, `diff`).
  factory GitFileChange.fromJson(Map<String, dynamic> j) => GitFileChange(
        path: (j['path'] ?? '').toString(),
        status: (j['status'] ?? 'modified').toString(),
        staged: j['staged'] == true,
        insertions: j['added'] is num
            ? (j['added'] as num).toInt()
            : (j['insertions'] is num ? (j['insertions'] as num).toInt() : 0),
        deletions: j['removed'] is num
            ? (j['removed'] as num).toInt()
            : (j['deletions'] is num ? (j['deletions'] as num).toInt() : 0),
        diff: (j['diff'] ?? '').toString(),
      );
}

class GitStatusInfo {
  const GitStatusInfo({
    this.isRepo = false,
    this.branch = '',
    this.clean = true,
    this.summary = '',
    this.diffText = '',
    this.changedFiles = const [],
  });

  final bool isRepo;
  final String branch;
  final bool clean;
  final String summary;
  final String diffText;
  final List<GitFileChange> changedFiles;

  /// Matches Rust `src/model.rs` GitStatusInfo (`fileDiffs` + fallback to `changedFiles`).
  factory GitStatusInfo.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const GitStatusInfo();
    final diffs = ((j['fileDiffs'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(GitFileChange.fromJson)
        .toList();
    final files = diffs.isNotEmpty
        ? diffs
        : ((j['changedFiles'] as List?) ?? const []).map((e) {
            if (e is Map<String, dynamic>) return GitFileChange.fromJson(e);
            return GitFileChange(path: e.toString());
          }).toList();
    return GitStatusInfo(
      isRepo: j['isRepo'] == true,
      branch: (j['branch'] ?? '').toString(),
      clean: j['clean'] != false,
      summary: (j['summary'] ?? '').toString(),
      diffText: (j['diffText'] ?? '').toString(),
      changedFiles: files,
    );
  }
}

class WorktreeInfo {
  const WorktreeInfo({
    required this.path,
    required this.branch,
    this.head = '',
    this.isMain = false,
  });

  final String path;
  final String branch;
  final String head;
  final bool isMain;

  factory WorktreeInfo.fromJson(Map<String, dynamic> j) => WorktreeInfo(
        path: (j['path'] ?? '').toString(),
        branch: (j['branch'] ?? '').toString(),
        head: (j['head'] ?? '').toString(),
        isMain: j['isMain'] == true,
      );
}

class PromptSnippet {
  const PromptSnippet({
    required this.id,
    required this.title,
    this.slashCmd = '',
    this.category = '',
    required this.content,
  });

  final String id;
  final String title;
  final String slashCmd;
  final String category;
  final String content;

  factory PromptSnippet.fromJson(Map<String, dynamic> j) => PromptSnippet(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        slashCmd: (j['slashCmd'] ?? '').toString(),
        category: (j['category'] ?? '').toString(),
        content: (j['content'] ?? '').toString(),
      );
}

class BoardColumn {
  const BoardColumn({
    required this.id,
    required this.name,
    this.color = '#64748b',
    this.autoRole = '',
  });

  final String id;
  final String name;
  final String color;
  final String autoRole;

  factory BoardColumn.fromJson(Map<String, dynamic> j) => BoardColumn(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        color: (j['color'] ?? '#64748b').toString(),
        autoRole: (j['autoRole'] ?? '').toString(),
      );
}

class BoardCard {
  const BoardCard({
    required this.id,
    required this.title,
    this.description = '',
    required this.columnId,
    this.priority = 'medium',
    this.tags = const [],
    this.launchMode = 'session',
    this.useWorktree = false,
  });

  final String id;
  final String title;
  final String description;
  final String columnId;
  final String priority;
  final List<String> tags;
  final String launchMode;
  final bool useWorktree;

  factory BoardCard.fromJson(Map<String, dynamic> j) => BoardCard(
        id: (j['id'] ?? '').toString(),
        title: (j['title'] ?? '').toString(),
        description: (j['description'] ?? '').toString(),
        columnId: (j['columnId'] ?? 'backlog').toString(),
        priority: (j['priority'] ?? 'medium').toString(),
        tags: ((j['tags'] as List?) ?? const []).map((e) => e.toString()).toList(),
        launchMode: (j['launchMode'] ?? 'session').toString(),
        useWorktree: j['useWorktree'] == true,
      );
}

String effortLabel(String e) => switch (e) {
      '' => '自动',
      'none' => '关闭',
      'minimal' => '极简',
      'low' => '低',
      'medium' => '中',
      'high' => '高',
      'xhigh' => '极高',
      'max' => '最大',
      'ultra' => '极限',
      _ => e,
    };

String onlineStatusLabel(String st) => switch (st) {
      'online' => '立即可用',
      'probing' => '检测中',
      'unconfigured' => '未配置密钥',
      'degraded' => '不可用/异常',
      'auth_required' => '需登录/鉴权',
      'offline' => '离线',
      'uninstalled' => '未安装',
      _ => '待检测',
    };

String formatBytes(int b) {
  if (b <= 0) return '0 B';
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
  return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String runStatusLabel(String st) => switch (st) {
      'running' => '进行中',
      'consensus' => '已达成共识',
      'completed' => '已完成',
      'waiting_approval' || 'waiting_gate' => '待确认',
      'stopped' => '已中止',
      'failed' => '异常',
      _ => '就绪',
    };

String formatDurationMs(int ms) {
  if (ms <= 0) return '';
  if (ms < 1000) return '${ms}ms';
  final sec = ms / 1000.0;
  if (sec < 60) return '${sec.toStringAsFixed(1)}s';
  final m = ms ~/ 60000;
  final s = (ms % 60000) ~/ 1000;
  return '${m}m${s}s';
}

String formatResetIso(String iso) {
  if (iso.isEmpty) return '';
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return '';
  String p2(int n) => n.toString().padLeft(2, '0');
  return '${p2(dt.month)}-${p2(dt.day)} ${p2(dt.hour)}:${p2(dt.minute)} 重置';
}

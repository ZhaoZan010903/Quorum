import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/quorum_models.dart';
import '../theme/quorum_theme.dart';
import 'ai_chan_registry.dart';
import 'emil_motion.dart';

/// Unified CC-haha × Orca Agent Teams Command Canvas:
/// - Calm neutral Orca surfaces (zero clashing neon/mint toy boxes!)
/// - Top Half (`TEAM FORMATION`):
///   - Centered Leader card with PERMANENT `★ LEADER` badge (never hidden while speaking!)
///   - Clean orthogonal `LEAD_BUS` / `PEER_BUS` message flight tracks (never crossing text!)
///   - Independent Worker studio cards displaying LARGE 8-expression AI-chan bust portraits,
///     live independent thinking / roundtable stance, AND personal split-task progress bars
/// - Bottom Half (`SPLIT TASKS`):
///   - Unified Split-Task Completion Board showing every split module & workflow milestone,
///     claimed AI-chan owner, live completion status, and click-to-inspect
/// - Compact Inline Live Speech Strip directly beneath Formation when dialogue is active
class AiChanRoundtableStage extends StatefulWidget {
  const AiChanRoundtableStage({
    super.key,
    required this.members,
    required this.allTeam,
    required this.messages,
    required this.runStatus,
    this.modules = const [],
    this.workflowNodes = const [],
    this.nodeRuns = const [],
    this.selectedRoleTitle = '',
    this.selectedTaskId = '',
    required this.onSelectRole,
    this.onSelectTask,
    this.focusedMessageId,
    this.onClearFocusMessage,
  });

  final List<WishTeamMember> members;
  final List<WishTeamMember> allTeam;
  final List<WishMessage> messages;
  final String runStatus;
  final List<WishModule> modules;
  final List<WishWorkflowNode> workflowNodes;
  final List<WishWorkflowNodeRun> nodeRuns;
  final String selectedRoleTitle;
  final String selectedTaskId;
  final ValueChanged<String> onSelectRole;
  final ValueChanged<String>? onSelectTask;
  final String? focusedMessageId;
  final VoidCallback? onClearFocusMessage;

  @override
  State<AiChanRoundtableStage> createState() => _AiChanRoundtableStageState();
}

class _AiChanRoundtableStageState extends State<AiChanRoundtableStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _busCtrl;

  bool get _isLive => widget.runStatus == 'running';

  @override
  void initState() {
    super.initState();
    _busCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1700),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnim();
  }

  @override
  void didUpdateWidget(covariant AiChanRoundtableStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnim();
  }

  void _syncAnim() {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_isLive && !reduce) {
      if (!_busCtrl.isAnimating) _busCtrl.repeat();
    } else {
      if (_busCtrl.isAnimating) _busCtrl.stop();
    }
  }

  @override
  void dispose() {
    _busCtrl.dispose();
    super.dispose();
  }

  static String stanceOf(WishMessage m) {
    if (m.kind == 'consensus') return 'consensus';
    final t = m.content.trim();
    if (t.isEmpty) return 'thinking';
    final u = t.toUpperCase();
    if (t.startsWith('[执行失败]')) return 'error';
    if (u.contains('[OBJECT]') || u.contains('[COUNTER]')) return 'object';
    if (u.contains('[GREEN]') ||
        u.contains('[AGREE]') ||
        t.contains('亮绿灯') ||
        t.startsWith('同意') ||
        t.startsWith('赞同')) {
      return 'green';
    }
    if (u.contains('[AMEND]') || t.contains('附条件')) return 'amend';
    return 'proposal';
  }

  static String cleanExcerpt(String raw, {int maxChars = 110}) {
    final stripped = raw
        .replaceAll(
            RegExp(r'\[(?:GREEN|AGREE|AMEND|OBJECT|COUNTER)\]',
                caseSensitive: false),
            '')
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' [代码] ')
        .replaceAll(RegExp(r'[#*`>_]+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (stripped.length <= maxChars) return stripped;
    return '${stripped.substring(0, maxChars).trimRight()}…';
  }

  /// Builds unified trackable split tasks from modules (preferred) or workflow nodes.
  List<_UnifiedTaskItem> _buildSplitTasks(List<WishTeamMember> team) {
    final items = <_UnifiedTaskItem>[];
    if (widget.modules.isNotEmpty) {
      for (final mod in widget.modules) {
        final owner = team
            .where((m) =>
                m.roleKey == mod.ownerRole || m.roleTitle == mod.ownerRole)
            .firstOrNull;
        final st = switch (mod.status) {
          'done' || 'passed' || 'completed' => 'done',
          'running' || 'coding' || 'fixing' => 'running',
          'failed' || 'error' => 'failed',
          _ => 'pending',
        };
        items.add(_UnifiedTaskItem(
          id: 'mod:${mod.id}',
          title: mod.title,
          owner: owner,
          ownerFallback: mod.ownerRole,
          status: st,
          meta: mod.writtenFiles.isNotEmpty
              ? '${mod.writtenFiles.length} 个文件'
              : (mod.targetFiles.isNotEmpty
                  ? '目标 ${mod.targetFiles.length} 个文件'
                  : (mod.workerPrompt.isNotEmpty ? 'Leader 已配提示词' : '待分配')),
          isModule: true,
        ));
      }
      // Append QA / Verification gate summary if present in nodeRuns
      for (final n in widget.workflowNodes) {
        if (n.kind == 'verify_gate') {
          final nr = widget.nodeRuns
              .where((r) => r.nodeId == n.id)
              .firstOrNull;
          final owner = team
              .where((m) =>
                  m.roleKey == n.assigneeRole ||
                  m.roleKey == 'qa' ||
                  m.roleTitle.contains('测试'))
              .firstOrNull;
          final st = switch (nr?.status ?? 'pending') {
            'passed' => 'done',
            'running' || 'looping' => 'running',
            'failed' => 'failed',
            _ => 'pending',
          };
          items.add(_UnifiedTaskItem(
            id: 'node:${n.id}',
            title: n.name,
            owner: owner,
            ownerFallback: n.assigneeRole,
            status: st,
            meta: nr?.score != null
                ? '验收 ${nr!.score} 分'
                : (nr?.verdict.isNotEmpty == true ? nr!.verdict : '质量闸门'),
            isModule: false,
          ));
        }
      }
      return items;
    }

    // Before modules are materialized, surface workflow stages as trackable split milestones
    for (final n in widget.workflowNodes) {
      final nr = widget.nodeRuns.where((r) => r.nodeId == n.id).firstOrNull;
      final ownerKey = n.assigneeRole.isNotEmpty
          ? n.assigneeRole
          : (n.participantRoles.isNotEmpty ? n.participantRoles.first : '');
      final owner = team.where((m) => m.roleKey == ownerKey).firstOrNull ??
          (n.kind == 'leader_plan'
              ? team.where((m) => m.isLeader).firstOrNull
              : null);
      final st = switch (nr?.status ?? (n.enabled ? 'pending' : 'skipped')) {
        'passed' => 'done',
        'running' || 'looping' => 'running',
        'failed' => 'failed',
        'waiting_gate' => 'running',
        _ => 'pending',
      };
      items.add(_UnifiedTaskItem(
        id: 'node:${n.id}',
        title: n.name,
        owner: owner,
        ownerFallback: ownerKey,
        status: st,
        meta: nr?.score != null
            ? '${nr!.score} 分'
            : (nr?.verdict.isNotEmpty == true
                ? nr!.verdict
                : (n.participantRoles.length > 1
                    ? '${n.participantRoles.length} 人协作'
                    : '流程节点')),
        isModule: false,
      ));
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final members = widget.members;
    if (members.isEmpty) return const SizedBox.shrink();

    final leader = members.where((m) => m.isLeader).firstOrNull ?? members.first;
    final workers = members.where((m) => m != leader).toList();
    final ordered = [leader, ...workers];

    // Replay cursor or live latest message
    final focusedIdx = (widget.focusedMessageId != null &&
            widget.focusedMessageId!.isNotEmpty)
        ? widget.messages.indexWhere((m) => m.id == widget.focusedMessageId)
        : -1;
    final bool isReplaying = focusedIdx >= 0;
    final activeMessages = isReplaying
        ? widget.messages.sublist(0, focusedIdx + 1)
        : widget.messages;
    final activeMsg = activeMessages.isNotEmpty ? activeMessages.last : null;

    final hasCharter = activeMessages.any((m) => m.kind == 'consensus');
    final latestRound =
        activeMessages.fold<int>(0, (mx, m) => m.round > mx ? m.round : mx);

    // Per-member stance, latest message, and personal task counts
    final stances = <String, String>{};
    final lastMsgByRole = <String, WishMessage>{};
    int greenCount = 0;
    for (final m in ordered) {
      final mine = activeMessages
          .where((msg) => msg.roleTitle == m.roleTitle)
          .toList();
      final last = mine.isNotEmpty ? mine.last : null;
      if (last != null) lastMsgByRole[m.roleTitle] = last;
      final st = last == null ? 'waiting' : stanceOf(last);
      stances[m.roleTitle] = st;
      if (st == 'green' || st == 'amend' || st == 'consensus') {
        greenCount++;
      }
    }
    final allGreen = greenCount >= ordered.length;

    // Split tasks & per-member progress calculation
    final splitTasks = _buildSplitTasks(widget.allTeam.isNotEmpty ? widget.allTeam : ordered);
    final tasksDone = splitTasks.where((t) => t.status == 'done').length;
    final tasksRunning = splitTasks.where((t) => t.status == 'running').length;

    ({int done, int total, _UnifiedTaskItem? current}) progressFor(
        WishTeamMember m) {
      final mine = splitTasks
          .where((t) =>
              t.owner?.roleKey == m.roleKey ||
              t.ownerFallback == m.roleKey ||
              t.ownerFallback == m.roleTitle)
          .toList();
      final d = mine.where((t) => t.status == 'done').length;
      final cur = mine.where((t) => t.status == 'running').firstOrNull ??
          mine.where((t) => t.status == 'pending').firstOrNull ??
          (mine.isNotEmpty ? mine.last : null);
      return (done: d, total: mine.length, current: cur);
    }

    // Speaker & Listener resolution for the orthogonal bus
    int speakerIdx = activeMsg != null
        ? ordered.indexWhere((m) => m.roleTitle == activeMsg.roleTitle)
        : -1;
    if (speakerIdx < 0) speakerIdx = 0;

    final targetIndices = <int>[];
    String targetLabel = '全体成员';
    if (activeMsg != null) {
      final rt = activeMsg.replyTo.replaceFirst('@', '').trim();
      if (rt.isEmpty || rt.contains('全体')) {
        targetLabel = '全体成员';
        for (int i = 0; i < ordered.length; i++) {
          if (i != speakerIdx) targetIndices.add(i);
        }
      } else {
        targetLabel = rt;
        final ti = ordered.indexWhere(
          (m) => m.roleTitle == rt || rt.contains(m.roleTitle),
        );
        if (ti >= 0 && ti != speakerIdx) {
          targetIndices.add(ti);
        } else {
          for (int i = 0; i < ordered.length; i++) {
            if (i != speakerIdx) targetIndices.add(i);
          }
        }
      }
    }

    final speakerMember = ordered[speakerIdx];
    final speakerProfile =
        AiChanRegistry.forMember(speakerMember, team: widget.allTeam);
    final speakerTint = speakerProfile.accentFor(context);
    final speakerStance = activeMsg != null
        ? stanceOf(activeMsg)
        : (stances[speakerMember.roleTitle] ?? 'waiting');
    final speakerMood = AiChanRegistry.inferMood(
      stance: speakerStance,
      content: activeMsg?.content ?? '',
      isLeader: speakerMember.isLeader,
      allGreen: allGreen,
    );

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: c.bgApp,
        borderRadius: BorderRadius.circular(QuorumRadius.md),
        border: Border.all(color: c.border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(QuorumRadius.md - 1),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── 1. Calm Single-Line Orca Command Strip ──
            Container(
              padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
              decoration: BoxDecoration(
                color: c.bgSurface,
                border: Border(bottom: BorderSide(color: c.border)),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Wrap(
                    spacing: 7,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      QuorumStatusDot(
                        color: allGreen
                            ? c.success
                            : (_isLive ? c.accent : c.textMuted),
                        pulse: _isLive && !hasCharter,
                        size: 7,
                      ),
                      Text(
                        'AI 娘圆桌剧场 · 绿灯表决台',
                        style: TextStyle(
                          fontSize: QuorumType.control,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                      if (latestRound > 0)
                        QuorumPill(label: 'R$latestRound', mono: true),
                      if (isReplaying && widget.onClearFocusMessage != null)
                        QuorumPressable(
                          onTap: widget.onClearFocusMessage!,
                          child: QuorumPill(
                            label: '回放 #${focusedIdx + 1} · 回到实时 ×',
                            bg: c.warningSoft,
                            fg: c.warning,
                          ),
                        ),
                      if (widget.selectedRoleTitle.isNotEmpty)
                        QuorumPressable(
                          onTap: () => widget.onSelectRole(''),
                          child: QuorumPill(
                            label: '检视: ${widget.selectedRoleTitle} ×',
                            bg: c.accentSoft,
                            fg: c.accent,
                          ),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      QuorumPill(
                        label: allGreen
                            ? '绿灯 $greenCount/${ordered.length}'
                            : '绿灯 $greenCount/${ordered.length}',
                        dotColor: allGreen ? c.success : c.textMuted,
                        bg: allGreen
                            ? c.success.withValues(alpha: isDark ? 0.16 : 0.09)
                            : c.bgSubtle,
                        fg: allGreen ? c.success : c.textSecondary,
                      ),
                      if (splitTasks.isNotEmpty)
                        QuorumPill(
                          label: '任务 $tasksDone/${splitTasks.length}',
                          dotColor: tasksRunning > 0
                              ? c.accent
                              : (tasksDone == splitTasks.length
                                  ? c.success
                                  : c.textMuted),
                          bg: c.bgSubtle,
                          fg: c.textSecondary,
                          mono: true,
                        ),
                      if (hasCharter)
                        QuorumPill(
                          label: '✦ Leader 已拍板',
                          bg: c.accentSoft,
                          fg: c.accent,
                        ),
                    ],
                  ),
                ],
              ),
            ),

            // ── 2. CC-HAHA TEAM FORMATION (Leader -> Orthogonal Bus -> Independent Workers) ──
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Text(
                        'TEAM FORMATION · 编队与独立思考',
                        style: kMonoStyle.copyWith(
                          fontSize: 10.2,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                          color: c.textMuted,
                        ),
                      ),
                      if (activeMsg != null)
                        Text(
                          '${speakerMember.roleTitle} ──▶ @$targetLabel',
                          style: TextStyle(
                            fontSize: QuorumType.badge,
                            fontWeight: FontWeight.w600,
                            color: c.textSecondary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Leader Hero Card (Centered, PERMANENT ★ LEADER badge!)
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: _buildAgentCard(
                        context,
                        c,
                        leader,
                        isLeaderCard: true,
                        stance: stances[leader.roleTitle] ?? 'waiting',
                        lastMsg: lastMsgByRole[leader.roleTitle],
                        progress: progressFor(leader),
                        isSpeaker: activeMsg != null && speakerIdx == 0,
                        isListener: activeMsg != null &&
                            targetIndices.contains(0) &&
                            targetIndices.length == 1,
                        isSelected:
                            widget.selectedRoleTitle == leader.roleTitle,
                        allGreen: allGreen,
                      ),
                    ),
                  ),

                  // Orthogonal CC-haha Lead/Peer Bus (NEVER overlaps text!)
                  if (workers.isNotEmpty)
                    SizedBox(
                      height: 30,
                      width: double.infinity,
                      child: AnimatedBuilder(
                        animation: _busCtrl,
                        builder: (_, _) => CustomPaint(
                          painter: _OrthogonalBusPainter(
                            workerCount: workers.length,
                            baseColor: c.borderStrong,
                            activeColor: speakerTint,
                            speakerIdx: activeMsg != null ? speakerIdx : -1,
                            targetIndices: targetIndices,
                            phase: _isLive ? _busCtrl.value : 0.65,
                            animate: _isLive && activeMsg != null,
                          ),
                        ),
                      ),
                    ),

                  // Independent Worker Cards Row/Grid
                  if (workers.isNotEmpty)
                    LayoutBuilder(
                      builder: (ctx, box) {
                        final cols = workers.length <= 2
                            ? workers.length
                            : (box.maxWidth >= 460 ? 3 : 2);
                        final spacing = 10.0;
                        final itemW =
                            (box.maxWidth - (cols - 1) * spacing) / cols;
                        return Wrap(
                          spacing: spacing,
                          runSpacing: spacing,
                          children: [
                            for (int i = 0; i < workers.length; i++)
                              SizedBox(
                                width: itemW,
                                child: _buildAgentCard(
                                  context,
                                  c,
                                  workers[i],
                                  isLeaderCard: false,
                                  stance:
                                      stances[workers[i].roleTitle] ?? 'waiting',
                                  lastMsg: lastMsgByRole[workers[i].roleTitle],
                                  progress: progressFor(workers[i]),
                                  isSpeaker:
                                      activeMsg != null && speakerIdx == i + 1,
                                  isListener: activeMsg != null &&
                                      targetIndices.contains(i + 1) &&
                                      targetIndices.length == 1,
                                  isSelected: widget.selectedRoleTitle ==
                                      workers[i].roleTitle,
                                  allGreen: allGreen,
                                ),
                              ),
                          ],
                        );
                      },
                    ),

                  // Compact Calm Live Speech Strip (only when there is dialogue to preview)
                  if (activeMsg != null) ...[
                    const SizedBox(height: 10),
                    _buildCompactDialogueStrip(
                      context,
                      c,
                      speaker: speakerMember,
                      profile: speakerProfile,
                      mood: speakerMood,
                      msg: activeMsg,
                      targetLabel: targetLabel,
                      isLive: _isLive,
                    ),
                  ],
                ],
              ),
            ),

            // ── 3. CC-HAHA SPLIT TASKS COMPLETION BOARD (Same Unified Canvas!) ──
            if (splitTasks.isNotEmpty) ...[
              Divider(height: 1, color: c.border),
              Container(
                color: c.bgSurface.withValues(alpha: isDark ? 0.55 : 0.65),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          'SPLIT TASKS · 拆分任务与完成情况',
                          style: kMonoStyle.copyWith(
                            fontSize: 10.2,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                            color: c.textMuted,
                          ),
                        ),
                        Text(
                          '完成 $tasksDone / ${splitTasks.length}${tasksRunning > 0 ? ' · $tasksRunning 进行中' : ''}',
                          style: kMonoStyle.copyWith(
                            fontSize: 10.5,
                            color: tasksDone == splitTasks.length
                                ? c.success
                                : c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (ctx, box) {
                        final cols = box.maxWidth >= 460 ? 2 : 1;
                        final spacing = 8.0;
                        final cardW =
                            (box.maxWidth - (cols - 1) * spacing) / cols;
                        return Wrap(
                          spacing: spacing,
                          runSpacing: spacing,
                          children: [
                            for (final task in splitTasks)
                              SizedBox(
                                width: cardW,
                                child: _buildSplitTaskCard(
                                  context,
                                  c,
                                  task,
                                  selected: widget.selectedTaskId == task.id,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildAgentCard(
    BuildContext context,
    QuorumColors c,
    WishTeamMember mem, {
    required bool isLeaderCard,
    required String stance,
    required WishMessage? lastMsg,
    required ({int done, int total, _UnifiedTaskItem? current}) progress,
    required bool isSpeaker,
    required bool isListener,
    required bool isSelected,
    required bool allGreen,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final profile = AiChanRegistry.forMember(mem, team: widget.allTeam);
    final tint = profile.accentFor(context);
    final mood = AiChanRegistry.inferMood(
      stance: stance,
      content: lastMsg?.content ?? '',
      isLeader: mem.isLeader,
      isMentioned: isListener,
      allGreen: allGreen,
    );
    final moodText = AiChanRegistry.moodLabel(mood);

    final bool workingNow =
        stance == 'thinking' || progress.current?.status == 'running';
    final Color statusDot = switch (stance) {
      'green' || 'consensus' => c.success,
      'amend' => c.warning,
      'object' || 'error' => c.danger,
      'thinking' => c.accent,
      _ => workingNow ? c.accent : c.textMuted,
    };

    final String statusLabel = switch (stance) {
      'consensus' => '已拍板',
      'green' => '亮绿灯',
      'amend' => '附条件',
      'object' => '提异议',
      'thinking' => '独立思考中',
      'error' => '异常',
      'proposal' => isSpeaker ? '发言中' : '已提案',
      _ => workingNow ? '执行任务中' : (isListener ? '倾听中' : '待命'),
    };

    final String thoughtPreview = lastMsg == null
        ? (workingNow
            ? '正在独立分析并执行当前分配任务...'
            : '等待进入发言或任务认领')
        : (lastMsg.content.trim().isEmpty
            ? '正在独立思考并组织结论...'
            : cleanExcerpt(lastMsg.content, maxChars: isLeaderCard ? 74 : 46));

    final double pct = progress.total > 0
        ? (progress.done / progress.total).clamp(0.0, 1.0)
        : ((stance == 'green' || stance == 'consensus') ? 1.0 : 0.0);

    // Calm Orca neutral surface: border ONLY subtly accents on selection or live speaking
    final Color borderCol = isSelected
        ? c.accent
        : (isSpeaker
            ? tint.withValues(alpha: 0.65)
            : (isLeaderCard ? c.borderStrong : c.border));

    return Tooltip(
      message: '${mem.roleTitle}（${profile.name} · $moodText）\n点击检视她的独立思考与拆分任务',
      child: QuorumPressable(
        onTap: () => widget.onSelectRole(isSelected ? '' : mem.roleTitle),
        scaleDown: 0.988,
        child: AnimatedContainer(
          duration: QuorumMotion.fast,
          curve: QuorumMotion.easeOut,
          padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: BorderRadius.circular(QuorumRadius.md),
            border: Border.all(
              color: borderCol,
              width: (isSelected || isSpeaker) ? 1.5 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: isSelected
                    ? c.accent.withValues(alpha: isDark ? 0.16 : 0.08)
                    : Colors.black.withValues(alpha: isDark ? 0.18 : 0.03),
                blurRadius: isSelected ? 12 : 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Identity Row: Large AI-chan Bust + Permanent LEADER Badge + Role & State
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(QuorumRadius.sm),
                    child: Container(
                      width: isLeaderCard ? 62 : 54,
                      height: isLeaderCard ? 70 : 62,
                      decoration: BoxDecoration(
                        color: c.bgApp,
                        borderRadius: BorderRadius.circular(QuorumRadius.sm),
                        border: Border.all(
                          color: isSpeaker
                              ? tint.withValues(alpha: 0.45)
                              : c.border,
                        ),
                      ),
                      child: AiChanBustPortrait(
                        profile: profile,
                        mood: mood,
                        height: isLeaderCard ? 68 : 60,
                        active: true,
                        highlighted: isSpeaker || isSelected,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Permanent ★ LEADER Tag (NEVER replaced by speaking state!) + Live Status
                        Wrap(
                          spacing: 5,
                          runSpacing: 3,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (mem.isLeader)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 5.5, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: c.warning
                                      .withValues(alpha: isDark ? 0.22 : 0.14),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: c.warning.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Text(
                                  '★ LEADER',
                                  style: kMonoStyle.copyWith(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: c.warning,
                                  ),
                                ),
                              ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                QuorumStatusDot(
                                  color: statusDot,
                                  pulse: workingNow && _isLive,
                                  size: 6,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  statusLabel,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: statusDot,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          mem.roleTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: QuorumType.control,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                profile.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: tint,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                '· $moodText',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: c.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 7),

              // Independent Thought / Latest Insight Micro-Strip
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: c.bgApp,
                  borderRadius: BorderRadius.circular(QuorumRadius.xs),
                ),
                child: Text(
                  thoughtPreview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.8,
                    color: c.textSecondary,
                  ),
                ),
              ),

              const SizedBox(height: 7),

              // Personal Split-Task Completion Bar + Current Claimed Task
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: pct,
                        minHeight: 3.5,
                        backgroundColor: c.bgSubtle,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          pct >= 1.0 ? c.success : c.accent,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    progress.total > 0
                        ? '${progress.done}/${progress.total}'
                        : (pct >= 1.0 ? '共识✓' : '讨论中'),
                    style: kMonoStyle.copyWith(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: pct >= 1.0 ? c.success : c.textMuted,
                    ),
                  ),
                ],
              ),
              if (progress.current != null) ...[
                const SizedBox(height: 4),
                Text(
                  '${progress.current!.status == 'done' ? '✓' : (progress.current!.status == 'running' ? '⚡' : '○')} ${progress.current!.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.2,
                    color: c.textMuted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactDialogueStrip(
    BuildContext context,
    QuorumColors c, {
    required WishTeamMember speaker,
    required AiChanProfile profile,
    required AiChanMood mood,
    required WishMessage msg,
    required String targetLabel,
    required bool isLive,
  }) {
    final tint = profile.accentFor(context);
    final isThinking = msg.content.trim().isEmpty && isLive;
    final excerpt = isThinking
        ? '正在深度思考并组织观点...'
        : cleanExcerpt(msg.content, maxChars: 135);

    return Container(
      padding: const EdgeInsets.fromLTRB(11, 8, 12, 9),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: BorderRadius.circular(QuorumRadius.sm),
        border: Border.all(color: c.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 3,
            height: 40,
            margin: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      speaker.roleTitle,
                      style: TextStyle(
                        fontSize: QuorumType.caption,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    Text(
                      '──▶ @$targetLabel',
                      style: TextStyle(
                        fontSize: QuorumType.badge,
                        fontWeight: FontWeight.w600,
                        color: tint,
                      ),
                    ),
                    Text(
                      '· ${AiChanRegistry.moodLabel(mood)}',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: c.textMuted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  excerpt,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: QuorumType.caption,
                    height: 1.45,
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSplitTaskCard(
    BuildContext context,
    QuorumColors c,
    _UnifiedTaskItem task, {
    required bool selected,
  }) {
    final owner = task.owner;
    final profile = owner != null
        ? AiChanRegistry.forMember(owner, team: widget.allTeam)
        : null;
    final stColor = switch (task.status) {
      'done' => c.success,
      'running' => c.accent,
      'failed' => c.danger,
      _ => c.textMuted,
    };
    final stIcon = switch (task.status) {
      'done' => Icons.check_circle_rounded,
      'running' => Icons.bolt_rounded,
      'failed' => Icons.error_outline_rounded,
      _ => Icons.radio_button_unchecked_rounded,
    };

    return QuorumPressable(
      onTap: () {
        if (widget.onSelectTask != null) {
          widget.onSelectTask!(task.id);
        } else if (owner != null) {
          widget.onSelectRole(owner.roleTitle);
        }
      },
      scaleDown: 0.988,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          color: c.bgSurface,
          borderRadius: BorderRadius.circular(QuorumRadius.sm),
          border: Border.all(
            color: selected ? c.accent : c.border,
            width: selected ? 1.4 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(stIcon, size: 13.5, color: stColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    task.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: QuorumType.caption,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                if (profile != null) ...[
                  AiChanAvatar(
                    profile: profile,
                    mood: AiChanRegistry.moodForStance(
                        task.status == 'done' ? 'passed' : task.status),
                    size: 20,
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    owner?.roleTitle ??
                        (task.ownerFallback.isNotEmpty
                            ? task.ownerFallback
                            : '团队协作'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.8,
                      color: c.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  task.meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: kMonoStyle.copyWith(
                    fontSize: 10,
                    color: task.status == 'done' ? c.success : c.textMuted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _UnifiedTaskItem {
  const _UnifiedTaskItem({
    required this.id,
    required this.title,
    required this.owner,
    required this.ownerFallback,
    required this.status,
    required this.meta,
    required this.isModule,
  });

  final String id;
  final String title;
  final WishTeamMember? owner;
  final String ownerFallback;
  final String status; // done | running | failed | pending
  final String meta;
  final bool isModule;
}

/// Clean orthogonal CC-haha Lead/Peer Bus Painter (zero diagonals crossing text!).
class _OrthogonalBusPainter extends CustomPainter {
  const _OrthogonalBusPainter({
    required this.workerCount,
    required this.baseColor,
    required this.activeColor,
    required this.speakerIdx,
    required this.targetIndices,
    required this.phase,
    required this.animate,
  });

  final int workerCount;
  final Color baseColor;
  final Color activeColor;
  final int speakerIdx; // 0 = Leader, 1..N = Workers
  final List<int> targetIndices;
  final double phase;
  final bool animate;

  @override
  void paint(Canvas canvas, Size size) {
    if (workerCount <= 0) return;
    final cols = math.min(workerCount, size.width >= 460 ? 3 : 2);
    final midY = size.height * 0.5;
    final leadX = size.width * 0.5;

    final basePaint = Paint()
      ..color = baseColor.withValues(alpha: 0.72)
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    double workerX(int wi) {
      final col = wi % cols;
      final spacing = 10.0;
      final itemW = (size.width - (cols - 1) * spacing) / cols;
      return col * (itemW + spacing) + itemW / 2;
    }

    // Leader trunk down to bus
    canvas.drawLine(Offset(leadX, 0), Offset(leadX, midY), basePaint);

    // Horizontal bus spanning active columns
    final firstX = workerX(0);
    final lastX = workerX(cols - 1);
    if (cols > 1) {
      canvas.drawLine(Offset(firstX, midY), Offset(lastX, midY), basePaint);
    }

    // Vertical taps down into each worker column
    for (int i = 0; i < cols; i++) {
      final wx = workerX(i);
      canvas.drawLine(Offset(wx, midY), Offset(wx, size.height), basePaint);
    }

    // Active luminous pulse gliding cleanly along the orthogonal bus
    if (speakerIdx >= 0 && targetIndices.isNotEmpty) {
      final activePaint = Paint()
        ..color = activeColor.withValues(alpha: 0.55)
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;

      final fromX = speakerIdx == 0 ? leadX : workerX((speakerIdx - 1) % cols);
      final fromY = speakerIdx == 0 ? 0.0 : size.height;

      for (final ti in targetIndices.take(cols)) {
        final toX = ti == 0 ? leadX : workerX((ti - 1) % cols);
        final toY = ti == 0 ? 0.0 : size.height;
        final path = Path()
          ..moveTo(fromX, fromY)
          ..lineTo(fromX, midY)
          ..lineTo(toX, midY)
          ..lineTo(toX, toY);
        canvas.drawPath(path, activePaint);

        if (animate) {
          for (final metric in path.computeMetrics()) {
            final t = (phase % 1.0) * metric.length;
            final pos = metric.getTangentForOffset(t)?.position;
            if (pos != null) {
              canvas.drawCircle(
                pos,
                4.8,
                Paint()..color = activeColor.withValues(alpha: 0.25),
              );
              canvas.drawCircle(pos, 2.5, Paint()..color = activeColor);
            }
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _OrthogonalBusPainter old) => true;
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/quorum_models.dart';
import '../state/quorum_store.dart';
import '../theme/quorum_theme.dart';
import '../widgets/emil_motion.dart';
import 'settings_screen.dart';

/// Pure, Distraction-Free Quorum Workbench:
/// - New Task Mode: Centered One-Sentence Goal Composer + sleek 1-line active
///   pipeline summary with 1-click links into Settings (Workflow / Team / Engines).
/// - Live Run Mode: Real-time Node Progress Graph + Gate Control + Per-Node Inspector
///   + Deliverables Browser & 1-click Preview Launch + Live Guidance / Next Iteration.
class WorkbenchScreen extends StatefulWidget {
  const WorkbenchScreen({super.key, required this.store});

  final QuorumStore store;

  @override
  State<WorkbenchScreen> createState() => _WorkbenchScreenState();
}

class _WorkbenchScreenState extends State<WorkbenchScreen> {
  final TextEditingController _promptCtrl = TextEditingController();
  final TextEditingController _followCtrl = TextEditingController();
  final TextEditingController _gateNoteCtrl = TextEditingController();
  String _lastDraft = '';
  int _runViewTab = 0; // 0=节点详情, 1=全过程记录, 2=交付文件
  String _selectedRunNodeId = '';
  String _selectedFilePath = '';
  String _selectedFileContent = '';
  bool _loadingFile = false;

  @override
  void dispose() {
    _promptCtrl.dispose();
    _followCtrl.dispose();
    _gateNoteCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    if (s.buildPromptDraft != _lastDraft) {
      _lastDraft = s.buildPromptDraft;
      if (_promptCtrl.text != s.buildPromptDraft) {
        _promptCtrl.text = s.buildPromptDraft;
      }
    }

    final run = s.activeWish;
    if (run == null) {
      return _buildCleanComposerHome(context, s);
    }
    return _buildRunMonitorView(context, s, run);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // MODE A: PURE ONE-SENTENCE WORKBENCH (Zero Config Wall!)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildCleanComposerHome(BuildContext context, QuorumStore s) {
    final c = context.qc;
    final proj = s.activeProject;
    final enabledNodes = s.buildDraftNodes.where((n) => n.enabled).toList();
    final leader = s.buildDraftTeam.where((m) => m.isLeader).firstOrNull ??
        (s.buildDraftTeam.isNotEmpty ? s.buildDraftTeam.first : null);
    final workerCount =
        (s.buildDraftTeam.length - (leader != null ? 1 : 0)).clamp(0, 99);
    final isLeaderAuto = s.buildWorkflowMode == 'leader_auto';

    final String activeFlowKey = isLeaderAuto
        ? '__leader_auto__'
        : (s.activeSavedWorkflow != null
            ? 'saved:${s.activeSavedWorkflow!.id}'
            : 'preset:${s.buildWorkflowPreset}');

    final flowOptions = <QuorumSelectOption<String>>[
      QuorumSelectOption(
        value: '__leader_auto__',
        label: 'Leader 自主规划',
        subtitle: '按成员能力动态划定节点、组织圆桌选型并手写提示词',
        badge: '推荐',
        dotColor: c.brandTeal,
        group: '智能编排',
      ),
      for (final wf in s.savedWishWorkflows)
        QuorumSelectOption(
          value: 'saved:${wf.id}',
          label: wf.name,
          subtitle: wf.description.isNotEmpty
              ? wf.description
              : '${wf.nodes.where((n) => n.enabled).length} 个自定义节点',
          badge: '${wf.nodes.length} 节点',
          dotColor: c.accent,
          group: '我保存的工作流',
        ),
      const QuorumSelectOption(
        value: 'preset:standard',
        label: '标准 5 节点',
        subtitle: '圆桌共议 → 派工 → 并行开发 → 联调 → 检验回环',
        group: '内置固定流程',
      ),
      const QuorumSelectOption(
        value: 'preset:fast',
        label: '极速 3 节点',
        subtitle: '跳过圆桌：Leader 派工 → 并行开发 → 检验回环',
        group: '内置固定流程',
      ),
      const QuorumSelectOption(
        value: 'preset:deep_consensus',
        label: '深度共识 6 节点',
        subtitle: '全员同意圆桌 + 派工确认 + 严格检验 + 终审闸门',
        group: '内置固定流程',
      ),
    ];

    Future<void> doLaunch() async {
      await s.launchBuild(_promptCtrl.text);
    }

    return LayoutBuilder(
      builder: (ctx, box) {
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 28),
          child: ConstrainedBox(
            constraints: BoxConstraints(
                minHeight: (box.maxHeight - 56).clamp(0.0, double.infinity)),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Quiet Header
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 6,
                      children: [
                        Text(
                          '描述你想构建的软件',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                            color: c.textPrimary,
                          ),
                        ),
                        if (proj != null)
                          QuorumPill(
                            label: proj.name,
                            icon: Icons.folder_outlined,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isLeaderAuto
                          ? '一句话说出目标，Leader 将按团队成员能力自动编排流程、组织圆桌、手写提示词并闭环测试交付。'
                          : '输入一句话需求，Leader 将按你选定的工作流节点调度成员、手写提示词并闭环验收交付。',
                      style: TextStyle(fontSize: 12.8, color: c.textSecondary),
                    ),

                    if (s.usableProviders.isEmpty) ...[
                      const SizedBox(height: 14),
                      QuorumPressable(
                        onTap: () => s.openSettings(SettingsTab.cli),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 13, vertical: 10),
                          decoration: BoxDecoration(
                            color: c.warningSoft,
                            borderRadius: BorderRadius.circular(QuorumRadius.sm),
                            border: Border.all(
                                color: c.warning.withValues(alpha: 0.35)),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.warning_amber_rounded,
                                  size: 16, color: c.warning),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '尚未检测到可用的本地 CLI 或模型 API，点击前往设置完成配置。',
                                  style: TextStyle(
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.w500,
                                      color: c.textPrimary),
                                ),
                              ),
                              Text('去设置 →',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: c.warning)),
                            ],
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),

                    // Clean Elevated One-Sentence Composer
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: c.bgSurface,
                        borderRadius: BorderRadius.circular(QuorumRadius.lg),
                        border: Border.all(color: c.borderStrong),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.045),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CallbackShortcuts(
                            bindings: {
                              const SingleActivator(LogicalKeyboardKey.enter,
                                  control: true): doLaunch,
                            },
                            child: TextField(
                              controller: _promptCtrl,
                              minLines: 4,
                              maxLines: 8,
                              onChanged: (v) {
                                s.buildPromptDraft = v;
                                _lastDraft = v;
                              },
                              style: TextStyle(
                                  fontSize: 14,
                                  height: 1.55,
                                  color: c.textPrimary),
                              decoration: InputDecoration.collapsed(
                                hintText:
                                    '例如：做一个支持本地音频播放、实时频谱可视化、歌单管理与快捷键控制的桌面风格音乐播放器...',
                                hintStyle: TextStyle(
                                    fontSize: 13.2, color: c.textMuted),
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Divider(height: 1, color: c.border),
                          const SizedBox(height: 10),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              Wrap(
                                spacing: 7,
                                runSpacing: 6,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  QuorumSelect<String>(
                                    value: s.buildTargetMode,
                                    prefixLabel: '交付',
                                    popoverWidth: 230,
                                    options: const [
                                      QuorumSelectOption(
                                        value: 'new_dir',
                                        label: '新建独立目录',
                                        subtitle: '在当前项目下创建独立子目录',
                                      ),
                                      QuorumSelectOption(
                                        value: 'worktree',
                                        label: 'Git Worktree',
                                        subtitle: '隔离分支开发，不污染主分支',
                                      ),
                                      QuorumSelectOption(
                                        value: 'current_dir',
                                        label: '当前目录',
                                        subtitle: '直接就地修改当前仓库',
                                      ),
                                    ],
                                    onChanged: (v) {
                                      s.buildTargetMode = v;
                                      s.touch();
                                    },
                                  ),
                                  QuorumSelect<String>(
                                    value: activeFlowKey,
                                    prefixLabel: '流程',
                                    popoverWidth: 280,
                                    options: flowOptions,
                                    onChanged: (v) {
                                      if (v == '__leader_auto__') {
                                        s.setBuildWorkflowMode('leader_auto');
                                      } else if (v.startsWith('saved:')) {
                                        final id = v.substring(6);
                                        final match = s.savedWishWorkflows
                                            .where((x) => x.id == id)
                                            .firstOrNull;
                                        if (match != null) {
                                          s.selectSavedWorkflow(match);
                                        }
                                      } else if (v.startsWith('preset:')) {
                                        s.loadWorkflowPreset(v.substring(7));
                                      }
                                    },
                                  ),
                                  Tooltip(
                                    message: s.buildAutopilot
                                        ? '全自动执行：自己派活、自己定目标、自己开发测试，只交付最终成果'
                                        : '圆桌定案或派工完成后暂停，先给你审阅再继续开发',
                                    child: QuorumPressable(
                                      onTap: () {
                                        s.buildAutopilot = !s.buildAutopilot;
                                        s.scheduleSaveProjectConfig();
                                        s.touch();
                                      },
                                      child: Container(
                                        height: 29,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 9),
                                        decoration: BoxDecoration(
                                          color: s.buildAutopilot
                                              ? c.brandTealSoft
                                              : c.bgApp,
                                          borderRadius: BorderRadius.circular(
                                              QuorumRadius.sm),
                                          border: Border.all(
                                            color: s.buildAutopilot
                                                ? c.brandTeal
                                                    .withValues(alpha: 0.35)
                                                : c.border,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              s.buildAutopilot
                                                  ? Icons.bolt_rounded
                                                  : Icons.visibility_outlined,
                                              size: 13.5,
                                              color: s.buildAutopilot
                                                  ? c.brandTeal
                                                  : c.textSecondary,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              s.buildAutopilot
                                                  ? '全自动只交成果'
                                                  : '关键节点给我看',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w500,
                                                color: s.buildAutopilot
                                                    ? c.brandTeal
                                                    : c.textPrimary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('Ctrl + Enter',
                                      style: kMonoStyle.copyWith(
                                          fontSize: 11, color: c.textMuted)),
                                  const SizedBox(width: 10),
                                  QuorumButton(
                                    label: '开始构建',
                                    icon: Icons.play_arrow_rounded,
                                    style: QuorumButtonStyle.primary,
                                    onTap: doLaunch,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // Quiet Read-Only Active Pipeline Summary (1-click jump to Settings!)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
                      decoration: BoxDecoration(
                        color: c.bgSurface,
                        borderRadius: BorderRadius.circular(QuorumRadius.md),
                        border: Border.all(color: c.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 10,
                            runSpacing: 6,
                            children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 5,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Icon(
                                        isLeaderAuto
                                            ? Icons.auto_awesome_outlined
                                            : Icons.account_tree_outlined,
                                        size: 14,
                                        color: c.brandTeal),
                                    Text(
                                        isLeaderAuto
                                            ? 'Leader 自主规划'
                                            : '当前流程 · ${s.activeWorkflowDisplayName}',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: c.textPrimary)),
                                    if (leader != null)
                                      QuorumPill(
                                          label:
                                              'Leader: ${leader.roleTitle} · $workerCount 成员'),
                                  ],
                                ),
                                Wrap(
                                  spacing: 4,
                                  children: [
                                    QuorumButton(
                                      label: isLeaderAuto ? '自建工作流' : '编排工作流',
                                      icon: Icons.tune_rounded,
                                      compact: true,
                                      style: QuorumButtonStyle.ghost,
                                      onTap: () =>
                                          s.openSettings(SettingsTab.workflow),
                                    ),
                                    QuorumButton(
                                      label: '角色配置',
                                      icon: Icons.groups_outlined,
                                      compact: true,
                                      style: QuorumButtonStyle.ghost,
                                      onTap: () =>
                                          s.openSettings(SettingsTab.team),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            if (isLeaderAuto) ...[
                              const SizedBox(height: 8),
                              Text(
                                '启动后将由 Leader 实时评估团队成员能力，自主规划工作流并展示在上方（支持同成员多节点、同节点多人协作、圆桌选型/原型，以及为每个 Worker 编写专属提示词）。',
                                style: TextStyle(
                                    fontSize: 11.4,
                                    height: 1.45,
                                    color: c.textSecondary),
                              ),
                              if (s.buildDraftTeam.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final m in s.buildDraftTeam)
                                      QuorumPill(
                                        label: m.isLeader
                                            ? 'Leader · ${m.roleTitle}'
                                            : m.roleTitle,
                                        bg: m.isLeader
                                            ? c.brandTealSoft
                                            : c.bgApp,
                                        fg: m.isLeader
                                            ? c.brandTeal
                                            : c.textSecondary,
                                      ),
                                  ],
                                ),
                              ],
                            ] else if (enabledNodes.isNotEmpty) ...[
                            const SizedBox(height: 9),
                            Wrap(
                              spacing: 4,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                for (int i = 0;
                                    i < enabledNodes.length;
                                    i++) ...[
                                  QuorumPressable(
                                    onTap: () {
                                      s.selectedDraftNodeId =
                                          enabledNodes[i].id;
                                      s.openSettings(SettingsTab.workflow);
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3.5),
                                      decoration: BoxDecoration(
                                        color: c.bgApp,
                                        borderRadius: BorderRadius.circular(
                                            QuorumRadius.xs),
                                        border: Border.all(color: c.border),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            workflowNodeMeta(
                                                    c, enabledNodes[i].kind)
                                                .icon,
                                            size: 12,
                                            color: workflowNodeMeta(
                                                    c, enabledNodes[i].kind)
                                                .color,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            enabledNodes[i].name,
                                            style: TextStyle(
                                                fontSize: 11.4,
                                                fontWeight: FontWeight.w500,
                                                color: c.textPrimary),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (i < enabledNodes.length - 1)
                                    Icon(Icons.chevron_right_rounded,
                                        size: 14, color: c.textMuted),
                                ],
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // MODE B: LIVE RUN MONITOR (Live Node Graph + Node Details + Deliverables)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildRunMonitorView(
      BuildContext context, QuorumStore s, WishRun run) {
    final c = context.qc;
    final isRunning = run.status == 'running';
    final isWaitingGate = run.status == 'waiting_approval';
    final nodes = run.workflowNodes;

    if (_selectedRunNodeId.isEmpty ||
        !nodes.any((n) => n.id == _selectedRunNodeId)) {
      _selectedRunNodeId = run.activeNodeId.isNotEmpty
          ? run.activeNodeId
          : (nodes.isNotEmpty ? nodes.first.id : '');
    }

    return Column(
      children: [
        // Top Run Header
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(22, 11, 22, 11),
          decoration: BoxDecoration(
            color: c.bgSurface,
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  QuorumStatusDot(
                      color: statusColorFor(run.status, c),
                      pulse: isRunning,
                      size: 8),
                  Text(run.title,
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary)),
                  QuorumPill(
                      label: runStatusLabel(run.status),
                      bg: statusColorFor(run.status, c).withValues(alpha: 0.12),
                      fg: statusColorFor(run.status, c)),
                  QuorumPill(
                    label: run.workflowMode == 'leader_auto'
                        ? (run.workflowName.isNotEmpty
                            ? 'Leader 自主规划 · ${run.workflowName}'
                            : 'Leader 自主规划')
                        : (run.workflowName.isNotEmpty
                            ? run.workflowName
                            : '自定义流程'),
                    bg: run.workflowMode == 'leader_auto'
                        ? c.brandTealSoft
                        : c.bgSubtle,
                    fg: run.workflowMode == 'leader_auto'
                        ? c.brandTeal
                        : c.textSecondary,
                  ),
                  QuorumPill(label: '迭代 #${run.iteration}', mono: true),
                  if (run.worktreeBranch.isNotEmpty)
                    QuorumPill(
                      label: run.worktreeBranch,
                      icon: Icons.call_split_rounded,
                      bg: c.brandTealSoft,
                      fg: c.brandTeal,
                      mono: true,
                    ),
                ],
              ),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (run.previewEntry.isNotEmpty)
                    QuorumButton(
                      label: '运行预览',
                      icon: Icons.open_in_browser_rounded,
                      style: QuorumButtonStyle.teal,
                      compact: true,
                      onTap: () => s.api.launchWish(run.id),
                    ),
                  if (run.projectDir.isNotEmpty)
                    QuorumButton(
                      label: '打开目录',
                      icon: Icons.folder_open_outlined,
                      compact: true,
                      onTap: () => s.api.openFolder(run.projectDir),
                    ),
                  if (isRunning || isWaitingGate)
                    QuorumButton(
                      label: '中止',
                      icon: Icons.stop_rounded,
                      style: QuorumButtonStyle.danger,
                      compact: true,
                      onTap: () => s.api.cancelWish(run.id),
                    )
                  else ...[
                    if (run.status == 'failed' || run.status == 'cancelled')
                      QuorumButton(
                        label: '从断点重试',
                        icon: Icons.replay_rounded,
                        style: QuorumButtonStyle.teal,
                        compact: true,
                        onTap: () => s.retryWishRun(run.id),
                      ),
                    QuorumButton(
                      label: '新建任务',
                      icon: Icons.add_rounded,
                      compact: true,
                      onTap: s.startNewBuild,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),

        // Live Wrapped Workflow Progress Strip (including Leader Phase-0 dynamic planning indicator)
        if (nodes.isEmpty && run.workflowMode == 'leader_auto' && isRunning)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
            decoration: BoxDecoration(
              color: c.bgApp,
              border: Border(bottom: BorderSide(color: c.border)),
            ),
            child: Row(
              children: [
                QuorumStatusDot(color: c.brandTeal, pulse: true, size: 8),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Leader 正在评估团队成员能力并自主编排工作流节点，规划完成后将立即展示在此处...',
                    style: TextStyle(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w500,
                        color: c.textPrimary),
                  ),
                ),
              ],
            ),
          )
        else if (nodes.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(22, 11, 22, 12),
            decoration: BoxDecoration(
              color: c.bgApp,
              border: Border(bottom: BorderSide(color: c.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (run.workflowRationale.isNotEmpty) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.auto_awesome_outlined,
                          size: 13.5, color: c.brandTeal),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Leader 流程编排依据：${run.workflowRationale}',
                          style: TextStyle(
                              fontSize: 11.6,
                              height: 1.4,
                              color: c.textSecondary),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                ],
                Wrap(
                  spacing: 0,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.start,
                  children: [
                    for (int i = 0; i < nodes.length; i++)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildLiveNodeCard(
                            c,
                            run,
                            nodes[i],
                            index: i,
                            selected: _selectedRunNodeId == nodes[i].id,
                          ),
                          if (i < nodes.length - 1) _buildFlowArrow(c),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),

        // Waiting Gate Banner
        if (isWaitingGate) _buildGateActionBanner(c, s, run),

        // Error Banner
        if (run.error.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
            color: c.dangerSoft,
            child: Text(
              '执行异常：${run.error}',
              style: TextStyle(fontSize: 12.2, color: c.danger),
            ),
          ),

        // Detail Tab Switcher
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(22, 9, 22, 9),
          decoration: BoxDecoration(
            color: c.bgSurface,
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 6,
            children: [
              QuorumSegmentedControl<int>(
                value: _runViewTab,
                compact: true,
                items: [
                  const (value: 0, label: '节点详情'),
                  (value: 1, label: '全过程记录 (${run.messages.length})'),
                  (value: 2, label: '交付文件 (${run.deliverableFiles.length})'),
                ],
                onChanged: (v) => setState(() => _runViewTab = v),
              ),
              if (run.projectDir.isNotEmpty)
                Text(
                  run.projectDir,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: kMonoStyle.copyWith(fontSize: 11, color: c.textMuted),
                ),
            ],
          ),
        ),

        // Main Detail Area
        Expanded(
          child: switch (_runViewTab) {
            0 => _buildNodeDetailPane(context, c, s, run),
            1 => _buildTimelinePane(context, c, run.messages),
            _ => _buildDeliverablesPane(context, c, s, run),
          },
        ),

        // Bottom Live Guidance / Next-Iteration Composer
        _buildBottomFollowBar(c, s, run),
      ],
    );
  }

  Widget _buildFlowArrow(QuorumColors c) {
    return Padding(
      padding: const EdgeInsets.only(top: 34, left: 4, right: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 12, height: 1.5, color: c.borderFocus),
          Icon(Icons.chevron_right_rounded, size: 16, color: c.textMuted),
        ],
      ),
    );
  }

  Widget _buildLiveNodeCard(
    QuorumColors c,
    WishRun run,
    WishWorkflowNode node, {
    required int index,
    required bool selected,
  }) {
    final nr = run.nodeRuns.where((r) => r.nodeId == node.id).firstOrNull;
    final st = nr?.status ?? (node.enabled ? 'pending' : 'skipped');
    final isRunning = st == 'running';
    final stColor = switch (st) {
      'passed' => c.success,
      'running' => c.brandTeal,
      'waiting_gate' => c.warning,
      'looping' => c.warning,
      'failed' => c.danger,
      _ => c.textMuted,
    };
    final stText = switch (st) {
      'passed' => nr?.score != null ? '通过 · ${nr!.score}分' : '已通过',
      'running' => '执行中...',
      'waiting_gate' => '待确认',
      'looping' => '回环修复 #${nr?.attempts ?? 1}',
      'failed' => nr?.score != null ? '未过 · ${nr!.score}分' : '未通过',
      'skipped' => '已跳过',
      _ => '待执行',
    };

    return QuorumPressable(
      onTap: () => setState(() {
        _selectedRunNodeId = node.id;
        _runViewTab = 0;
      }),
      scaleDown: 0.985,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedContainer(
            duration: QuorumMotion.fast,
            width: 162,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.bgSurface,
              borderRadius: BorderRadius.circular(QuorumRadius.sm),
              border: Border.all(
                color: selected
                    ? c.inkBtn
                    : (isRunning ? c.brandTeal : c.borderStrong),
                width: (selected || isRunning) ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    QuorumStatusDot(
                        color: stColor, pulse: isRunning, size: 7),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        stText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.8,
                          fontWeight: FontWeight.w600,
                          color: stColor,
                        ),
                      ),
                    ),
                    if ((nr?.elapsedMs ?? 0) > 0)
                      Text(
                        '${(nr!.elapsedMs / 1000).toStringAsFixed(1)}s',
                        style: kMonoStyle.copyWith(
                            fontSize: 10, color: c.textMuted),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  '0${index + 1} ${node.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary),
                ),
                const SizedBox(height: 3),
                Text(
                  (nr?.verdict.isNotEmpty == true)
                      ? nr!.verdict
                      : describeWorkflowNodeActors(node, run.team),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.8, color: c.textSecondary),
                ),
              ],
            ),
          ),
          if (nr?.routedTo.isNotEmpty == true) ...[
            const SizedBox(height: 4),
            Container(
              width: 162,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: c.warningSoft,
                borderRadius: BorderRadius.circular(QuorumRadius.xs),
              ),
              child: Text(
                '↺ ${nr!.routedTo}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10.2, color: c.warning),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGateActionBanner(
      QuorumColors c, QuorumStore s, WishRun run) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 10),
      decoration: BoxDecoration(
        color: c.warningSoft,
        border: Border(
            bottom: BorderSide(color: c.warning.withValues(alpha: 0.35))),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.pause_circle_outline_rounded,
                  size: 16, color: c.warning),
              const SizedBox(width: 7),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Text(
                  run.waitingGateReason.isNotEmpty
                      ? run.waitingGateReason
                      : '当前节点等待人工确认放行，下方可改派模块负责人。',
                  style: TextStyle(
                      fontSize: 12.2,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                height: 28,
                child: TextField(
                  controller: _gateNoteCtrl,
                  style: TextStyle(fontSize: 12, color: c.textPrimary),
                  decoration: _compactInputDec(c, '附带放行或打回意见（可选）...'),
                ),
              ),
              QuorumButton(
                label: '通过放行',
                icon: Icons.check_rounded,
                style: QuorumButtonStyle.primary,
                compact: true,
                onTap: () async {
                  await s.api.approveWish(
                      run.id, 'approve', _gateNoteCtrl.text.trim());
                  _gateNoteCtrl.clear();
                },
              ),
              QuorumButton(
                label: '打回重做',
                icon: Icons.replay_rounded,
                compact: true,
                onTap: () async {
                  await s.api.approveWish(
                      run.id, 'rework', _gateNoteCtrl.text.trim());
                  _gateNoteCtrl.clear();
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildNodeDetailPane(
      BuildContext context, QuorumColors c, QuorumStore s, WishRun run) {
    final node = run.workflowNodes
            .where((n) => n.id == _selectedRunNodeId)
            .firstOrNull ??
        (run.workflowNodes.isNotEmpty ? run.workflowNodes.first : null);
    if (node == null) {
      return _buildTimelinePane(context, c, run.messages);
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (node.kind == 'roundtable') ...[
                _sectionHeading(c, '${node.name} · 多 AI 圆桌讨论与技术/原型定案'),
                if (node.assignReason.isNotEmpty ||
                    node.workerPrompt.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _buildNodeBriefBox(
                    c,
                    title: 'Leader 圆桌议题指示',
                    reason: node.assignReason,
                    prompt: node.workerPrompt,
                  ),
                ],
                const SizedBox(height: 10),
                ..._filterMessages(run.messages, 'roundtable')
                    .map((m) => _buildMessageCard(context, c, m)),
                if (_filterMessages(run.messages, 'roundtable').isEmpty)
                  _emptyHint(c, '等待圆桌节点执行...'),
              ] else if (node.kind == 'leader_plan') ...[
                if (run.blueprint != null) ...[
                  _buildBlueprintCard(c, run.blueprint!),
                  const SizedBox(height: 12),
                ],
                _sectionHeading(c, '任务派工单与专属提示词（${run.modules.length} 个模块）'),
                const SizedBox(height: 10),
                if (run.modules.isEmpty)
                  _emptyHint(c, '等待 Leader 整理共识、拆解蓝图并为各 Worker 编写专属提示词...')
                else
                  for (final mod in run.modules)
                    _buildModuleCard(context, c, s, run, mod),
              ] else if (node.kind == 'parallel_dev') ...[
                _sectionHeading(c, '并行开发模块进度（${run.modules.length}）'),
                const SizedBox(height: 10),
                if (run.modules.isEmpty)
                  _emptyHint(c, '等待并行开发节点执行...')
                else
                  for (final mod in run.modules)
                    _buildModuleCard(context, c, s, run, mod),
              ] else if (node.kind == 'agent_step') ...[
                _sectionHeading(
                  c,
                  '${node.name} · ${node.participantRoles.length > 1 ? '多人协作执行记录' : '专员执行记录'}',
                ),
                if (node.assignReason.isNotEmpty ||
                    node.workerPrompt.isNotEmpty ||
                    node.participantRoles.length > 1) ...[
                  const SizedBox(height: 8),
                  _buildNodeBriefBox(
                    c,
                    title: 'Leader 派工与提示词',
                    reason: node.assignReason,
                    prompt: node.workerPrompt,
                    collaborators: node.participantRoles
                        .map((rk) => run.team
                                .where((m) => m.roleKey == rk)
                                .firstOrNull
                                ?.roleTitle ??
                            rk)
                        .toList(),
                  ),
                ],
                const SizedBox(height: 10),
                ..._filterMessages(run.messages, 'integrating')
                    .map((m) => _buildMessageCard(context, c, m)),
                if (_filterMessages(run.messages, 'integrating').isEmpty)
                  _emptyHint(c, '等待专员节点执行...'),
              ] else if (node.kind == 'verify_gate') ...[
                _sectionHeading(
                    c, '${node.name} · 质量检验与打回闭环（${run.qaRounds.length} 轮）'),
                const SizedBox(height: 10),
                if (run.qaRounds.isEmpty)
                  _emptyHint(c, '等待质量检验节点执行...')
                else
                  for (final qa in run.qaRounds) _buildQaRoundCard(c, qa),
              ] else ...[
                _sectionHeading(c, '${node.name} · 人工审阅闸门'),
                const SizedBox(height: 10),
                _emptyHint(
                    c,
                    node.instruction.isNotEmpty
                        ? node.instruction
                        : '该节点用于人工审阅产出并决定放行或打回。'),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBlueprintCard(QuorumColors c, WishBlueprintInfo bp) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: BorderRadius.circular(QuorumRadius.md),
        border: Border.all(color: c.borderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(bp.projectName.isNotEmpty ? bp.projectName : '架构蓝图',
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary)),
              if (bp.techStack.isNotEmpty) QuorumPill(label: bp.techStack),
              if (bp.entryFile.isNotEmpty)
                QuorumPill(label: '入口: ${bp.entryFile}', mono: true),
            ],
          ),
          if (bp.summary.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(bp.summary,
                style: TextStyle(fontSize: 12.2, color: c.textSecondary)),
          ],
          if (bp.architectureNotes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('契约约定：${bp.architectureNotes}',
                style: TextStyle(fontSize: 11.6, color: c.textMuted)),
          ],
        ],
      ),
    );
  }

  Widget _buildModuleCard(
    BuildContext context,
    QuorumColors c,
    QuorumStore s,
    WishRun run,
    WishModule mod,
  ) {
    final canReassign =
        run.status == 'waiting_approval' || mod.status == 'pending';
    final roleOpts = run.team
        .map((m) => QuorumSelectOption(value: m.roleKey, label: m.roleTitle))
        .toList();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: BorderRadius.circular(QuorumRadius.md),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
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
                    color: statusColorFor(mod.status, c),
                    pulse: mod.status == 'running',
                    size: 7,
                  ),
                  Text(mod.title,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary)),
                  QuorumPill(label: mod.id, mono: true),
                  if (mod.assignedName.isNotEmpty)
                    QuorumPill(label: mod.assignedName, mono: true),
                ],
              ),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (canReassign && roleOpts.isNotEmpty)
                    QuorumSelect<String>(
                      value: roleOpts.any((o) => o.value == mod.ownerRole)
                          ? mod.ownerRole
                          : roleOpts.first.value,
                      prefixLabel: '派给',
                      width: 148,
                      popoverWidth: 180,
                      options: roleOpts,
                      onChanged: (nextRole) async {
                        try {
                          final up = await s.api
                              .reassignWishModule(run.id, mod.id, nextRole);
                          final idx = s.wishes.indexWhere((w) => w.id == up.id);
                          if (idx >= 0) s.wishes[idx] = up;
                          s.showToast(
                              '已改派模块', '${mod.title} → $nextRole', 'success');
                          s.touch();
                        } catch (e) {
                          s.showToast('改派失败', e.toString(), 'error');
                        }
                      },
                    ),
                  if (canReassign)
                    QuorumButton(
                      label: '编辑提示词',
                      icon: Icons.edit_note_rounded,
                      compact: true,
                      style: QuorumButtonStyle.ghost,
                      onTap: () =>
                          _openEditWorkerPromptDialog(context, s, run, mod),
                    ),
                  if (mod.dispatchedPrompt.isNotEmpty)
                    QuorumButton(
                      label: '指令透视',
                      icon: Icons.visibility_outlined,
                      compact: true,
                      style: QuorumButtonStyle.ghost,
                      onTap: () => _openPromptInspectDialog(
                          context, mod.title, mod.dispatchedPrompt),
                    ),
                ],
              ),
            ],
          ),
          if (mod.assignReason.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Leader 派工依据：${mod.assignReason}',
                style: TextStyle(fontSize: 11.6, color: c.brandTeal)),
          ],
          if (mod.workerPrompt.isNotEmpty) ...[
            const SizedBox(height: 7),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
              decoration: BoxDecoration(
                color: c.bgApp,
                borderRadius: BorderRadius.circular(QuorumRadius.xs),
                border: Border.all(color: c.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Leader 编写的 Worker 专属提示词',
                    style: TextStyle(
                        fontSize: 10.6,
                        fontWeight: FontWeight.w600,
                        color: c.textMuted),
                  ),
                  const SizedBox(height: 3),
                  SelectableText(
                    mod.workerPrompt,
                    style: TextStyle(
                        fontSize: 11.8, height: 1.45, color: c.textPrimary),
                  ),
                ],
              ),
            ),
          ],
          if (mod.writtenFiles.isNotEmpty || mod.targetFiles.isNotEmpty) ...[
            const SizedBox(height: 7),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                for (final f in (mod.writtenFiles.isNotEmpty
                    ? mod.writtenFiles
                    : mod.targetFiles))
                  QuorumPill(
                    label: f,
                    mono: true,
                    bg: mod.writtenFiles.contains(f)
                        ? c.successSoft
                        : c.bgSubtle,
                    fg: mod.writtenFiles.contains(f)
                        ? c.success
                        : c.textSecondary,
                  ),
              ],
            ),
          ],
          if (mod.error.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('报错：${mod.error}',
                style: TextStyle(fontSize: 11.8, color: c.danger)),
          ],
        ],
      ),
    );
  }

  Widget _buildQaRoundCard(QuorumColors c, WishQaRound qa) {
    final ok = qa.passed;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: BorderRadius.circular(QuorumRadius.md),
        border: Border.all(
            color: ok
                ? c.success.withValues(alpha: 0.35)
                : c.warning.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  QuorumPill(
                    label: ok ? '第 ${qa.round} 轮通过' : '第 ${qa.round} 轮未通过',
                    bg: ok ? c.successSoft : c.warningSoft,
                    fg: ok ? c.success : c.warning,
                  ),
                  Text('${qa.score} 分',
                      style: kMonoStyle.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: ok ? c.success : c.warning)),
                  if (qa.summary.isNotEmpty)
                    Text(qa.summary,
                        style:
                            TextStyle(fontSize: 12.2, color: c.textPrimary)),
                ],
              ),
              if (qa.buildExitCode != null)
                QuorumPill(
                  label: '命令 exit=${qa.buildExitCode}',
                  mono: true,
                  bg: qa.buildExitCode == 0 ? c.successSoft : c.dangerSoft,
                  fg: qa.buildExitCode == 0 ? c.success : c.danger,
                ),
            ],
          ),
          if (qa.issues.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final iss in qa.issues)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '• [${iss.severity}] ${iss.file.isNotEmpty ? '${iss.file}: ' : ''}${iss.description}${iss.fixHint.isNotEmpty ? '（建议：${iss.fixHint}）' : ''}',
                  style: TextStyle(fontSize: 11.8, color: c.textSecondary),
                ),
              ),
          ],
          if (qa.fixSummary.isNotEmpty) ...[
            const SizedBox(height: 7),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: c.bgSubtle,
                borderRadius: BorderRadius.circular(QuorumRadius.xs),
              ),
              child: Text('回环处理：${qa.fixSummary}',
                  style: TextStyle(fontSize: 11.6, color: c.textPrimary)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTimelinePane(
      BuildContext context, QuorumColors c, List<WishMessage> msgs) {
    if (msgs.isEmpty) {
      return Center(child: _emptyHint(c, '暂无执行记录'));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
      itemCount: msgs.length,
      itemBuilder: (ctx, i) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: _buildMessageCard(context, c, msgs[i]),
        ),
      ),
    );
  }

  Widget _buildMessageCard(
      BuildContext context, QuorumColors c, WishMessage m) {
    final isAgree = m.content.trim().startsWith('[AGREE]') ||
        m.content.trim().startsWith('同意');
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: BorderRadius.circular(QuorumRadius.md),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Wrap(
                spacing: 7,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(m.roleTitle,
                      style: TextStyle(
                          fontSize: 12.6,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary)),
                  if (m.personaName.isNotEmpty)
                    QuorumPill(label: m.personaName, mono: true),
                  if (m.replyTo.isNotEmpty)
                    QuorumPill(
                        label: '回应 ${m.replyTo}',
                        bg: c.bgSubtle,
                        fg: c.textSecondary),
                  if (isAgree)
                    QuorumPill(
                        label: '同意', bg: c.successSoft, fg: c.success),
                ],
              ),
              if (m.dispatchedPrompt.isNotEmpty)
                QuorumButton(
                  label: '指令透视',
                  icon: Icons.visibility_outlined,
                  compact: true,
                  style: QuorumButtonStyle.ghost,
                  onTap: () => _openPromptInspectDialog(
                      context, '${m.roleTitle} 实际输入', m.dispatchedPrompt),
                ),
            ],
          ),
          const SizedBox(height: 7),
          SelectableText(
            m.content.isEmpty ? '思考输出中...' : m.content,
            style: TextStyle(
                fontSize: 12.5, height: 1.55, color: c.textPrimary),
          ),
        ],
      ),
    );
  }

  Widget _buildDeliverablesPane(
      BuildContext context, QuorumColors c, QuorumStore s, WishRun run) {
    final files = run.deliverableFiles;
    if (files.isEmpty) {
      return Center(child: _emptyHint(c, '尚未生成落盘文件'));
    }

    return Padding(
      padding: const EdgeInsets.all(18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 260,
            child: Container(
              decoration: BoxDecoration(
                color: c.bgSurface,
                borderRadius: BorderRadius.circular(QuorumRadius.md),
                border: Border.all(color: c.border),
              ),
              child: ListView.separated(
                padding: const EdgeInsets.all(6),
                itemCount: files.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: c.border),
                itemBuilder: (_, i) {
                  final f = files[i];
                  final sel = _selectedFilePath == f.relPath;
                  return QuorumPressable(
                    onTap: () async {
                      setState(() {
                        _selectedFilePath = f.relPath;
                        _loadingFile = true;
                      });
                      try {
                        final txt = await s.api.readWishFile(run.id, f.relPath);
                        if (mounted) {
                          setState(() {
                            _selectedFileContent = txt;
                            _loadingFile = false;
                          });
                        }
                      } catch (e) {
                        if (mounted) {
                          setState(() {
                            _selectedFileContent = '读取失败: $e';
                            _loadingFile = false;
                          });
                        }
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 7),
                      decoration: BoxDecoration(
                        color: sel ? c.bgSubtle : Colors.transparent,
                        borderRadius: BorderRadius.circular(QuorumRadius.xs),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              f.relPath,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: kMonoStyle.copyWith(
                                fontSize: 11.5,
                                fontWeight:
                                    sel ? FontWeight.w600 : FontWeight.w400,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text('${(f.bytes / 1024).toStringAsFixed(1)}K',
                              style: kMonoStyle.copyWith(
                                  fontSize: 10.5, color: c.textMuted)),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              height: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: c.bgSurface,
                borderRadius: BorderRadius.circular(QuorumRadius.md),
                border: Border.all(color: c.border),
              ),
              child: _selectedFilePath.isEmpty
                  ? Center(child: _emptyHint(c, '点击左侧文件查看真实生成代码'))
                  : _loadingFile
                      ? const Center(child: CircularProgressIndicator())
                      : SingleChildScrollView(
                          child: SelectableText(
                            _selectedFileContent,
                            style: kMonoStyle.copyWith(
                              fontSize: 11.8,
                              height: 1.5,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomFollowBar(
      QuorumColors c, QuorumStore s, WishRun run) {
    final isRunning =
        run.status == 'running' || run.status == 'waiting_approval';
    Future<void> submit() async {
      final text = _followCtrl.text.trim();
      if (text.isEmpty) return;
      _followCtrl.clear();
      try {
        if (isRunning) {
          await s.api.addWishBossNote(run.id, text);
          s.showToast('已发送实时指导', '', 'success');
        } else {
          await s.api.iterateWish(run.id, text);
          s.showToast('已启动下一轮工作流迭代', '', 'success');
        }
      } catch (e) {
        s.showToast('提交失败', e.toString(), 'error');
      }
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 12),
      decoration: BoxDecoration(
        color: c.bgSurface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 34,
              child: TextField(
                controller: _followCtrl,
                onSubmitted: (_) => submit(),
                style: TextStyle(fontSize: 12.5, color: c.textPrimary),
                decoration: _compactInputDec(
                  c,
                  isRunning
                      ? '工作流运行中：输入实时指导意见，后续节点立即生效...'
                      : '输入下一轮增量需求或修改要求，按当前工作流继续迭代...',
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          QuorumButton(
            label: isRunning ? '插话指导' : '继续迭代',
            icon: isRunning ? Icons.send_rounded : Icons.replay_rounded,
            style: QuorumButtonStyle.primary,
            compact: true,
            onTap: submit,
          ),
        ],
      ),
    );
  }

  Widget _buildNodeBriefBox(
    QuorumColors c, {
    required String title,
    String reason = '',
    String prompt = '',
    List<String> collaborators = const [],
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: BorderRadius.circular(QuorumRadius.sm),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary)),
              for (final name in collaborators)
                QuorumPill(
                  label: name,
                  bg: c.brandTealSoft,
                  fg: c.brandTeal,
                ),
            ],
          ),
          if (reason.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text('分工依据：$reason',
                style: TextStyle(fontSize: 11.5, color: c.brandTeal)),
          ],
          if (prompt.isNotEmpty) ...[
            const SizedBox(height: 5),
            SelectableText(
              prompt,
              style: TextStyle(
                  fontSize: 12, height: 1.48, color: c.textPrimary),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _openEditWorkerPromptDialog(
    BuildContext context,
    QuorumStore s,
    WishRun run,
    WishModule mod,
  ) async {
    final ctrl = TextEditingController(text: mod.workerPrompt);
    await showQuorumDialog<void>(
      context: context,
      builder: (ctx) {
        final c = ctx.qc;
        return Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 620,
              margin: const EdgeInsets.all(24),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: c.bgSurface,
                borderRadius: BorderRadius.circular(QuorumRadius.lg),
                border: Border.all(color: c.borderStrong),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('编辑模块提示词 · ${mod.title}',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary)),
                  const SizedBox(height: 4),
                  Text('保存后该模块派发执行时将直接下发此专属提示词。',
                      style: TextStyle(fontSize: 11.8, color: c.textSecondary)),
                  const SizedBox(height: 10),
                  TextField(
                    controller: ctrl,
                    minLines: 6,
                    maxLines: 12,
                    style: TextStyle(
                        fontSize: 12.5, height: 1.5, color: c.textPrimary),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: c.bgApp,
                      contentPadding: const EdgeInsets.all(11),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(QuorumRadius.sm),
                        borderSide: BorderSide(color: c.borderStrong),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      QuorumButton(
                        label: '取消',
                        compact: true,
                        onTap: () => Navigator.of(ctx).pop(),
                      ),
                      const SizedBox(width: 8),
                      QuorumButton(
                        label: '保存提示词',
                        icon: Icons.check_rounded,
                        style: QuorumButtonStyle.primary,
                        compact: true,
                        onTap: () async {
                          try {
                            final up = await s.api.updateWishModulePrompt(
                                run.id, mod.id, ctrl.text.trim());
                            final idx =
                                s.wishes.indexWhere((w) => w.id == up.id);
                            if (idx >= 0) s.wishes[idx] = up;
                            s.touch();
                            s.showToast('已更新模块提示词', mod.title, 'success');
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          } catch (e) {
                            s.showToast('更新失败', e.toString(), 'error');
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    ctrl.dispose();
  }

  Future<void> _openPromptInspectDialog(
      BuildContext context, String title, String content) async {
    await showQuorumDialog<void>(
      context: context,
      builder: (ctx) {
        final c = ctx.qc;
        return Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 680,
              constraints: const BoxConstraints(maxHeight: 540),
              margin: const EdgeInsets.all(24),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: c.bgSurface,
                borderRadius: BorderRadius.circular(QuorumRadius.lg),
                border: Border.all(color: c.borderStrong),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text('指令透视 · $title',
                            style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: c.textPrimary)),
                      ),
                      QuorumButton(
                        label: '复制',
                        compact: true,
                        onTap: () =>
                            Clipboard.setData(ClipboardData(text: content)),
                      ),
                      const SizedBox(width: 6),
                      QuorumButton(
                          label: '关闭',
                          compact: true,
                          onTap: () => Navigator.of(ctx).pop()),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: c.bgApp,
                        borderRadius: BorderRadius.circular(QuorumRadius.sm),
                        border: Border.all(color: c.border),
                      ),
                      child: SingleChildScrollView(
                        child: SelectableText(
                          content,
                          style: kMonoStyle.copyWith(
                              fontSize: 11.5,
                              height: 1.5,
                              color: c.textPrimary),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  List<WishMessage> _filterMessages(List<WishMessage> all, String phase) =>
      all.where((m) => m.phase == phase).toList();

  Widget _sectionHeading(QuorumColors c, String text) => Text(
        text,
        style: TextStyle(
            fontSize: 13.5, fontWeight: FontWeight.w600, color: c.textPrimary),
      );

  Widget _emptyHint(QuorumColors c, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 22),
        child: Text(text, style: TextStyle(fontSize: 12.5, color: c.textMuted)),
      );

  InputDecoration _compactInputDec(QuorumColors c, String hint) =>
      InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(fontSize: 11.5, color: c.textMuted),
        contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 0),
        filled: true,
        fillColor: c.bgApp,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QuorumRadius.xs),
          borderSide: BorderSide(color: c.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QuorumRadius.xs),
          borderSide: BorderSide(color: c.border),
        ),
      );
}

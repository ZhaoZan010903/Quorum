import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/quorum_models.dart';
import '../state/quorum_store.dart';
import '../theme/quorum_theme.dart';
import '../widgets/ai_chan_registry.dart';
import '../widgets/ai_chan_theater.dart';
import '../widgets/emil_motion.dart';
import '../widgets/flowchart_canvas.dart';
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
  final FocusNode _promptFocus = FocusNode();
  bool _promptFocused = false;
  String _lastDraft = '';
  int _runViewTab = 0; // 0=节点详情, 1=思维链, 2=全过程记录, 3=交付文件
  String _selectedRunNodeId = '';
  String _stageFilterRole = '';
  String _selectedTaskId = '';
  String _focusedRoundtableMsgId = '';
  String _feedCategory = 'all'; // all | green | debate | consensus
  bool _expandDagGraph = false;
  final Set<String> _expandedMsgIds = {};
  String _selectedFilePath = '';
  String _selectedFileContent = '';
  bool _loadingFile = false;

  @override
  void initState() {
    super.initState();
    _promptFocus.addListener(() {
      if (mounted && _promptFocused != _promptFocus.hasFocus) {
        setState(() => _promptFocused = _promptFocus.hasFocus);
      }
    });
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    _followCtrl.dispose();
    _gateNoteCtrl.dispose();
    _promptFocus.dispose();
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
        value: 'preset:parallel_fullstack',
        label: '前后端并行流程图',
        subtitle: '圆桌定案 → 前端 ∥ 后端同步并行 → 汇合联调 → QA回环',
        badge: '并行DAG',
        group: '内置流程图模板',
      ),
      const QuorumSelectOption(
        value: 'preset:standard',
        label: '标准 5 节点',
        subtitle: '圆桌共议 → 派工 → 并行开发 → 联调 → 检验回环',
        group: '内置流程图模板',
      ),
      const QuorumSelectOption(
        value: 'preset:fast',
        label: '极速 3 节点',
        subtitle: '跳过圆桌：Leader 派工 → 并行开发 → 检验回环',
        group: '内置流程图模板',
      ),
      const QuorumSelectOption(
        value: 'preset:deep_consensus',
        label: '深度共识 6 节点',
        subtitle: '全员同意圆桌 + 派工确认 + 严格检验 + 终审闸门',
        group: '内置流程图模板',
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
                constraints: const BoxConstraints(maxWidth: 820),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Orca-Calm Welcome Header + CC-haha Live AI-Chan Cast Dock ──
                    QuorumEntrance(
                      offsetY: 10,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: c.bgSurface,
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(color: c.borderStrong),
                                ),
                                alignment: Alignment.center,
                                child: const QuorumLogoMark(size: 26),
                              ),
                              const SizedBox(width: 13),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 5,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          '描述你想构建的软件',
                                          style: TextStyle(
                                            fontSize: QuorumType.display,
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
                                        QuorumPill(
                                          label:
                                              '${s.buildDraftTeam.length} 位 AI 成员就绪',
                                          dotColor: c.success,
                                          bg: c.successSoft,
                                          fg: c.success,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      isLeaderAuto
                                          ? '多角色并发圆桌讨论 → 亮绿灯达成共识 → Leader 终局拍板锁定契约 → 并行开发与自动质检交付。'
                                          : '按你编排的 DAG 流程图执行：支持前后端同步并行、多轮绿灯共识、Leader 补写提示词与自动回环。',
                                      style: TextStyle(
                                        fontSize: QuorumType.caption,
                                        height: 1.48,
                                        color: c.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (s.aiChanTheaterMode &&
                              s.buildDraftTeam.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            _buildHomeCastDock(context, c, s),
                          ],
                        ],
                      ),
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

                    const SizedBox(height: 14),

                    // ── Ant Design X Sender (Express Phase: Header / Body / Footer Slots) ──
                    QuorumEntrance(
                      delayMs: 45,
                      offsetY: 8,
                      child: AnimatedContainer(
                        duration: QuorumMotion.fast,
                        curve: QuorumMotion.easeOut,
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                        decoration: BoxDecoration(
                          color: c.bgSurface,
                          borderRadius: BorderRadius.circular(QuorumRadius.lg),
                          border: Border.all(
                            color: _promptFocused ? c.accent : c.borderStrong,
                            width: _promptFocused ? 1.5 : 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: (_promptFocused ? c.accent : Colors.black)
                                  .withValues(
                                      alpha: _promptFocused ? 0.11 : 0.045),
                              blurRadius: _promptFocused ? 22 : 18,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Sender Header Slot: Active Team Avatars + 1-click Studio Shortcuts
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                  for (final m in s.buildDraftTeam.take(5))
                                    Tooltip(
                                      message:
                                          '${m.roleTitle} · ${AiChanRegistry.forMember(m, team: s.buildDraftTeam).name} (${m.providerId}${m.model.isNotEmpty ? ' / ${m.model}' : ''})',
                                      child: s.aiChanTheaterMode
                                          ? AiChanAvatar(
                                              profile: AiChanRegistry.forMember(
                                                  m,
                                                  team: s.buildDraftTeam),
                                              mood: AiChanMood.calm,
                                              size: 28,
                                              highlighted: m.isLeader,
                                            )
                                          : QuorumRoleAvatar(
                                              roleTitle: m.roleTitle,
                                              isLeader: m.isLeader,
                                              size: 26,
                                            ),
                                    ),
                                    if (leader != null)
                                      Text(
                                        '${leader.roleTitle} 领衔 · $workerCount 成员',
                                        style: TextStyle(
                                          fontSize: 11.6,
                                          fontWeight: FontWeight.w500,
                                          color: c.textSecondary,
                                        ),
                                      ),
                                  ],
                                ),
                                Wrap(
                                  spacing: 4,
                                  children: [
                                    QuorumButton(
                                      label: isLeaderAuto ? '自建工作流' : '编排工作流',
                                      icon: Icons.account_tree_outlined,
                                      compact: true,
                                      style: QuorumButtonStyle.ghost,
                                      onTap: s.openWorkflow,
                                    ),
                                    QuorumButton(
                                      label: '角色配置',
                                      icon: Icons.groups_outlined,
                                      compact: true,
                                      style: QuorumButtonStyle.ghost,
                                      onTap: s.openTeam,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Divider(height: 1, color: c.border),
                            const SizedBox(height: 10),
                            CallbackShortcuts(
                              bindings: {
                                const SingleActivator(LogicalKeyboardKey.enter,
                                    control: true): doLaunch,
                              },
                              child: TextField(
                                controller: _promptCtrl,
                                focusNode: _promptFocus,
                                minLines: 4,
                                maxLines: 8,
                                onChanged: (v) {
                                  s.buildPromptDraft = v;
                                  _lastDraft = v;
                                },
                                style: TextStyle(
                                    fontSize: 14,
                                    height: 1.58,
                                    color: c.textPrimary),
                                decoration: InputDecoration.collapsed(
                                  hintText:
                                      '描述你想打造的软件目标，例如：做一个支持本地音频播放、实时频谱可视化、歌单管理与快捷键控制的桌面风格音乐播放器...',
                                  hintStyle: TextStyle(
                                      fontSize: 13.2, color: c.textMuted),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Divider(height: 1, color: c.border),
                            const SizedBox(height: 10),
                            // Sender Footer Slot: Mode / Team / Flow Controls + Primary Launch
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
                                    if (s.savedTeams.isNotEmpty)
                                      QuorumSelect<String>(
                                        value: s.savedTeams.any(
                                                (t) => t.id == s.activeTeamId)
                                            ? s.activeTeamId
                                            : s.savedTeams.first.id,
                                        prefixLabel: '团队',
                                        popoverWidth: 260,
                                        options: [
                                          for (final t in s.savedTeams)
                                            QuorumSelectOption(
                                              value: t.id,
                                              label: t.name,
                                              subtitle: t.description.isNotEmpty
                                                  ? t.description
                                                  : (t.leader != null
                                                      ? 'Leader: ${t.leader!.roleTitle}'
                                                      : '${t.members.length} 名成员'),
                                              badge: '${t.members.length}人',
                                              dotColor: c.brandTeal,
                                              group: '独立团队库',
                                            ),
                                        ],
                                        onChanged: (tid) {
                                          final match = s.savedTeams
                                              .where((x) => x.id == tid)
                                              .firstOrNull;
                                          if (match != null) {
                                            s.selectSavedTeam(match);
                                          }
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
                                    Text('Ctrl+Enter',
                                        style: kMonoStyle.copyWith(
                                            fontSize: 10.8,
                                            color: c.textMuted)),
                                    const SizedBox(width: 8),
                                    QuorumButton(
                                      label: '开始构建',
                                      icon: Icons.arrow_upward_rounded,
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
                    ),

                    const SizedBox(height: 16),

                    // ── Ant Design X Prompts Starter Cards (1-click Inspiration) ──
                    QuorumEntrance(
                      delayMs: 85,
                      offsetY: 6,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '灵感模板 · 点击一键填入需求',
                            style: TextStyle(
                              fontSize: 11.6,
                              fontWeight: FontWeight.w600,
                              color: c.textMuted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          LayoutBuilder(
                            builder: (ctx, box) {
                              final cols = box.maxWidth >= 620 ? 2 : 1;
                              final cardW =
                                  (box.maxWidth - (cols - 1) * 10) / cols;
                              final starters = <(
                                IconData,
                                Color,
                                String,
                                String,
                                String,
                              )>[
                                (
                                  Icons.graphic_eq_rounded,
                                  c.brandTeal,
                                  '桌面级音频工作台',
                                  '本地播控 · 实时频谱 · 歌单与快捷键',
                                  '制作一款高颜值桌面风格音乐播放器，支持拖拽加载本地音频、Web Audio 实时频谱可视化、歌单切换、进度拖拽与键盘快捷键控制。',
                                ),
                                (
                                  Icons.movie_filter_outlined,
                                  c.accent,
                                  '胶片感视听放映室',
                                  '帧精确播放 · 片段标记 · 暗房质感',
                                  '制作一款胶片放映室风格的视频网站，支持本地视频播放、悬停时间轴预览、章节打点、倍速控制与快捷键观影体验。',
                                ),
                                (
                                  Icons.menu_book_rounded,
                                  c.purple,
                                  '双向链接 Markdown 知识库',
                                  '即时渲染 · 目录大纲 · 本地持久化',
                                  '制作一款轻量级 Markdown 知识库应用，支持双栏实时编辑预览、标签筛选、全文即时搜索、[[双向链接]] 跳转与本地存储导入导出。',
                                ),
                                (
                                  Icons.dashboard_customize_outlined,
                                  c.warning,
                                  '研发协同看板与燃尽图',
                                  '多泳道拖拽 · 优先级筛选 · 数据统计',
                                  '制作一款现代研发团队任务看板应用，支持自定义列拖拽排序、任务卡片标签与截止日期、筛选搜索与实时完成度可视化统计。',
                                ),
                              ];
                              return Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  for (final item in starters)
                                    SizedBox(
                                      width: cardW,
                                      child: QuorumPressable(
                                        onTap: () {
                                          _promptCtrl.text = item.$5;
                                          s.buildPromptDraft = item.$5;
                                          _lastDraft = item.$5;
                                          _promptFocus.requestFocus();
                                          s.touch();
                                        },
                                        scaleDown: 0.985,
                                        child: Container(
                                          padding: const EdgeInsets.fromLTRB(
                                              13, 11, 13, 11),
                                          decoration: BoxDecoration(
                                            color: c.bgSurface,
                                            borderRadius: BorderRadius.circular(
                                                QuorumRadius.md),
                                            border: Border.all(color: c.border),
                                          ),
                                          child: Row(
                                            children: [
                                              Container(
                                                width: 32,
                                                height: 32,
                                                decoration: BoxDecoration(
                                                  color: item.$2
                                                      .withValues(alpha: 0.12),
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                alignment: Alignment.center,
                                                child: Icon(item.$1,
                                                    size: 17, color: item.$2),
                                              ),
                                              const SizedBox(width: 10),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      item.$3,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 12.6,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: c.textPrimary,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      item.$4,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 11.2,
                                                        color: c.textSecondary,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              Icon(Icons.north_east_rounded,
                                                  size: 14, color: c.textMuted),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // Compact Active Pipeline Preview Strip
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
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
                                      color: c.accent),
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
                              QuorumPill(
                                label: isLeaderAuto
                                    ? '并发圆桌 → 绿灯共识 → 契约派工 → 并行落盘'
                                    : '${enabledNodes.length} 个已启用节点',
                                bg: c.bgSubtle,
                                fg: c.textSecondary,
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
                                            ? AiChanRegistry.formatLeaderTitle(
                                                m.roleTitle)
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
                                      s.openWorkflow();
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
        // Unified Calm Orca Run Header (Title + Status + View Switcher + Actions in 1 clean bar)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(18, 9, 18, 9),
          decoration: BoxDecoration(
            color: c.bgSurface,
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 7,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  QuorumStatusDot(
                      color: statusColorFor(run.status, c),
                      pulse: isRunning,
                      size: 7.5),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: Text(
                      run.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: QuorumType.body,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary),
                    ),
                  ),
                  QuorumPill(
                      label: runStatusLabel(run.status),
                      bg: statusColorFor(run.status, c).withValues(alpha: 0.12),
                      fg: statusColorFor(run.status, c)),
                  QuorumSegmentedControl<int>(
                    value: _runViewTab,
                    compact: true,
                    items: [
                      const (value: 0, label: '指挥台'),
                      (value: 1, label: '思维链 (${run.workflowNodes.length})'),
                      (value: 2, label: '全过程 (${run.messages.length})'),
                      (value: 3, label: '交付 (${run.deliverableFiles.length})'),
                    ],
                    onChanged: (v) => setState(() => _runViewTab = v),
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
            padding: const EdgeInsets.fromLTRB(20, 9, 20, 9),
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
                          size: 13, color: c.brandTeal),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Leader 流程编排依据：${run.workflowRationale}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: QuorumType.caption,
                              height: 1.38,
                              color: c.textSecondary),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                // Compact 1-line Orca Pipeline Step Strip + on-demand full DAG toggle
                Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (int i = 0; i < nodes.length; i++) ...[
                              Builder(
                                builder: (_) {
                                  final n = nodes[i];
                                  final nr = run.nodeRuns
                                      .where((r) => r.nodeId == n.id)
                                      .firstOrNull;
                                  final st = nr?.status ??
                                      (n.enabled ? 'pending' : 'skipped');
                                  final selected = n.id == _selectedRunNodeId;
                                  final dotCol = switch (st) {
                                    'passed' => c.success,
                                    'running' => c.accent,
                                    'waiting_gate' || 'looping' => c.warning,
                                    'failed' => c.danger,
                                    _ => c.textMuted,
                                  };
                                  return QuorumPressable(
                                    onTap: () => setState(() {
                                      _selectedRunNodeId = n.id;
                                      _stageFilterRole = '';
                                      _runViewTab = 0;
                                    }),
                                    child: AnimatedContainer(
                                      duration: QuorumMotion.fast,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? c.bgSurface
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(
                                            QuorumRadius.sm),
                                        border: Border.all(
                                          color: selected
                                              ? c.borderStrong
                                              : c.border,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          QuorumStatusDot(
                                            color: dotCol,
                                            pulse: st == 'running',
                                            size: 6.5,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            '0${i + 1} ${n.name}',
                                            style: TextStyle(
                                              fontSize: QuorumType.caption,
                                              fontWeight: selected
                                                  ? FontWeight.w600
                                                  : FontWeight.w500,
                                              color: selected
                                                  ? c.textPrimary
                                                  : c.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                              if (i < nodes.length - 1)
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  child: Icon(Icons.chevron_right_rounded,
                                      size: 14, color: c.textMuted),
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    QuorumButton(
                      label: _expandDagGraph ? '收起流程图' : '展开流程图',
                      icon: _expandDagGraph
                          ? Icons.unfold_less_rounded
                          : Icons.account_tree_outlined,
                      compact: true,
                      style: QuorumButtonStyle.ghost,
                      onTap: () =>
                          setState(() => _expandDagGraph = !_expandDagGraph),
                    ),
                  ],
                ),
                if (_expandDagGraph) ...[
                  const SizedBox(height: 9),
                  QuorumFlowchartCanvas(
                    nodes: nodes,
                    team: run.team,
                    nodeRuns: run.nodeRuns,
                    selectedNodeId: _selectedRunNodeId,
                    showAiChan: s.aiChanTheaterMode,
                    onSelectNode: (n) => setState(() {
                      _selectedRunNodeId = n.id;
                      _stageFilterRole = '';
                      _runViewTab = 0;
                    }),
                  ),
                ],
              ],
            ),
          ),

        // Waiting Gate Banner
        if (isWaitingGate) _buildGateActionBanner(c, s, run),

        // Error Banner
        if (run.error.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
            color: c.dangerSoft,
            child: Text(
              '执行异常：${run.error}',
              style: TextStyle(fontSize: 12.2, color: c.danger),
            ),
          ),

        // Main Detail Area (zero redundant 4th tab bar!)
        Expanded(
          child: switch (_runViewTab) {
            0 => _buildNodeDetailPane(context, c, s, run),
            1 => _buildThoughtChainPane(c, run),
            2 => _buildTimelinePane(context, c, s, run, run.messages),
            _ => _buildDeliverablesPane(context, c, s, run),
          },
        ),

        // Bottom Live Guidance / Next-Iteration Composer
        _buildBottomFollowBar(c, s, run),
      ],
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

  Widget _buildHomeCastDock(
      BuildContext context, QuorumColors c, QuorumStore s) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: c.bgApp,
        borderRadius: BorderRadius.circular(QuorumRadius.md),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.groups_2_outlined, size: 14, color: c.brandTeal),
              const SizedBox(width: 6),
              Text(
                '当前出阵阵容 · ${s.activeTeamDisplayName}',
                style: TextStyle(
                  fontSize: QuorumType.caption,
                  fontWeight: FontWeight.w600,
                  color: c.textSecondary,
                ),
              ),
              const Spacer(),
              QuorumPressable(
                onTap: s.openTeam,
                child: Text(
                  '进入空间编排舞台 →',
                  style: TextStyle(
                    fontSize: QuorumType.badge,
                    fontWeight: FontWeight.w600,
                    color: c.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final m in s.buildDraftTeam)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Builder(
                      builder: (ctx) {
                        final p = AiChanRegistry.forMember(m,
                            team: s.buildDraftTeam);
                        final tint = p.accentFor(ctx);
                        return QuorumPressable(
                          onTap: s.openTeam,
                          scaleDown: 0.98,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
                            decoration: BoxDecoration(
                              color: c.bgSurface,
                              borderRadius:
                                  BorderRadius.circular(QuorumRadius.sm),
                              border: Border.all(
                                color: m.isLeader
                                    ? tint.withValues(alpha: 0.45)
                                    : c.border,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black
                                      .withValues(alpha: isDark ? 0.16 : 0.03),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AiChanStandPortrait(
                                  profile: p,
                                  height: 46,
                                  highlighted: m.isLeader,
                                ),
                                const SizedBox(width: 8),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (m.isLeader) ...[
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 4, vertical: 1),
                                            decoration: BoxDecoration(
                                              color:
                                                  tint.withValues(alpha: 0.16),
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                            ),
                                            child: Text(
                                              'LEADER',
                                              style: kMonoStyle.copyWith(
                                                fontSize: 9,
                                                fontWeight: FontWeight.w700,
                                                color: tint,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                        ],
                                        Text(
                                          m.roleTitle,
                                          style: TextStyle(
                                            fontSize: QuorumType.caption,
                                            fontWeight: FontWeight.w600,
                                            color: c.textPrimary,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          p.name,
                                          style: TextStyle(
                                            fontSize: QuorumType.badge,
                                            fontWeight: FontWeight.w600,
                                            color: tint,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          m.model.isNotEmpty
                                              ? m.model
                                              : m.providerId,
                                          style: kMonoStyle.copyWith(
                                            fontSize: 10.5,
                                            color: c.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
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
      return _buildTimelinePane(context, c, s, run, run.messages);
    }
    final activeNr =
        run.nodeRuns.where((r) => r.nodeId == node.id).firstOrNull;
    final nodeIsRunning =
        run.status == 'running' && activeNr?.status == 'running';

    // True CC-haha 2-Column Command Theater: pinned Left AI-Chan Stage + scrollable Right Orca Feed
    return LayoutBuilder(
      builder: (ctx, box) {
        final split = s.aiChanTheaterMode && box.maxWidth >= 680;
        if (node.kind == 'roundtable') {
          final rtMsgs = _messagesForNode(run.messages, node, 'roundtable');
          final cast = node.participantRoles.isNotEmpty
              ? node.participantRoles
                  .map((rk) =>
                      run.team.where((m) => m.roleKey == rk).firstOrNull)
                  .whereType<WishTeamMember>()
                  .toList()
              : run.team;
          final filtered = _filterMessages(rtMsgs);

          final selectedAgent = _stageFilterRole.isNotEmpty
              ? run.team
                  .where((m) => m.roleTitle == _stageFilterRole)
                  .firstOrNull
              : null;
          final selectedAgentModules = selectedAgent != null
              ? run.modules
                  .where((mod) =>
                      mod.ownerRole == selectedAgent.roleKey ||
                      mod.ownerRole == selectedAgent.roleTitle)
                  .toList()
              : const <WishModule>[];

          void handleSelectTask(String taskId) {
            setState(() => _selectedTaskId = taskId);
            if (taskId.startsWith('node:')) {
              final nid = taskId.substring(5);
              if (run.workflowNodes.any((n) => n.id == nid)) {
                setState(() {
                  _selectedRunNodeId = nid;
                  _stageFilterRole = '';
                });
              }
            } else if (taskId.startsWith('mod:')) {
              final mid = taskId.substring(4);
              final mod = run.modules.where((m) => m.id == mid).firstOrNull;
              if (mod != null) {
                final owner = run.team
                    .where((t) =>
                        t.roleKey == mod.ownerRole ||
                        t.roleTitle == mod.ownerRole)
                    .firstOrNull;
                if (owner != null) {
                  setState(() => _stageFilterRole = owner.roleTitle);
                }
              }
            }
          }

          final feedBody = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (selectedAgent != null) ...[
                _buildSelectedAgentHeader(
                  context,
                  c,
                  s,
                  run,
                  selectedAgent,
                  selectedAgentModules,
                ),
                const SizedBox(height: 12),
              ] else
                _sectionHeading(c, '${node.name} · 通信记录与独立思考流'),
              if (!split) ...[
                const SizedBox(height: 8),
                if (s.aiChanTheaterMode && cast.isNotEmpty)
                  AiChanRoundtableStage(
                    members: cast,
                    allTeam: run.team,
                    messages: rtMsgs,
                    runStatus: run.status,
                    modules: run.modules,
                    workflowNodes: run.workflowNodes,
                    nodeRuns: run.nodeRuns,
                    selectedRoleTitle: _stageFilterRole,
                    selectedTaskId: _selectedTaskId,
                    focusedMessageId: _focusedRoundtableMsgId,
                    onSelectRole: (r) => setState(() => _stageFilterRole = r),
                    onSelectTask: handleSelectTask,
                    onClearFocusMessage: () =>
                        setState(() => _focusedRoundtableMsgId = ''),
                  )
                else
                  _buildRoundtableGreenLightBoard(c, run, node, rtMsgs),
              ],
              if (!split &&
                  (node.assignReason.isNotEmpty ||
                      node.workerPrompt.isNotEmpty)) ...[
                const SizedBox(height: 10),
                _buildNodeBriefBox(
                  c,
                  title: 'Leader 圆桌议题指示',
                  reason: node.assignReason,
                  prompt: node.workerPrompt,
                ),
              ],
              if (rtMsgs.isNotEmpty) ...[
                const SizedBox(height: 10),
                _buildFeedFilterBar(c, rtMsgs.length, filtered.length),
              ],
              const SizedBox(height: 10),
              for (int i = 0; i < filtered.length; i++)
                _buildMessageCard(
                  context,
                  c,
                  s,
                  run,
                  filtered[i],
                  isLatest: i == filtered.length - 1,
                  allowStageReplay: true,
                ),
              if (rtMsgs.isEmpty)
                nodeIsRunning
                    ? const QuorumThinkingIndicator(
                        label: 'AI 娘成员正在并发思考并组织第一轮独立观点...',
                      )
                    : _emptyHint(c, '等待圆桌节点执行...')
              else if (filtered.isEmpty)
                _emptyHint(c, '当前筛选条件下暂无发言，点击「全部」查看全部讨论。'),
            ],
          );

          if (split && cast.isNotEmpty) {
            final stageW = box.maxWidth >= 900
                ? (box.maxWidth * 0.50).clamp(420.0, 620.0)
                : (box.maxWidth * 0.45).clamp(300.0, 420.0);
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: stageW,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 14, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AiChanRoundtableStage(
                          members: cast,
                          allTeam: run.team,
                          messages: rtMsgs,
                          runStatus: run.status,
                          modules: run.modules,
                          workflowNodes: run.workflowNodes,
                          nodeRuns: run.nodeRuns,
                          selectedRoleTitle: _stageFilterRole,
                          selectedTaskId: _selectedTaskId,
                          focusedMessageId: _focusedRoundtableMsgId,
                          onSelectRole: (r) =>
                              setState(() => _stageFilterRole = r),
                          onSelectTask: handleSelectTask,
                          onClearFocusMessage: () =>
                              setState(() => _focusedRoundtableMsgId = ''),
                        ),
                        if (node.assignReason.isNotEmpty ||
                            node.workerPrompt.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          _buildNodeBriefBox(
                            c,
                            title: 'Leader 圆桌议题指示',
                            reason: node.assignReason,
                            prompt: node.workerPrompt,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Container(width: 1, color: c.border),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 18, 24),
                    child: feedBody,
                  ),
                ),
              ],
            );
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 980),
                child: feedBody,
              ),
            ),
          );
        }

        // Non-roundtable nodes: optional pinned Left Mission Cast Stage in Theater Mode
        final detailContent = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (node.kind == 'leader_plan') ...[
              if (run.blueprint != null) ...[
                _buildBlueprintCard(c, run.blueprint!),
                const SizedBox(height: 12),
              ],
              _sectionHeading(c, '任务派工单与专属提示词（${run.modules.length} 个模块）'),
              const SizedBox(height: 10),
              if (run.modules.isEmpty)
                nodeIsRunning
                    ? const QuorumThinkingIndicator(
                        label: 'Leader 正在整理共识、拆解蓝图并为各 Worker 编写专属提示词...',
                      )
                    : _emptyHint(c, '等待 Leader 整理共识、拆解蓝图并为各 Worker 编写专属提示词...')
              else
                for (final mod in run.modules)
                  _buildModuleCard(context, c, s, run, mod),
            ] else if (node.kind == 'parallel_dev') ...[
              _sectionHeading(c, '并行开发模块进度（${run.modules.length}）'),
              const SizedBox(height: 10),
              if (run.modules.isEmpty)
                nodeIsRunning
                    ? const QuorumThinkingIndicator(
                        label: '并行开发分支正在生成模块代码...',
                      )
                    : _emptyHint(c, '等待并行开发节点执行...')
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
              ..._messagesForNode(run.messages, node, 'integrating').map(
                  (m) => _buildMessageCard(context, c, s, run, m,
                      isLatest: true)),
              if (_messagesForNode(run.messages, node, 'integrating').isEmpty)
                nodeIsRunning
                    ? QuorumThinkingIndicator(
                        label: '「${node.name}」正在思考并执行任务...',
                      )
                    : _emptyHint(c, '等待节点执行...'),
            ] else if (node.kind == 'verify_gate') ...[
              _sectionHeading(
                  c, '${node.name} · 质量检验与打回闭环（${run.qaRounds.length} 轮）'),
              const SizedBox(height: 10),
              if (run.qaRounds.isEmpty)
                nodeIsRunning
                    ? const QuorumThinkingIndicator(
                        label: '质量检验与静态/AI 评审正在执行...',
                      )
                    : _emptyHint(c, '等待质量检验节点执行...')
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
        );

        if (split) {
          final actors = _actorsForRunNode(node, run.team);
          final stageW = (box.maxWidth * 0.34).clamp(248.0, 360.0);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: stageW,
                child: _buildNodeMissionStage(
                  context,
                  c,
                  node,
                  activeNr,
                  actors,
                  run.team,
                  nodeIsRunning,
                ),
              ),
              Container(width: 1, color: c.border),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 14, 20, 24),
                  child: detailContent,
                ),
              ),
            ],
          );
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: detailContent,
            ),
          ),
        );
      },
    );
  }

  Widget _buildSelectedAgentHeader(
    BuildContext context,
    QuorumColors c,
    QuorumStore s,
    WishRun run,
    WishTeamMember agent,
    List<WishModule> agentModules,
  ) {
    final p = AiChanRegistry.forMember(agent, team: run.team);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: BorderRadius.circular(QuorumRadius.md),
        border: Border.all(color: c.borderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AiChanAvatar(
                profile: p,
                mood: AiChanRegistry.idleMoodForMember(agent),
                size: 38,
                highlighted: true,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (agent.isLeader)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5.5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: c.warning
                                  .withValues(alpha: isDark ? 0.22 : 0.14),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                  color: c.warning.withValues(alpha: 0.45)),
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
                        Text(
                          agent.roleTitle,
                          style: TextStyle(
                            fontSize: QuorumType.control,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${p.name} · ${agent.providerId} / ${agent.model.isNotEmpty ? agent.model : '默认'}',
                      style: kMonoStyle.copyWith(
                          fontSize: 10.5, color: c.textMuted),
                    ),
                  ],
                ),
              ),
              QuorumButton(
                label: '返回全员',
                icon: Icons.close_rounded,
                compact: true,
                style: QuorumButtonStyle.ghost,
                onTap: () => setState(() => _stageFilterRole = ''),
              ),
            ],
          ),
          if (agentModules.isNotEmpty) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: c.border),
            const SizedBox(height: 8),
            Text(
              '认领的拆分任务 (${agentModules.length})',
              style: TextStyle(
                fontSize: QuorumType.badge,
                fontWeight: FontWeight.w700,
                color: c.textMuted,
              ),
            ),
            const SizedBox(height: 6),
            for (final mod in agentModules)
              _buildModuleCard(context, c, s, run, mod),
          ],
        ],
      ),
    );
  }

  List<WishTeamMember> _actorsForRunNode(
      WishWorkflowNode node, List<WishTeamMember> team) {
    if (team.isEmpty) return const [];
    final keys = <String>[
      ...node.participantRoles,
      if (node.assigneeRole.isNotEmpty) node.assigneeRole,
      if (node.fixRole.isNotEmpty) node.fixRole,
    ];
    final matched = <WishTeamMember>[];
    for (final rk in keys) {
      final m = team.where((t) => t.roleKey == rk).firstOrNull;
      if (m != null && !matched.any((x) => x.roleKey == m.roleKey)) {
        matched.add(m);
      }
    }
    if (matched.isNotEmpty) return matched;
    if (node.kind == 'leader_plan') {
      final l = team.where((m) => m.isLeader).firstOrNull;
      if (l != null) return [l];
    }
    return team.take(3).toList();
  }

  Widget _buildNodeMissionStage(
    BuildContext context,
    QuorumColors c,
    WishWorkflowNode node,
    WishWorkflowNodeRun? nr,
    List<WishTeamMember> actors,
    List<WishTeamMember> allTeam,
    bool isRunning,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final st = nr?.status ?? (node.enabled ? 'pending' : 'skipped');
    final mood = AiChanRegistry.moodForStance(st);
    final meta = workflowNodeMeta(c, node.kind);

    return Container(
      color: c.bgApp,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                QuorumPill(
                  label: meta.shortLabel,
                  icon: meta.icon,
                  bg: meta.soft,
                  fg: meta.color,
                ),
                const Spacer(),
                QuorumStatusDot(
                  color: switch (st) {
                    'passed' => c.success,
                    'running' => c.accent,
                    'failed' => c.danger,
                    _ => c.textMuted,
                  },
                  pulse: isRunning,
                  size: 7,
                ),
                const SizedBox(width: 6),
                Text(
                  switch (st) {
                    'passed' => '已通过',
                    'running' => '执行中',
                    'failed' => '异常',
                    'waiting_gate' => '待审批',
                    _ => '待执行',
                  },
                  style: TextStyle(
                    fontSize: QuorumType.caption,
                    fontWeight: FontWeight.w600,
                    color: c.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              node.name,
              style: TextStyle(
                fontSize: QuorumType.title,
                fontWeight: FontWeight.w700,
                color: c.textPrimary,
              ),
            ),
            if (nr?.verdict.isNotEmpty == true) ...[
              const SizedBox(height: 5),
              Text(
                nr!.verdict,
                style: TextStyle(
                  fontSize: QuorumType.caption,
                  color: c.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 14),
            for (final actor in actors)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Builder(
                  builder: (ctx) {
                    final p = AiChanRegistry.forMember(actor, team: allTeam);
                    final tint = p.accentFor(ctx);
                    return Container(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      decoration: BoxDecoration(
                        color: c.bgSurface,
                        borderRadius: BorderRadius.circular(QuorumRadius.md),
                        border: Border.all(
                          color: isRunning
                              ? tint.withValues(alpha: 0.55)
                              : c.border,
                        ),
                        boxShadow: isRunning
                            ? [
                                BoxShadow(
                                  color: tint.withValues(
                                      alpha: isDark ? 0.2 : 0.1),
                                  blurRadius: 16,
                                  offset: const Offset(0, 4),
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius:
                                BorderRadius.circular(QuorumRadius.sm),
                            child: Container(
                              width: 72,
                              height: 82,
                              color: c.bgApp,
                              child: AiChanBustPortrait(
                                profile: p,
                                mood: mood,
                                height: 80,
                                highlighted: isRunning,
                              ),
                            ),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 5,
                                  runSpacing: 3,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      p.name,
                                      style: TextStyle(
                                        fontSize: QuorumType.badge,
                                        fontWeight: FontWeight.w700,
                                        color: tint,
                                      ),
                                    ),
                                    Text(
                                      '· ${AiChanRegistry.moodLabel(mood)}',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: c.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  actor.roleTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: QuorumType.control,
                                    fontWeight: FontWeight.w600,
                                    color: c.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${actor.providerId} / ${actor.model.isNotEmpty ? actor.model : '默认'}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: kMonoStyle.copyWith(
                                    fontSize: 10.5,
                                    color: c.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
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

  String _stanceOfMessage(WishMessage m) {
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

  Widget _buildRoundtableGreenLightBoard(
    QuorumColors c,
    WishRun run,
    WishWorkflowNode node,
    List<WishMessage> msgs,
  ) {
    final members = node.participantRoles.isNotEmpty
        ? node.participantRoles
            .map((rk) =>
                run.team.where((m) => m.roleKey == rk).firstOrNull)
            .whereType<WishTeamMember>()
            .toList()
        : run.team;
    if (members.isEmpty) return const SizedBox.shrink();

    int greenCount = 0;
    final hasLeaderCharter = msgs.any((m) => m.kind == 'consensus');
    final latestRound =
        msgs.fold<int>(0, (mx, m) => m.round > mx ? m.round : mx);

    final tiles = <Widget>[];
    for (final mem in members) {
      final mine = msgs
          .where((m) => m.roleTitle == mem.roleTitle && m.kind != 'consensus')
          .toList();
      final last = mine.isNotEmpty ? mine.last : null;
      final st = last == null ? 'waiting' : _stanceOfMessage(last);
      final isGreen = st == 'green' || st == 'amend';
      if (isGreen) greenCount++;

      final Color badgeColor = switch (st) {
        'green' => c.success,
        'amend' => c.warning,
        'object' => c.danger,
        'thinking' => c.brandTeal,
        'error' => c.danger,
        'proposal' => c.accent,
        _ => c.textMuted,
      };
      final String badgeLabel = switch (st) {
        'green' => '🟢 已亮绿灯',
        'amend' => '🟡 附条件绿灯',
        'object' => '🔴 提出异议',
        'thinking' => '思考中...',
        'error' => '异常',
        'proposal' => '已提案',
        _ => '待发言',
      };

      tiles.add(
        Container(
          padding: const EdgeInsets.fromLTRB(9, 7, 11, 7),
          decoration: BoxDecoration(
            color: st == 'green'
                ? c.successSoft.withValues(alpha: 0.65)
                : c.bgApp,
            borderRadius: BorderRadius.circular(QuorumRadius.sm),
            border: Border.all(
              color: st == 'green'
                  ? c.success.withValues(alpha: 0.45)
                  : c.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              QuorumRoleAvatar(
                roleTitle: mem.roleTitle,
                isLeader: mem.isLeader,
                size: 24,
                statusColor: badgeColor,
              ),
              const SizedBox(width: 7),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    mem.roleTitle,
                    style: TextStyle(
                      fontSize: 11.4,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                  Text(
                    badgeLabel,
                    style: TextStyle(
                      fontSize: 10.2,
                      fontWeight: FontWeight.w600,
                      color: badgeColor,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final allGreen = greenCount >= members.length;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: BorderRadius.circular(QuorumRadius.md),
        border: Border.all(
          color: allGreen ? c.success.withValues(alpha: 0.45) : c.borderStrong,
        ),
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
                    color: allGreen ? c.success : c.accent,
                    pulse: !hasLeaderCharter && run.status == 'running',
                    size: 7,
                  ),
                  Text(
                    '圆桌绿灯表决台',
                    style: TextStyle(
                      fontSize: 12.2,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                  if (latestRound > 0)
                    QuorumPill(label: '第 $latestRound 轮', mono: true),
                ],
              ),
              Wrap(
                spacing: 6,
                children: [
                  QuorumPill(
                    label: allGreen
                        ? '🟢 全员亮绿灯 ($greenCount/${members.length})'
                        : '🟢 绿灯进度 $greenCount/${members.length}',
                    bg: allGreen ? c.successSoft : c.bgSubtle,
                    fg: allGreen ? c.success : c.textSecondary,
                  ),
                  if (hasLeaderCharter)
                    QuorumPill(
                      label: '✦ Leader 已终局拍板',
                      bg: c.accentSoft,
                      fg: c.accent,
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(spacing: 8, runSpacing: 8, children: tiles),
        ],
      ),
    );
  }

  Widget _buildThoughtChainPane(QuorumColors c, WishRun run) {
    if (run.workflowNodes.isEmpty) {
      return Center(child: _emptyHint(c, '暂无工作流思维链'));
    }
    final steps = <QuorumThoughtStep>[];
    for (int i = 0; i < run.workflowNodes.length; i++) {
      final n = run.workflowNodes[i];
      final nr = run.nodeRuns.where((r) => r.nodeId == n.id).firstOrNull;
      final st = nr?.status ?? (n.enabled ? 'pending' : 'skipped');
      final badge = switch (st) {
        'passed' => nr?.score != null ? '通过 · ${nr!.score}分' : '已完成',
        'running' => '执行中',
        'waiting_gate' => '待人工放行',
        'looping' => '回环修复',
        'failed' => '异常',
        'skipped' => '已跳过',
        _ => '排队中',
      };
      steps.add(QuorumThoughtStep(
        id: n.id,
        title: '0${i + 1} · ${n.name}',
        subtitle: (nr?.verdict.isNotEmpty == true)
            ? nr!.verdict
            : (n.assignReason.isNotEmpty
                ? n.assignReason
                : describeWorkflowNodeActors(n, run.team)),
        status: st,
        badge: badge,
        elapsedText: (nr?.elapsedMs ?? 0) > 0
            ? '${(nr!.elapsedMs / 1000).toStringAsFixed(1)}s'
            : '',
        selected: n.id == _selectedRunNodeId,
      ));
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionHeading(c, '执行思维链 · 点击任意节点可查看详情与对话'),
              const SizedBox(height: 12),
              QuorumThoughtChain(
                steps: steps,
                onSelect: (id) => setState(() {
                  _selectedRunNodeId = id;
                  _runViewTab = 0;
                }),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<WishMessage> _filterMessages(List<WishMessage> msgs) {
    return msgs.where((m) {
      if (_stageFilterRole.isNotEmpty && m.roleTitle != _stageFilterRole) {
        return false;
      }
      final st = _stanceOfMessage(m);
      return switch (_feedCategory) {
        'green' => st == 'green' || st == 'amend',
        'consensus' => st == 'consensus',
        'debate' => st == 'proposal' || st == 'object' || st == 'thinking',
        _ => true,
      };
    }).toList();
  }

  Widget _buildFeedFilterBar(QuorumColors c, int total, int shown) {
    final cats = <(String, String)>[
      ('all', '全部 ($total)'),
      ('green', '🟢 绿灯表决'),
      ('debate', '提案与质疑'),
      ('consensus', '✦ Leader 拍板'),
    ];
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 6,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final cat in cats)
              QuorumPressable(
                onTap: () => setState(() => _feedCategory = cat.$1),
                child: QuorumPill(
                  label: cat.$2,
                  bg: _feedCategory == cat.$1 ? c.accentSoft : c.bgSurface,
                  fg: _feedCategory == cat.$1 ? c.accent : c.textSecondary,
                ),
              ),
          ],
        ),
        if (shown != total)
          Text(
            '当前显示 $shown / $total 条',
            style: TextStyle(fontSize: QuorumType.caption, color: c.textMuted),
          ),
      ],
    );
  }

  Widget _buildTimelinePane(BuildContext context, QuorumColors c,
      QuorumStore s, WishRun run, List<WishMessage> msgs) {
    if (msgs.isEmpty) {
      if (run.status == 'running') {
        return const Center(
          child: QuorumThinkingIndicator(
            label: 'Leader 正在规划工作流并启动首批节点...',
          ),
        );
      }
      return Center(child: _emptyHint(c, '暂无执行记录'));
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
      itemCount: msgs.length,
      itemBuilder: (ctx, i) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: _buildMessageCard(
            context,
            c,
            s,
            run,
            msgs[i],
            isLatest: i == msgs.length - 1,
          ),
        ),
      ),
    );
  }

  Widget _buildMessageCard(
    BuildContext context,
    QuorumColors c,
    QuorumStore s,
    WishRun run,
    WishMessage m, {
    bool isLatest = false,
    bool allowStageReplay = false,
  }) {
    final stance = _stanceOfMessage(m);
    final isConsensus = stance == 'consensus';
    final isErr = stance == 'error';
    final isThinking = m.content.isEmpty && run.status == 'running';
    final isLeaderMsg = isConsensus ||
        m.roleTitle.toLowerCase().contains('leader') ||
        m.roleTitle.contains('总控');
    final profile = AiChanRegistry.forMessage(m, team: run.team);
    final mood = AiChanRegistry.inferMood(
      stance: stance,
      content: m.content,
      isLeader: isLeaderMsg,
      allGreen: isConsensus,
    );
    final charTint = profile.accentFor(context);
    final isFocused = allowStageReplay && _focusedRoundtableMsgId == m.id;

    final Color? avatarDot = switch (stance) {
      'green' || 'consensus' => c.success,
      'amend' => c.warning,
      'object' || 'error' => c.danger,
      'thinking' => c.brandTeal,
      _ => null,
    };

    // CC-haha inspired progressive disclosure: collapse lengthy historical turns (>320 chars)
    const collapseLimit = 320;
    final canCollapse =
        !isConsensus && !isLatest && !isThinking && !isErr && m.content.length > collapseLimit;
    final isExpanded = !canCollapse || _expandedMsgIds.contains(m.id);
    final shownContent = isExpanded
        ? m.content
        : '${m.content.substring(0, collapseLimit).trimRight()}…';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: s.aiChanTheaterMode
                ? QuorumPressable(
                    onTap: allowStageReplay
                        ? () => setState(() => _focusedRoundtableMsgId =
                            isFocused ? '' : m.id)
                        : null,
                    child: AiChanAvatar(
                      profile: profile,
                      mood: mood,
                      size: 46,
                      statusColor: avatarDot,
                      highlighted: isFocused ||
                          isConsensus ||
                          isThinking ||
                          stance == 'green',
                    ),
                  )
                : QuorumRoleAvatar(
                    roleTitle: m.roleTitle,
                    isLeader: isLeaderMsg,
                    size: 34,
                    statusColor: avatarDot,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GestureDetector(
              onTap: allowStageReplay
                  ? () => setState(() =>
                      _focusedRoundtableMsgId = isFocused ? '' : m.id)
                  : null,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
                decoration: BoxDecoration(
                  color: isConsensus ? null : c.bgSurface,
                  gradient: isConsensus
                      ? LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            c.success.withValues(alpha: 0.08),
                            c.accent.withValues(alpha: 0.06),
                            c.bgSurface,
                          ],
                        )
                      : null,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isFocused
                        ? charTint
                        : (isConsensus
                            ? c.success.withValues(alpha: 0.45)
                            : (isThinking
                                ? charTint.withValues(alpha: 0.48)
                                : (isErr
                                    ? c.danger.withValues(alpha: 0.45)
                                    : c.border))),
                    width: (isFocused || isConsensus) ? 1.5 : 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: isFocused
                          ? charTint.withValues(alpha: 0.14)
                          : Colors.black.withValues(alpha: 0.025),
                      blurRadius: isFocused ? 14 : 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 5,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (isLeaderMsg)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 5.5, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: c.warning.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                      color: c.warning.withValues(alpha: 0.42)),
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
                            Text(m.roleTitle,
                                style: TextStyle(
                                    fontSize: QuorumType.control,
                                    fontWeight: FontWeight.w700,
                                    color: c.textPrimary)),
                            if (s.aiChanTheaterMode)
                              QuorumPill(
                                label:
                                    '${profile.name} · ${AiChanRegistry.moodLabel(mood)}',
                                bg: charTint.withValues(alpha: 0.11),
                                fg: charTint,
                              ),
                            if (m.replyTo.isNotEmpty)
                              QuorumPill(
                                label: '──▶ ${m.replyTo}',
                                bg: c.bgSubtle,
                                fg: c.textPrimary,
                              ),
                            if (isConsensus)
                              QuorumPill(
                                label: '✦ Leader 终局总结与工程契约',
                                bg: c.successSoft,
                                fg: c.success,
                              )
                            else if (stance == 'green')
                              QuorumPill(
                                label: '🟢 亮绿灯 · 同意定案',
                                bg: c.successSoft,
                                fg: c.success,
                              )
                            else if (stance == 'amend')
                              QuorumPill(
                                label: '🟡 附条件亮绿灯',
                                bg: c.warningSoft,
                                fg: c.warning,
                              )
                            else if (stance == 'object')
                              QuorumPill(
                                label: '🔴 提出异议',
                                bg: c.dangerSoft,
                                fg: c.danger,
                              )
                            else if (m.round > 0 && m.phase == 'roundtable')
                              QuorumPill(
                                label: '第 ${m.round} 轮提案',
                                bg: c.accentSoft,
                                fg: c.accent,
                              ),
                            if (m.personaName.isNotEmpty)
                              QuorumPill(label: m.personaName, mono: true),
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
                  const SizedBox(height: 9),
                  if (isThinking)
                    QuorumThinkingIndicator(
                      label: s.aiChanTheaterMode
                          ? '${profile.name}（${m.roleTitle}）正在深度思考并组织输出...'
                          : '${m.roleTitle} 正在深度思考并组织输出...',
                    )
                  else if (isErr || m.content.isEmpty)
                    SelectableText(
                      m.content.isEmpty ? '（未收到输出，已中断）' : m.content,
                      style: TextStyle(
                          fontSize: QuorumType.body,
                          height: 1.6,
                          color: isErr ? c.danger : c.textMuted),
                    )
                  else ...[
                    QuorumMarkdownView(data: shownContent),
                    if (canCollapse) ...[
                      const SizedBox(height: 6),
                      QuorumPressable(
                        onTap: () => setState(() {
                          if (isExpanded) {
                            _expandedMsgIds.remove(m.id);
                          } else {
                            _expandedMsgIds.add(m.id);
                          }
                        }),
                        child: Text(
                          isExpanded ? '收起内容 ↑' : '展开全部发言 (${m.content.length} 字) ↓',
                          style: TextStyle(
                            fontSize: QuorumType.caption,
                            fontWeight: FontWeight.w600,
                            color: c.accent,
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
            ),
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

    // Ant Design X Floating Rounded Bottom Sender Dock
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 10, 22, 14),
      decoration: BoxDecoration(
        color: c.bgApp,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 6, 8, 6),
            decoration: BoxDecoration(
              color: c.bgSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: c.borderStrong),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                Icon(
                  isRunning
                      ? Icons.campaign_outlined
                      : Icons.auto_fix_high_outlined,
                  size: 16,
                  color: isRunning ? c.accent : c.brandTeal,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _followCtrl,
                    onSubmitted: (_) => submit(),
                    style: TextStyle(fontSize: 12.6, color: c.textPrimary),
                    decoration: InputDecoration.collapsed(
                      hintText: isRunning
                          ? '工作流运行中：随时插话指导，后续节点立即遵循你的新要求...'
                          : '输入下一轮增量需求或细节打磨要求，按当前工作流继续迭代...',
                      hintStyle:
                          TextStyle(fontSize: 12.2, color: c.textMuted),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                QuorumButton(
                  label: isRunning ? '插话指导' : '继续迭代',
                  icon: isRunning
                      ? Icons.arrow_upward_rounded
                      : Icons.replay_rounded,
                  style: QuorumButtonStyle.primary,
                  compact: true,
                  onTap: submit,
                ),
              ],
            ),
          ),
        ),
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

  List<WishMessage> _messagesForNode(
      List<WishMessage> all, WishWorkflowNode node, String fallbackPhase) {
    final byNode = all.where((m) => m.nodeId == node.id).toList();
    if (byNode.isNotEmpty) return byNode;
    return all
        .where((m) => m.nodeId.isEmpty && m.phase == fallbackPhase)
        .toList();
  }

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

import 'package:flutter/material.dart';

import '../models/quorum_models.dart';
import '../state/quorum_store.dart';
import '../theme/quorum_theme.dart';
import '../widgets/ai_chan_registry.dart';
import '../widgets/emil_motion.dart';
import '../widgets/flowchart_canvas.dart';
import 'connections_screen.dart';

/// Standalone full-width Visual Flowchart & Node Studio (top-level rail tab under Workbench).
class WorkflowStudioScreen extends StatelessWidget {
  const WorkflowStudioScreen({super.key, required this.store});

  final QuorumStore store;

  @override
  Widget build(BuildContext context) =>
      SettingsScreen(store: store, standaloneSection: 'workflow');
}

/// Standalone full-width Visual Teams Studio (top-level rail tab under Workbench).
class TeamStudioScreen extends StatelessWidget {
  const TeamStudioScreen({super.key, required this.store});

  final QuorumStore store;

  @override
  Widget build(BuildContext context) =>
      SettingsScreen(store: store, standaloneSection: 'team');
}

/// Unified Quorum Settings Center (Infrastructure & Preferences):
/// 1. 本地 CLI (Local Agent CLIs, Quotas, Official Plugins)
/// 2. 模型 API (Cloud/Local HTTP Model APIs & Key Configuration)
/// 3. 常规与外观 (Theme, Delivery Mode, Project Defaults)
/// Also powers full-width [WorkflowStudioScreen] & [TeamStudioScreen] when `standaloneSection` is set.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.store,
    this.standaloneSection,
  });

  final QuorumStore store;
  final String? standaloneSection; // null | 'workflow' | 'team'

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    final c = context.qc;
    final proj = s.activeProject;

    // Dedicated full-width studio mode when mounted directly under Workbench on the left rail
    if (widget.standaloneSection == 'workflow' ||
        widget.standaloneSection == 'team') {
      final isWorkflow = widget.standaloneSection == 'workflow';
      return Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(22, 10, 22, 10),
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
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Icon(
                      isWorkflow
                          ? Icons.account_tree_outlined
                          : Icons.groups_outlined,
                      size: 16,
                      color: c.brandTeal,
                    ),
                    Text(
                      isWorkflow ? '工作流编排画布' : '独立团队库与角色编制',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                    if (proj != null)
                      QuorumPill(label: proj.name, icon: Icons.folder_outlined),
                  ],
                ),
                if (proj != null)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      QuorumStatusDot(
                        color: s.savingProjectConfig ? c.warning : c.success,
                        pulse: s.savingProjectConfig,
                        size: 6,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        s.savingProjectConfig ? '正在同步到项目...' : '修改自动同步至当前项目',
                        style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Expanded(
            child: isWorkflow
                ? _buildWorkflowTab(context, c, s)
                : _buildTeamTab(context, c, s),
          ),
        ],
      );
    }

    final cliUsable = s.usableCliProviders.length;
    final cliInstalled = s.installedCliProviders.length;
    final apiUsable = s.usableHttpProviders.length;
    final apiTotal = s.httpApiProviders.length;

    final navItems = <({
      SettingsTab tab,
      IconData icon,
      String label,
      String? badge,
    })>[
      (
        tab: SettingsTab.cli,
        icon: Icons.terminal_rounded,
        label: '本地 CLI',
        badge: '$cliUsable/$cliInstalled',
      ),
      (
        tab: SettingsTab.api,
        icon: Icons.cloud_outlined,
        label: '模型 API',
        badge: '$apiUsable/$apiTotal',
      ),
      (
        tab: SettingsTab.general,
        icon: Icons.tune_rounded,
        label: '常规与外观',
        badge: null,
      ),
    ];

    return Column(
      children: [
        // Top Settings Bar: 1-click Back to Workbench + Auto-save Status
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 11, 20, 11),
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
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  QuorumButton(
                    label: '返回工作台',
                    icon: Icons.arrow_back_rounded,
                    compact: true,
                    onTap: () => s.setNav(QuorumNav.workbench),
                  ),
                  Text('设置中心',
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary)),
                  if (proj != null)
                    QuorumPill(label: proj.name, icon: Icons.folder_outlined),
                ],
              ),
              if (proj != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    QuorumStatusDot(
                      color: s.savingProjectConfig ? c.warning : c.success,
                      pulse: s.savingProjectConfig,
                      size: 6,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      s.savingProjectConfig ? '正在同步到项目...' : '修改自动同步至当前项目',
                      style: TextStyle(fontSize: 11.5, color: c.textSecondary),
                    ),
                  ],
                ),
            ],
          ),
        ),

        // Responsive Body: Left vertical settings nav on wide screens; compact horizontal strip on narrow screens
        Expanded(
          child: LayoutBuilder(
            builder: (ctx, box) {
              final wide = box.maxWidth >= 860;
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 192,
                      height: double.infinity,
                      padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
                      decoration: BoxDecoration(
                        color: c.bgSidebar,
                        border: Border(right: BorderSide(color: c.border)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final item in navItems)
                            _buildSidebarNavTile(
                              c,
                              icon: item.icon,
                              label: item.label,
                              badge: item.badge,
                              active: s.activeSettingsTab == item.tab,
                              onTap: () => s.setSettingsTab(item.tab),
                            ),
                        ],
                      ),
                    ),
                    Expanded(child: _buildActiveSection(context, c, s)),
                  ],
                );
              }
              return Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    decoration: BoxDecoration(
                      color: c.bgSidebar,
                      border: Border(bottom: BorderSide(color: c.border)),
                    ),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final item in navItems)
                          QuorumPressable(
                            onTap: () => s.setSettingsTab(item.tab),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: s.activeSettingsTab == item.tab
                                    ? c.bgSurface
                                    : Colors.transparent,
                                borderRadius:
                                    BorderRadius.circular(QuorumRadius.sm),
                                border: Border.all(
                                  color: s.activeSettingsTab == item.tab
                                      ? c.borderStrong
                                      : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    item.icon,
                                    size: 14,
                                    color: s.activeSettingsTab == item.tab
                                        ? c.textPrimary
                                        : c.textSecondary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    item.badge != null
                                        ? '${item.label} (${item.badge})'
                                        : item.label,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight:
                                          s.activeSettingsTab == item.tab
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                      color: s.activeSettingsTab == item.tab
                                          ? c.textPrimary
                                          : c.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(child: _buildActiveSection(context, c, s)),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSidebarNavTile(
    QuorumColors c, {
    required IconData icon,
    required String label,
    String? badge,
    required bool active,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: QuorumPressable(
        onTap: onTap,
        scaleDown: 0.985,
        child: AnimatedContainer(
          duration: QuorumMotion.fast,
          curve: QuorumMotion.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: active ? c.bgSurface : Colors.transparent,
            borderRadius: BorderRadius.circular(QuorumRadius.sm),
            border: Border.all(color: active ? c.border : Colors.transparent),
          ),
          child: Row(
            children: [
              Icon(icon,
                  size: 15, color: active ? c.textPrimary : c.textSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? c.textPrimary : c.textSecondary,
                  ),
                ),
              ),
              if (badge != null)
                Text(
                  badge,
                  style: kMonoStyle.copyWith(
                      fontSize: 10.8,
                      color: active ? c.textPrimary : c.textMuted),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActiveSection(
      BuildContext context, QuorumColors c, QuorumStore s) {
    return KeyedSubtree(
      key: ValueKey(s.activeSettingsTab),
      child: switch (s.activeSettingsTab) {
        SettingsTab.cli =>
          ConnectionsScreen(store: s, embeddedSection: 'cli'),
        SettingsTab.api =>
          ConnectionsScreen(store: s, embeddedSection: 'api'),
        SettingsTab.general => _buildGeneralTab(context, c, s),
      },
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 1: VISUAL FREE-FORM WORKFLOW BUILDER
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildWorkflowTab(
      BuildContext context, QuorumColors c, QuorumStore s) {
    final nodes = s.buildDraftNodes;
    final enabledCount = nodes.where((n) => n.enabled).length;
    final selectedNode = nodes
            .where((n) => n.id == s.selectedDraftNodeId)
            .firstOrNull ??
        (nodes.isNotEmpty ? nodes.first : null);
    final selectedIdx =
        selectedNode == null ? -1 : nodes.indexOf(selectedNode);
    final activeSaved = s.activeSavedWorkflow;
    final templateKey = activeSaved != null
        ? 'saved:${activeSaved.id}'
        : 'preset:${s.buildWorkflowPreset}';
    final templateOpts = <QuorumSelectOption<String>>[
      for (final wf in s.savedWishWorkflows)
        QuorumSelectOption(
          value: 'saved:${wf.id}',
          label: wf.name,
          subtitle: wf.description.isNotEmpty
              ? wf.description
              : '${wf.nodes.length} 个节点',
          badge: '自定义',
          dotColor: c.accent,
          group: '我保存的工作流 (${s.savedWishWorkflows.length})',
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

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Section Header + Default Mode Switcher
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('可视化工作流编排与模板库',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 3),
                      Text(
                        '自由增删节点、切换节点类型、编排前后端同步并行分支与颗粒度，支持「Leader 自主规划」与「自建固定流程」双模式。',
                        style: TextStyle(fontSize: 12, color: c.textSecondary),
                      ),
                    ],
                  ),
                  QuorumSegmentedControl<String>(
                    value: s.buildWorkflowMode,
                    compact: true,
                    items: const [
                      (value: 'leader_auto', label: 'Leader 自主规划'),
                      (value: 'user_defined', label: '使用下方固定流程'),
                    ],
                    onChanged: s.setBuildWorkflowMode,
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Saved Workflow Library Bar + Prominent Free Custom Node Creator
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
                      runSpacing: 8,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            QuorumSelect<String>(
                              value: templateKey,
                              prefixLabel: '当前模板',
                              popoverWidth: 270,
                              options: templateOpts,
                              onChanged: (v) {
                                if (v.startsWith('saved:')) {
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
                            QuorumButton(
                              label: '+ 新建自定义节点',
                              icon: Icons.add_box_outlined,
                              compact: true,
                              style: QuorumButtonStyle.primary,
                              onTap: () => _openCreateNodeDialog(context, s),
                            ),
                            QuorumButton(
                              label: '空白画布',
                              icon: Icons.note_add_outlined,
                              compact: true,
                              style: QuorumButtonStyle.ghost,
                              tooltip: '清空当前模板，从 1 个起始节点完全自由搭流程图',
                              onTap: s.resetBlankWorkflow,
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (activeSaved != null) ...[
                              QuorumButton(
                                label: '保存修改',
                                icon: Icons.save_outlined,
                                compact: true,
                                style: QuorumButtonStyle.secondary,
                                onTap: s.updateActiveSavedWorkflow,
                              ),
                              QuorumButton(
                                label: '删除模板',
                                icon: Icons.delete_outline_rounded,
                                compact: true,
                                style: QuorumButtonStyle.danger,
                                onTap: () =>
                                    s.deleteSavedWorkflow(activeSaved.id),
                              ),
                            ],
                            QuorumButton(
                              label: '另存为新工作流',
                              icon: Icons.bookmark_add_outlined,
                              compact: true,
                              style: QuorumButtonStyle.secondary,
                              onTap: () => _openSaveWorkflowDialog(context, s),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Divider(height: 1, color: c.border),
                    const SizedBox(height: 8),
                    // 1-Click Direct Node Palette Strip (zero hidden dropdown!)
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '快速添加节点：',
                          style: TextStyle(
                            fontSize: 11.4,
                            fontWeight: FontWeight.w600,
                            color: c.textSecondary,
                          ),
                        ),
                        _quickNodeChip(c, '+ 专员协作', Icons.smart_toy_outlined,
                            () => s.addWorkflowNode('agent_step')),
                        _quickNodeChip(c, '+ 圆桌共议', Icons.forum_outlined,
                            () => s.addWorkflowNode('roundtable')),
                        _quickNodeChip(c, '+ Leader 派工', Icons.hub_outlined,
                            () => s.addWorkflowNode('leader_plan')),
                        _quickNodeChip(
                            c,
                            '+ 并行开发',
                            Icons.developer_board_outlined,
                            () => s.addWorkflowNode('parallel_dev')),
                        _quickNodeChip(c, '+ 质量检验', Icons.verified_outlined,
                            () => s.addWorkflowNode('verify_gate')),
                        _quickNodeChip(
                            c,
                            '+ 人工闸门',
                            Icons.pan_tool_alt_outlined,
                            () => s.addWorkflowNode('human_gate')),
                        _quickNodeChip(
                          c,
                          '+ 独立并行起点',
                          Icons.play_arrow_rounded,
                          () => s.addWorkflowNode('agent_step', asRoot: true),
                          highlight: true,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Visual Flow Card
              Container(
                decoration: BoxDecoration(
                  color: c.bgSurface,
                  borderRadius: BorderRadius.circular(QuorumRadius.md),
                  border: Border.all(color: c.borderStrong),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              QuorumPill(
                                  label: '$enabledCount/${nodes.length} 节点已启用'),
                              Text(
                                '可点击画布右侧「+ 新增节点」或卡片内「+并行 / +后续」自由扩建流程图；选中任意节点在下方精调连线、类型与提示词',
                                style: TextStyle(
                                    fontSize: 11.4, color: c.textMuted),
                              ),
                            ],
                          ),
                          if (s.buildWorkflowMode == 'leader_auto')
                            QuorumPressable(
                              onTap: () =>
                                  s.setBuildWorkflowMode('user_defined'),
                              child: QuorumPill(
                                label: '当前为 Leader 自主规划 · 点击切为运行此自定义图 →',
                                bg: c.brandTealSoft,
                                fg: c.brandTeal,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: c.border),
                    Container(
                      width: double.infinity,
                      color: c.bgApp,
                      child: QuorumFlowchartCanvas(
                        nodes: nodes,
                        team: s.buildDraftTeam,
                        selectedNodeId: selectedNode?.id ?? '',
                        editable: true,
                        showAiChan: s.aiChanTheaterMode,
                        onSelectNode: (n) {
                          s.selectedDraftNodeId = n.id;
                          s.touch();
                        },
                        onAddParallelBranch: s.addParallelBranchNode,
                        onAddDownstream: (n) => s.addDownstreamNode(n),
                        onAddNewNode: () => _openCreateNodeDialog(context, s),
                      ),
                    ),
                    if (selectedNode != null) ...[
                      Divider(height: 1, color: c.border),
                      _buildDraftNodeInspector(
                          context, c, s, selectedNode, selectedIdx),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDraftNodeInspector(
    BuildContext context,
    QuorumColors c,
    QuorumStore s,
    WishWorkflowNode node,
    int idx,
  ) {
    void changed() {
      s.scheduleSaveProjectConfig();
      s.touch();
    }

    final team = s.buildDraftTeam;
    final roleOpts = team
        .map((m) => QuorumSelectOption(
              value: m.roleKey,
              label: m.isLeader ? '${m.roleTitle} (Leader)' : m.roleTitle,
              subtitle:
                  '${m.providerId}${m.model.isNotEmpty ? ' / ${m.model}' : ''}',
            ))
        .toList();
    final upstreamNodes = s.buildDraftNodes
        .where((n) => n.id != node.id)
        .map((n) => QuorumSelectOption(
              value: n.id,
              label: n.name,
              subtitle: workflowNodeMeta(c, n.kind).shortLabel,
            ))
        .toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  QuorumPill(
                    label: '节点 0${idx + 1}',
                    bg: workflowNodeMeta(c, node.kind).soft,
                    fg: workflowNodeMeta(c, node.kind).color,
                  ),
                  QuorumSelect<String>(
                    value: node.kind,
                    prefixLabel: '类型',
                    popoverWidth: 230,
                    options: const [
                      QuorumSelectOption(
                          value: 'agent_step',
                          label: '专员/多人协作',
                          subtitle: '单人或多人同节点开发、设计、联调'),
                      QuorumSelectOption(
                          value: 'roundtable',
                          label: '圆桌共议',
                          subtitle: '多角色观点交锋、选型与原型评审'),
                      QuorumSelectOption(
                          value: 'leader_plan',
                          label: 'Leader 拆解派工',
                          subtitle: '拆解模块并手写 Worker 提示词'),
                      QuorumSelectOption(
                          value: 'parallel_dev',
                          label: '并行模块开发',
                          subtitle: '按派工单并行调度多位成员落盘代码'),
                      QuorumSelectOption(
                          value: 'verify_gate',
                          label: '质量检验与回环',
                          subtitle: '静态+构建+AI评分，不达标打回重做'),
                      QuorumSelectOption(
                          value: 'human_gate',
                          label: '人工审阅闸门',
                          subtitle: '暂停交由人工审阅放行或打回'),
                    ],
                    onChanged: (k) => s.changeWorkflowNodeKind(node, k),
                  ),
                  SizedBox(
                    width: 185,
                    height: 28,
                    child: TextFormField(
                      key: ValueKey('node-name-${node.id}'),
                      initialValue: node.name,
                      onChanged: (v) {
                        node.name = v;
                        changed();
                      },
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary),
                      decoration: _compactInputDec(c, '节点名称'),
                    ),
                  ),
                  QuorumPressable(
                    onTap: () {
                      node.enabled = !node.enabled;
                      changed();
                    },
                    child: QuorumPill(
                      label: node.enabled ? '已启用' : '已跳过',
                      dotColor: node.enabled ? c.success : c.textMuted,
                      bg: node.enabled ? c.successSoft : c.bgSubtle,
                      fg: node.enabled ? c.success : c.textMuted,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  QuorumButton(
                    label: '+ 并行分支',
                    icon: Icons.call_split_rounded,
                    compact: true,
                    style: QuorumButtonStyle.secondary,
                    onTap: () => s.addParallelBranchNode(node),
                  ),
                  QuorumButton(
                    label: '+ 下游节点',
                    icon: Icons.arrow_right_alt_rounded,
                    compact: true,
                    style: QuorumButtonStyle.secondary,
                    onTap: () => s.addDownstreamNode(node),
                  ),
                  QuorumButton(
                    label: '复制',
                    icon: Icons.copy_outlined,
                    compact: true,
                    style: QuorumButtonStyle.ghost,
                    onTap: () => s.duplicateWorkflowNode(node),
                  ),
                  QuorumButton(
                    label: '左移',
                    icon: Icons.arrow_back_rounded,
                    compact: true,
                    style: QuorumButtonStyle.ghost,
                    onTap: idx > 0 ? () => s.moveWorkflowNode(idx, -1) : null,
                  ),
                  QuorumButton(
                    label: '右移',
                    icon: Icons.arrow_forward_rounded,
                    compact: true,
                    style: QuorumButtonStyle.ghost,
                    onTap: idx < s.buildDraftNodes.length - 1
                        ? () => s.moveWorkflowNode(idx, 1)
                        : null,
                  ),
                  QuorumButton(
                    label: '删除',
                    icon: Icons.delete_outline_rounded,
                    compact: true,
                    style: QuorumButtonStyle.danger,
                    onTap: s.buildDraftNodes.length > 1
                        ? () => s.removeWorkflowNode(node.id)
                        : null,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Flowchart DAG Wiring (dependsOn) + Free Node Granularity + Leader Auto-Prompting
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
            decoration: BoxDecoration(
              color: c.bgApp,
              borderRadius: BorderRadius.circular(QuorumRadius.sm),
              border: Border.all(color: c.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 7,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('上游连线（相同上游将同步并行）',
                        style: TextStyle(
                            fontSize: 11.4,
                            fontWeight: FontWeight.w600,
                            color: c.textSecondary)),
                    QuorumPressable(
                      onTap: () => s.clearNodeDependencies(node),
                      child: QuorumPill(
                        label: node.dependsOn.isEmpty ? '✓ 起点节点（无上游）' : '设为起点',
                        icon: Icons.flag_outlined,
                        bg: node.dependsOn.isEmpty
                            ? c.accentSoft
                            : c.bgSurface,
                        fg: node.dependsOn.isEmpty
                            ? c.accent
                            : c.textSecondary,
                      ),
                    ),
                    if (s.buildDraftNodes.length > 1)
                      for (final up in s.buildDraftNodes)
                        if (up.id != node.id)
                          QuorumPressable(
                            onTap: () => s.toggleNodeDependency(node, up.id),
                            child: QuorumPill(
                              label: up.name,
                              icon: node.dependsOn.contains(up.id)
                                  ? Icons.link_rounded
                                  : Icons.add_link_rounded,
                              bg: node.dependsOn.contains(up.id)
                                  ? c.brandTealSoft
                                  : c.bgSurface,
                              fg: node.dependsOn.contains(up.id)
                                  ? c.brandTeal
                                  : c.textMuted,
                            ),
                          ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 7,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('节点颗粒度',
                        style: TextStyle(
                            fontSize: 11.4,
                            fontWeight: FontWeight.w600,
                            color: c.textSecondary)),
                    QuorumSegmentedControl<String>(
                      value: ['coarse', 'standard', 'fine']
                              .contains(node.granularity)
                          ? node.granularity
                          : 'standard',
                      compact: true,
                      items: const [
                        (value: 'coarse', label: '宏观阶段'),
                        (value: 'standard', label: '标准模块'),
                        (value: 'fine', label: '细粒度任务'),
                      ],
                      onChanged: (g) {
                        node.granularity = g;
                        changed();
                      },
                    ),
                    if (node.kind != 'human_gate' && node.kind != 'leader_plan')
                      _boolChip(
                        c,
                        label: '固定节点也由 Leader 自动撰写提示词',
                        value: node.leaderAuthoredPrompt,
                        onToggle: () {
                          node.leaderAuthoredPrompt =
                              !node.leaderAuthoredPrompt;
                          changed();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          if (node.kind == 'roundtable') ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('参会角色',
                    style: TextStyle(
                        fontSize: 11.8,
                        fontWeight: FontWeight.w600,
                        color: c.textSecondary)),
                for (final m in team)
                  QuorumPressable(
                    onTap: () {
                      if (node.participantRoles.contains(m.roleKey)) {
                        if (node.participantRoles.length > 1) {
                          node.participantRoles.remove(m.roleKey);
                        }
                      } else {
                        node.participantRoles.add(m.roleKey);
                      }
                      changed();
                    },
                    child: QuorumPill(
                      label: m.roleTitle,
                      icon: node.participantRoles.contains(m.roleKey)
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      bg: node.participantRoles.contains(m.roleKey)
                          ? c.brandTealSoft
                          : c.bgSubtle,
                      fg: node.participantRoles.contains(m.roleKey)
                          ? c.brandTeal
                          : c.textMuted,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                QuorumSelect<String>(
                  value: roleOpts.any((o) => o.value == node.synthesizerRole)
                      ? node.synthesizerRole
                      : (roleOpts.isNotEmpty ? roleOpts.first.value : ''),
                  prefixLabel: '拍板官',
                  popoverWidth: 220,
                  options: roleOpts,
                  onChanged: (v) {
                    node.synthesizerRole = v;
                    changed();
                  },
                ),
                QuorumSelect<String>(
                  value: node.consensusMode == 'unanimous'
                      ? 'unanimous'
                      : 'single_pass',
                  prefixLabel: '结束条件',
                  popoverWidth: 210,
                  options: const [
                    QuorumSelectOption(
                      value: 'unanimous',
                      label: '全员同意定案',
                      subtitle: '多轮交替交锋直到全部输出 AGREE',
                    ),
                    QuorumSelectOption(
                      value: 'single_pass',
                      label: '单轮交叉评审',
                      subtitle: '主提案 + 各角色依次补充红线',
                    ),
                  ],
                  onChanged: (v) {
                    node.consensusMode = v;
                    changed();
                  },
                ),
                if (node.consensusMode == 'unanimous')
                  QuorumSelect<int>(
                    value: [0, 2, 4, 6].contains(node.maxRounds)
                        ? node.maxRounds
                        : 4,
                    prefixLabel: '轮次上限',
                    popoverWidth: 150,
                    options: const [
                      QuorumSelectOption(value: 0, label: '不限（最多12轮）'),
                      QuorumSelectOption(value: 2, label: '最多 2 轮'),
                      QuorumSelectOption(value: 4, label: '最多 4 轮'),
                      QuorumSelectOption(value: 6, label: '最多 6 轮'),
                    ],
                    onChanged: (v) {
                      node.maxRounds = v;
                      changed();
                    },
                  ),
                _boolChip(
                  c,
                  label: '圆桌结束后暂停给我看（核对选型与原型）',
                  value: node.pauseForReview,
                  onToggle: () {
                    node.pauseForReview = !node.pauseForReview;
                    changed();
                  },
                ),
              ],
            ),
          ] else if (node.kind == 'leader_plan') ...[
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                QuorumSelect<String>(
                  value: roleOpts.any((o) => o.value == node.assigneeRole)
                      ? node.assigneeRole
                      : (roleOpts.isNotEmpty ? roleOpts.first.value : ''),
                  prefixLabel: '规划角色',
                  popoverWidth: 220,
                  options: roleOpts,
                  onChanged: (v) {
                    node.assigneeRole = v;
                    changed();
                  },
                ),
                _boolChip(
                  c,
                  label: '派工后暂停人工确认（可改派每个模块给谁）',
                  value: node.requireApproval,
                  onToggle: () {
                    node.requireApproval = !node.requireApproval;
                    changed();
                  },
                ),
              ],
            ),
          ] else if (node.kind == 'parallel_dev') ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '自动按上游派工单并发调度对应 Worker；若跳过派工节点，则直接调用：',
                  style: TextStyle(fontSize: 11.8, color: c.textSecondary),
                ),
                for (final m in team)
                  QuorumPressable(
                    onTap: () {
                      if (node.participantRoles.contains(m.roleKey)) {
                        if (node.participantRoles.length > 1) {
                          node.participantRoles.remove(m.roleKey);
                        }
                      } else {
                        node.participantRoles.add(m.roleKey);
                      }
                      changed();
                    },
                    child: QuorumPill(
                      label: m.roleTitle,
                      icon: node.participantRoles.contains(m.roleKey)
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      bg: node.participantRoles.contains(m.roleKey)
                          ? c.brandTealSoft
                          : c.bgSubtle,
                      fg: node.participantRoles.contains(m.roleKey)
                          ? c.brandTeal
                          : c.textMuted,
                    ),
                  ),
              ],
            ),
          ] else if (node.kind == 'agent_step') ...[
            Builder(
              builder: (_) {
                final activeRoles = node.participantRoles.isNotEmpty
                    ? node.participantRoles
                    : (node.assigneeRole.isNotEmpty
                        ? [node.assigneeRole]
                        : <String>[]);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('参与成员（可多选同节点协作）',
                            style: TextStyle(
                                fontSize: 11.8,
                                fontWeight: FontWeight.w600,
                                color: c.textSecondary)),
                        for (final m in team)
                          QuorumPressable(
                            onTap: () {
                              if (node.participantRoles.isEmpty &&
                                  node.assigneeRole.isNotEmpty) {
                                node.participantRoles = [node.assigneeRole];
                              }
                              if (node.participantRoles.contains(m.roleKey)) {
                                if (node.participantRoles.length > 1) {
                                  node.participantRoles.remove(m.roleKey);
                                }
                              } else {
                                node.participantRoles.add(m.roleKey);
                              }
                              if (node.participantRoles.isNotEmpty) {
                                node.assigneeRole = node.participantRoles.first;
                              }
                              changed();
                            },
                            child: QuorumPill(
                              label: m.roleTitle,
                              icon: activeRoles.contains(m.roleKey)
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              bg: activeRoles.contains(m.roleKey)
                                  ? c.brandTealSoft
                                  : c.bgSubtle,
                              fg: activeRoles.contains(m.roleKey)
                                  ? c.brandTeal
                                  : c.textMuted,
                            ),
                          ),
                        QuorumSelect<String>(
                          value: node.permissionMode == 'read-only'
                              ? 'read-only'
                              : 'workspace-write',
                          prefixLabel: '权限',
                          popoverWidth: 160,
                          options: const [
                            QuorumSelectOption(
                                value: 'workspace-write', label: '工作区写入'),
                            QuorumSelectOption(
                                value: 'read-only', label: '只读审查'),
                          ],
                          onChanged: (v) {
                            node.permissionMode = v;
                            changed();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 30,
                      child: TextFormField(
                        key: ValueKey('node-wp-${node.id}'),
                        initialValue: node.workerPrompt,
                        onChanged: (v) {
                          node.workerPrompt = v;
                          changed();
                        },
                        style: TextStyle(fontSize: 12, color: c.textPrimary),
                        decoration: _compactInputDec(
                          c,
                          '专属提示词（可选；留空则由 Leader 自动结合上游圆桌与架构下发）',
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ] else if (node.kind == 'verify_gate') ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('判定条件',
                    style: TextStyle(
                        fontSize: 11.8,
                        fontWeight: FontWeight.w600,
                        color: c.textSecondary)),
                _boolChip(
                  c,
                  label: '静态引用检查',
                  value: node.runStaticChecks,
                  onToggle: () {
                    node.runStaticChecks = !node.runStaticChecks;
                    changed();
                  },
                ),
                _boolChip(
                  c,
                  label: 'AI 质量评分',
                  value: node.useAiJudge,
                  onToggle: () {
                    node.useAiJudge = !node.useAiJudge;
                    changed();
                  },
                ),
                if (node.useAiJudge) ...[
                  QuorumSelect<String>(
                    value: roleOpts.any((o) => o.value == node.assigneeRole)
                        ? node.assigneeRole
                        : (roleOpts.isNotEmpty ? roleOpts.first.value : ''),
                    prefixLabel: '评审角色',
                    popoverWidth: 210,
                    options: roleOpts,
                    onChanged: (v) {
                      node.assigneeRole = v;
                      changed();
                    },
                  ),
                  QuorumSelect<int>(
                    value: [70, 75, 80, 85, 90, 95].contains(node.minScore)
                        ? node.minScore
                        : 85,
                    prefixLabel: '通过门槛',
                    popoverWidth: 130,
                    options: const [
                      QuorumSelectOption(value: 70, label: '≥ 70 分'),
                      QuorumSelectOption(value: 75, label: '≥ 75 分'),
                      QuorumSelectOption(value: 80, label: '≥ 80 分'),
                      QuorumSelectOption(value: 85, label: '≥ 85 分'),
                      QuorumSelectOption(value: 90, label: '≥ 90 分'),
                      QuorumSelectOption(value: 95, label: '≥ 95 分'),
                    ],
                    onChanged: (v) {
                      node.minScore = v;
                      changed();
                    },
                  ),
                ],
                SizedBox(
                  width: 240,
                  height: 28,
                  child: TextFormField(
                    key: ValueKey('verify-cmd-${node.id}'),
                    initialValue: node.shellCommand,
                    onChanged: (v) {
                      node.shellCommand = v;
                      changed();
                    },
                    style: kMonoStyle.copyWith(
                        fontSize: 11.5, color: c.textPrimary),
                    decoration: _compactInputDec(c, '构建/测试命令（可选，空则自动）'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('不通过处理',
                    style: TextStyle(
                        fontSize: 11.8,
                        fontWeight: FontWeight.w600,
                        color: c.warning)),
                QuorumSelect<String>(
                  value: ['by_owner', 'specific_role', 'goto_node', 'stop']
                          .contains(node.failStrategy)
                      ? node.failStrategy
                      : 'by_owner',
                  popoverWidth: 250,
                  options: const [
                    QuorumSelectOption(
                      value: 'by_owner',
                      label: '打回缺陷归属 Worker 修复',
                      subtitle: '按报错文件自动定位负责该模块的成员修复并重验',
                    ),
                    QuorumSelectOption(
                      value: 'specific_role',
                      label: '指定角色统一修复',
                      subtitle: '交由指定修复专员改盘并重新校验',
                    ),
                    QuorumSelectOption(
                      value: 'goto_node',
                      label: '回跳至上游节点重做',
                      subtitle: '携带缺陷报告回跳指定上游节点重新跑通',
                    ),
                    QuorumSelectOption(
                      value: 'stop',
                      label: '停止并输出缺陷报告',
                      subtitle: '不自动返工，直接保留现状交人工处理',
                    ),
                  ],
                  onChanged: (v) {
                    node.failStrategy = v;
                    changed();
                  },
                ),
                if (node.failStrategy == 'specific_role')
                  QuorumSelect<String>(
                    value: roleOpts.any((o) => o.value == node.fixRole)
                        ? node.fixRole
                        : (roleOpts.isNotEmpty ? roleOpts.first.value : ''),
                    prefixLabel: '修改角色',
                    popoverWidth: 210,
                    options: roleOpts,
                    onChanged: (v) {
                      node.fixRole = v;
                      changed();
                    },
                  ),
                if (node.failStrategy == 'goto_node' &&
                    upstreamNodes.isNotEmpty)
                  QuorumSelect<String>(
                    value: upstreamNodes.any((o) => o.value == node.gotoNodeId)
                        ? node.gotoNodeId
                        : upstreamNodes.first.value,
                    prefixLabel: '回跳节点',
                    popoverWidth: 210,
                    options: upstreamNodes,
                    onChanged: (v) {
                      node.gotoNodeId = v;
                      changed();
                    },
                  ),
                if (node.failStrategy != 'stop')
                  QuorumSelect<int>(
                    value: [1, 2, 3, 5].contains(node.maxLoops)
                        ? node.maxLoops
                        : 2,
                    prefixLabel: '最多回环',
                    popoverWidth: 130,
                    options: const [
                      QuorumSelectOption(value: 1, label: '1 轮'),
                      QuorumSelectOption(value: 2, label: '2 轮'),
                      QuorumSelectOption(value: 3, label: '3 轮'),
                      QuorumSelectOption(value: 5, label: '5 轮'),
                    ],
                    onChanged: (v) {
                      node.maxLoops = v;
                      changed();
                    },
                  ),
              ],
            ),
          ] else if (node.kind == 'human_gate') ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (upstreamNodes.isNotEmpty)
                  QuorumSelect<String>(
                    value: upstreamNodes.any((o) => o.value == node.gotoNodeId)
                        ? node.gotoNodeId
                        : upstreamNodes.first.value,
                    prefixLabel: '人工打回至',
                    popoverWidth: 220,
                    options: upstreamNodes,
                    onChanged: (v) {
                      node.gotoNodeId = v;
                      changed();
                    },
                  ),
                Text('运行至此节点时暂停，支持放行或附意见打回指定节点重做。',
                    style: TextStyle(fontSize: 11.8, color: c.textSecondary)),
              ],
            ),
          ],

          const SizedBox(height: 10),
          SizedBox(
            height: 30,
            child: TextFormField(
              key: ValueKey('node-inst-${node.id}'),
              initialValue: node.instruction,
              onChanged: (v) {
                node.instruction = v;
                changed();
              },
              style: TextStyle(fontSize: 12, color: c.textPrimary),
              decoration: _compactInputDec(
                c,
                node.kind == 'agent_step'
                    ? '本节点执行指令（留空默认：核对模块引用并完成联调）'
                    : '节点补充指令（可选，注入给该节点调用的 AI）',
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 2: STANDALONE VISUAL TEAMS STUDIO (TEAM 1 / TEAM 2 / ... + ORG GRAPH)
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildTeamTab(BuildContext context, QuorumColors c, QuorumStore s) {
    final team = s.buildDraftTeam;
    final leaderIdx = team.indexWhere((m) => m.isLeader);
    final effectiveLeaderIdx =
        leaderIdx >= 0 ? leaderIdx : (team.isNotEmpty ? 0 : -1);
    final leader = effectiveLeaderIdx >= 0 ? team[effectiveLeaderIdx] : null;
    final workerEntries = <(int, WishTeamMember)>[
      for (int i = 0; i < team.length; i++)
        if (i != effectiveLeaderIdx) (i, team[i]),
    ];
    final activeTeam = s.activeSavedTeam;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1140),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Header
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('独立团队库与可视化编制',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 3),
                      Text(
                        '自由创建「团队 1 / 团队 2 / 团队 3...」，每支团队独立管理 Leader、Workers、模型与官方插件，工作台一键切换。',
                        style: TextStyle(fontSize: 12, color: c.textSecondary),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (activeTeam != null) ...[
                        QuorumButton(
                          label: '保存修改',
                          icon: Icons.save_outlined,
                          compact: true,
                          style: QuorumButtonStyle.secondary,
                          onTap: () => s.updateActiveSavedTeam(),
                        ),
                        QuorumButton(
                          label: '删除团队',
                          icon: Icons.delete_outline_rounded,
                          compact: true,
                          style: QuorumButtonStyle.danger,
                          onTap: s.savedTeams.length > 1
                              ? () => s.deleteSavedTeam(activeTeam.id)
                              : null,
                        ),
                      ],
                      QuorumButton(
                        label: '+ 新建团队',
                        icon: Icons.group_add_outlined,
                        style: QuorumButtonStyle.primary,
                        compact: true,
                        onTap: () => _openSaveTeamDialog(context, s),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Visual Saved Teams Switcher Strip (Team 1, Team 2, ...)
              if (s.savedTeams.isNotEmpty) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final t in s.savedTeams)
                      QuorumPressable(
                        onTap: () => s.selectSavedTeam(t),
                        scaleDown: 0.985,
                        child: AnimatedContainer(
                          duration: QuorumMotion.fast,
                          width: 218,
                          padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
                          decoration: BoxDecoration(
                            color: s.activeTeamId == t.id
                                ? c.bgSurface
                                : c.bgSidebar,
                            borderRadius:
                                BorderRadius.circular(QuorumRadius.md),
                            border: Border.all(
                              color: s.activeTeamId == t.id
                                  ? c.brandTeal
                                  : c.border,
                              width: s.activeTeamId == t.id ? 1.5 : 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  QuorumStatusDot(
                                    color: s.activeTeamId == t.id
                                        ? c.brandTeal
                                        : c.textMuted,
                                    size: 6.5,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      t.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12.4,
                                        fontWeight: FontWeight.w600,
                                        color: c.textPrimary,
                                      ),
                                    ),
                                  ),
                                  QuorumPill(
                                      label: '${t.members.length}人',
                                      mono: true),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                t.leader != null
                                    ? 'Leader: ${t.leader!.roleTitle}'
                                    : (t.description.isNotEmpty
                                        ? t.description
                                        : '自定义团队'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 10.8, color: c.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],

              // Visual Org-Chart Hierarchy Preview + 1-Click Visual Role Add Strip
              Container(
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
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.hub_outlined,
                                size: 15, color: c.brandTeal),
                            const SizedBox(width: 6),
                            Text(
                              '团队可视化结构 · ${activeTeam?.name ?? '自定义编制'}',
                              style: TextStyle(
                                fontSize: 12.4,
                                fontWeight: FontWeight.w600,
                                color: c.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 5,
                          runSpacing: 5,
                          children: [
                            for (final btn in const [
                              ('frontend', '+ 前端'),
                              ('backend', '+ 后端'),
                              ('designer', '+ 视觉'),
                              ('qa', '+ QA'),
                              ('custom', '+ 自定义'),
                            ])
                              QuorumButton(
                                label: btn.$2,
                                compact: true,
                                style: QuorumButtonStyle.ghost,
                                onTap: () => s.quickAddRoleToTeam(btn.$1),
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (leader != null)
                      Center(
                        child: Column(
                          children: [
                            // Leader Hero Badge with AI-chan Standing Portrait (when Theater Mode is on)
                            Builder(
                              builder: (ctx) {
                                final lp = AiChanRegistry.forMember(leader,
                                    team: team);
                                final ltint = lp.accentFor(ctx);
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: ltint.withValues(alpha: 0.09),
                                    borderRadius: BorderRadius.circular(
                                        QuorumRadius.md),
                                    border: Border.all(
                                        color: ltint.withValues(alpha: 0.42)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (s.aiChanTheaterMode) ...[
                                        AiChanStandPortrait(
                                            profile: lp, height: 64),
                                        const SizedBox(width: 10),
                                      ] else ...[
                                        Icon(Icons.workspace_premium_rounded,
                                            size: 16, color: ltint),
                                        const SizedBox(width: 6),
                                      ],
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                'Leader · ${leader.roleTitle}',
                                                style: TextStyle(
                                                    fontSize:
                                                        QuorumType.control,
                                                    fontWeight: FontWeight.w700,
                                                    color: ltint),
                                              ),
                                              if (s.aiChanTheaterMode) ...[
                                                const SizedBox(width: 6),
                                                QuorumPill(
                                                  label: lp.name,
                                                  bg: ltint.withValues(
                                                      alpha: 0.14),
                                                  fg: ltint,
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${leader.providerId}${leader.model.isNotEmpty ? ' / ${leader.model}' : ''}',
                                            style: kMonoStyle.copyWith(
                                                fontSize: QuorumType.badge,
                                                color: c.textSecondary),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                            if (workerEntries.isNotEmpty) ...[
                              Container(
                                  width: 1.5,
                                  height: 14,
                                  color: c.borderFocus),
                              Container(
                                  width: (workerEntries.length * 165.0)
                                      .clamp(140.0, 780.0),
                                  height: 1.5,
                                  color: c.borderFocus),
                              const SizedBox(height: 10),
                              Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  for (final entry in workerEntries)
                                    Builder(
                                      builder: (ctx) {
                                        final wp = AiChanRegistry.forMember(
                                            entry.$2,
                                            team: team);
                                        final wtint = wp.accentFor(ctx);
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: c.bgApp,
                                            borderRadius: BorderRadius.circular(
                                                QuorumRadius.md),
                                            border: Border.all(
                                              color: s.aiChanTheaterMode
                                                  ? wtint.withValues(alpha: 0.3)
                                                  : c.border,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (s.aiChanTheaterMode) ...[
                                                AiChanAvatar(
                                                  profile: wp,
                                                  mood: AiChanMood.calm,
                                                  size: 36,
                                                ),
                                                const SizedBox(width: 9),
                                              ] else ...[
                                                Container(
                                                  width: 7,
                                                  height: 7,
                                                  decoration: BoxDecoration(
                                                    color: _parseHex(
                                                        entry.$2.color,
                                                        c.brandTeal),
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                                const SizedBox(width: 7),
                                              ],
                                              Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        entry.$2.roleTitle,
                                                        style: TextStyle(
                                                          fontSize: QuorumType
                                                              .caption,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: c.textPrimary,
                                                        ),
                                                      ),
                                                      if (s.aiChanTheaterMode) ...[
                                                        const SizedBox(
                                                            width: 5),
                                                        Text(
                                                          wp.name,
                                                          style: TextStyle(
                                                            fontSize:
                                                                QuorumType
                                                                    .badge,
                                                            fontWeight:
                                                                FontWeight.w500,
                                                            color: wtint,
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                  const SizedBox(height: 1),
                                                  Text(
                                                    entry.$2.model.isNotEmpty
                                                        ? entry.$2.model
                                                        : entry.$2.providerId,
                                                    style: kMonoStyle.copyWith(
                                                        fontSize:
                                                            QuorumType.badge,
                                                        color: c.textMuted),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Tier 1: Leader Card
              if (leader != null)
                Container(
                  decoration: BoxDecoration(
                    color: c.bgSurface,
                    borderRadius: BorderRadius.circular(QuorumRadius.md),
                    border: Border.all(color: c.borderFocus),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: c.inkBtn,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text('LEADER',
                                      style: kMonoStyle.copyWith(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: c.inkBtnFg)),
                                ),
                                const SizedBox(width: 8),
                                Text('总控指挥官',
                                    style: TextStyle(
                                        fontSize: 12.8,
                                        fontWeight: FontWeight.w600,
                                        color: c.textPrimary)),
                              ],
                            ),
                            Text('拆解需求 · 分配任务给 Workers · 主持圆桌拍板',
                                style: TextStyle(
                                    fontSize: 11.4, color: c.textMuted)),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: c.border),
                      _buildMemberRow(
                        context,
                        c,
                        s,
                        leader,
                        effectiveLeaderIdx,
                        isLeaderRow: true,
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 12),

              // Tier 2: Workers Pool
              Container(
                decoration: BoxDecoration(
                  color: c.bgSurface,
                  borderRadius: BorderRadius.circular(QuorumRadius.md),
                  border: Border.all(color: c.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                      child: Row(
                        children: [
                          Text('执行成员池（Workers）',
                              style: TextStyle(
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.w600,
                                  color: c.textPrimary)),
                          const SizedBox(width: 8),
                          QuorumPill(label: '${workerEntries.length} 位执行者'),
                        ],
                      ),
                    ),
                    for (final entry in workerEntries) ...[
                      Divider(height: 1, color: c.border),
                      _buildMemberRow(
                        context,
                        c,
                        s,
                        entry.$2,
                        entry.$1,
                        isLeaderRow: false,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMemberRow(
    BuildContext context,
    QuorumColors c,
    QuorumStore s,
    WishTeamMember m,
    int index, {
    required bool isLeaderRow,
  }) {
    void changed() {
      s.scheduleSaveProjectConfig();
      s.touch();
    }

    final prov = s.findProvider(m.providerId);
    final engineOpts = s.buildEngineSelectOptions(c);
    final modelOpts = s.buildModelSelectOptions(m.providerId);
    final effortOpts = s.buildEffortSelectOptions(m.providerId, m.model);
    final dotColor = _parseHex(m.color, isLeaderRow ? c.inkBtn : c.brandTeal);
    final isCli = prov?.isCli ?? true;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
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
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  SizedBox(
                    width: 148,
                    height: 27,
                    child: TextFormField(
                      key: ValueKey('role-${m.roleKey}-$index'),
                      initialValue: m.roleTitle,
                      onChanged: (v) {
                        m.roleTitle = v;
                        changed();
                      },
                      style: TextStyle(
                          fontSize: 12.2,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary),
                      decoration: _compactInputDec(c, '角色名称'),
                    ),
                  ),
                  QuorumPill(
                    label: isCli ? 'CLI' : 'HTTP API',
                    bg: isCli ? c.bgSubtle : c.accentSoft,
                    fg: isCli ? c.textSecondary : c.accent,
                    mono: true,
                  ),
                  if (prov != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        QuorumStatusDot(
                            color: statusColorFor(prov.onlineStatus, c),
                            size: 6),
                        const SizedBox(width: 5),
                        Text(
                          prov.usable
                              ? '立即可用${prov.quotaSummary.isNotEmpty ? ' · ${prov.quotaSummary}' : ''}'
                              : onlineStatusLabel(prov.onlineStatus),
                          style: TextStyle(
                            fontSize: 11.2,
                            color: prov.usable ? c.textSecondary : c.warning,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!isLeaderRow)
                    QuorumButton(
                      label: '设为 Leader',
                      compact: true,
                      style: QuorumButtonStyle.ghost,
                      onTap: () => s.setBuildLeader(index),
                    ),
                  QuorumButton(
                    label: '职责契约',
                    icon: Icons.tune_rounded,
                    compact: true,
                    style: QuorumButtonStyle.ghost,
                    onTap: () => _openRoleContractDialog(context, s, m),
                  ),
                  if (!isLeaderRow && s.buildDraftTeam.length > 2)
                    QuorumPressable(
                      onTap: () {
                        s.buildDraftTeam.removeAt(index);
                        s.ensureSingleBuildLeader();
                        changed();
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.close_rounded,
                            size: 15, color: c.textMuted),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              QuorumSelect<String>(
                value: m.providerId,
                width: 204,
                popoverWidth: 320,
                searchable: true,
                secondaryToggleLabel: '展开未就绪 CLI / API',
                options: engineOpts,
                onChanged: (nextId) {
                  final np = s.findProvider(nextId);
                  m.providerId = nextId;
                  m.model = np?.defaultModel ??
                      (np?.cleanModels.isNotEmpty == true
                          ? np!.cleanModels.first.slug
                          : '');
                  m.effort = np?.defaultEffortForModel(m.model) ?? '';
                  m.selectedPlugins.clear();
                  changed();
                },
              ),
              QuorumSelect<String>(
                value: modelOpts.any((o) => o.value == m.model) ? m.model : '',
                width: 168,
                popoverWidth: 240,
                options: modelOpts,
                onChanged: (slug) {
                  m.model = slug;
                  m.effort = prov?.defaultEffortForModel(slug) ?? m.effort;
                  changed();
                },
              ),
              QuorumSelect<String>(
                value:
                    effortOpts.any((o) => o.value == m.effort) ? m.effort : '',
                prefixLabel: '强度',
                width: 96,
                popoverWidth: 135,
                options: effortOpts,
                onChanged: (v) {
                  m.effort = v;
                  changed();
                },
              ),
              if (isCli) ...[
                QuorumSelect<String>(
                  value: m.permissionMode,
                  width: 78,
                  popoverWidth: 140,
                  options: const [
                    QuorumSelectOption(value: 'workspace-write', label: '写入'),
                    QuorumSelectOption(value: 'read-only', label: '只读'),
                    QuorumSelectOption(value: 'full-access', label: '完全'),
                  ],
                  onChanged: (v) {
                    m.permissionMode = v;
                    changed();
                  },
                ),
                QuorumPluginPicker(
                  enabled: m.enablePlugins,
                  availablePlugins: prov?.enabledPlugins ?? const [],
                  selectedPlugins: m.selectedPlugins,
                  onChanged: (en, sel) {
                    m.enablePlugins = en;
                    m.selectedPlugins = sel;
                    changed();
                  },
                ),
              ] else
                QuorumPill(
                  label: 'HTTP 纯模型',
                  icon: Icons.cloud_outlined,
                  bg: c.bgSubtle,
                  fg: c.textSecondary,
                ),
            ],
          ),
          if (m.responsibility.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            QuorumPressable(
              onTap: () => _openRoleContractDialog(context, s, m),
              scaleDown: 0.995,
              child: Text(
                '职责：${m.responsibility.trim()}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.4, color: c.textMuted),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // TAB 5: GENERAL & APPEARANCE
  // ═══════════════════════════════════════════════════════════════════════════

  Widget _buildGeneralTab(
      BuildContext context, QuorumColors c, QuorumStore s) {
    final proj = s.activeProject;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('常规与外观', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: c.bgSurface,
                  borderRadius: BorderRadius.circular(QuorumRadius.md),
                  border: Border.all(color: c.border),
                ),
                child: Column(
                  children: [
                    _settingRow(
                      c,
                      title: '界面外观',
                      subtitle: '切换浅色或深色主题',
                      trailing: QuorumSegmentedControl<ThemeMode>(
                        value: s.themeMode,
                        compact: true,
                        items: const [
                          (value: ThemeMode.light, label: '浅色'),
                          (value: ThemeMode.dark, label: '深色'),
                        ],
                        onChanged: (m) {
                          if (m != s.themeMode) s.toggleTheme();
                        },
                      ),
                    ),
                    Divider(height: 22, color: c.border),
                    _settingRow(
                      c,
                      title: 'AI 娘立绘剧场模式',
                      subtitle:
                          '在圆桌会议、DAG 工作流与团队编制中展示 AI 娘立绘、实时表情差分与消息飞行光束',
                      trailing: QuorumSegmentedControl<bool>(
                        value: s.aiChanTheaterMode,
                        compact: true,
                        items: const [
                          (value: true, label: '立绘剧场'),
                          (value: false, label: '极简模式'),
                        ],
                        onChanged: (v) {
                          if (v != s.aiChanTheaterMode) {
                            s.toggleAiChanTheaterMode();
                          }
                        },
                      ),
                    ),
                    Divider(height: 22, color: c.border),
                    _settingRow(
                      c,
                      title: '默认交付目录模式',
                      subtitle: '启动新任务时的默认代码落盘方式',
                      trailing: QuorumSelect<String>(
                        value: s.buildTargetMode,
                        popoverWidth: 220,
                        options: const [
                          QuorumSelectOption(
                              value: 'new_dir', label: '新建独立目录'),
                          QuorumSelectOption(
                              value: 'worktree', label: 'Git Worktree 隔离'),
                          QuorumSelectOption(
                              value: 'current_dir', label: '当前项目目录'),
                        ],
                        onChanged: (v) {
                          s.buildTargetMode = v;
                          s.touch();
                        },
                      ),
                    ),
                    Divider(height: 22, color: c.border),
                    _settingRow(
                      c,
                      title: '当前项目工作区',
                      subtitle: proj?.path ?? '未选择项目目录',
                      trailing: QuorumButton(
                        label: '打开目录',
                        icon: Icons.folder_open_outlined,
                        compact: true,
                        onTap: proj == null
                            ? null
                            : () => s.api.openFolder(proj.path),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: c.bgSurface,
                  borderRadius: BorderRadius.circular(QuorumRadius.md),
                  border: Border.all(color: c.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('AI 娘角色素材致谢与许可',
                        style: TextStyle(
                            fontSize: QuorumType.control,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary)),
                    const SizedBox(height: 4),
                    Text(
                      '内置 AI 娘立绘与表情差分整理自开源项目 lmy414/ai-chan-sheets（原始角色设定主要来自 ZipZipPipe / 胖次狐），遵循 CC BY-NC-SA 4.0 非商业共享协议。英数字体采用 Geist（SIL OFL）。',
                      style: TextStyle(
                          fontSize: QuorumType.caption,
                          height: 1.55,
                          color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settingRow(
    QuorumColors c, {
    required String title,
    required String subtitle,
    required Widget trailing,
  }) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary)),
              const SizedBox(height: 2),
              Text(subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.8, color: c.textSecondary)),
            ],
          ),
        ),
        const SizedBox(width: 12),
        trailing,
      ],
    );
  }

  Future<void> _openRoleContractDialog(
      BuildContext context, QuorumStore s, WishTeamMember m) async {
    final respCtrl = TextEditingController(text: m.responsibility);
    final delivCtrl = TextEditingController(text: m.deliverables);
    final pathCtrl = TextEditingController(text: m.ownedPaths.join(', '));
    final sysCtrl = TextEditingController(text: m.systemPrompt);

    await showQuorumDialog<void>(
      context: context,
      builder: (ctx) {
        final c = ctx.qc;
        return Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 500,
              margin: const EdgeInsets.all(24),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: c.bgSurface,
                borderRadius: BorderRadius.circular(QuorumRadius.lg),
                border: Border.all(color: c.borderStrong),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('职责契约 · ${m.roleTitle}',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary)),
                  const SizedBox(height: 12),
                  _dialogField(c, '核心职责边界', respCtrl, maxLines: 2),
                  const SizedBox(height: 9),
                  _dialogField(c, '预期交付成果', delivCtrl, maxLines: 2),
                  const SizedBox(height: 9),
                  _dialogField(c, '管辖文件路径（逗号分隔，避免并行写冲突）', pathCtrl),
                  const SizedBox(height: 9),
                  _dialogField(c, '补充系统指令（可选）', sysCtrl, maxLines: 2),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      QuorumButton(
                          label: '取消',
                          compact: true,
                          onTap: () => Navigator.of(ctx).pop()),
                      const SizedBox(width: 8),
                      QuorumButton(
                        label: '保存契约',
                        style: QuorumButtonStyle.primary,
                        compact: true,
                        onTap: () {
                          m.responsibility = respCtrl.text.trim();
                          m.deliverables = delivCtrl.text.trim();
                          m.ownedPaths = pathCtrl.text
                              .split(',')
                              .map((e) => e.trim())
                              .where((e) => e.isNotEmpty)
                              .toList();
                          m.systemPrompt = sysCtrl.text.trim();
                          s.scheduleSaveProjectConfig();
                          s.touch();
                          Navigator.of(ctx).pop();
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
  }

  Widget _boolChip(
    QuorumColors c, {
    required String label,
    required bool value,
    required VoidCallback onToggle,
  }) {
    return QuorumPressable(
      onTap: onToggle,
      child: QuorumPill(
        label: label,
        icon: value
            ? Icons.check_box_rounded
            : Icons.check_box_outline_blank_rounded,
        bg: value ? c.brandTealSoft : c.bgSubtle,
        fg: value ? c.brandTeal : c.textSecondary,
      ),
    );
  }

  Widget _dialogField(
    QuorumColors c,
    String label,
    TextEditingController ctrl, {
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: c.textSecondary)),
        const SizedBox(height: 4),
        TextField(
          controller: ctrl,
          maxLines: maxLines,
          style: TextStyle(fontSize: 12.2, color: c.textPrimary),
          decoration: InputDecoration(
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            filled: true,
            fillColor: c.bgApp,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(QuorumRadius.sm),
              borderSide: BorderSide(color: c.borderStrong),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(QuorumRadius.sm),
              borderSide: BorderSide(color: c.borderStrong),
            ),
          ),
        ),
      ],
    );
  }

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

  Widget _quickNodeChip(
    QuorumColors c,
    String label,
    IconData icon,
    VoidCallback onTap, {
    bool highlight = false,
  }) {
    return QuorumPressable(
      onTap: onTap,
      scaleDown: 0.965,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: highlight ? c.brandTealSoft : c.bgApp,
          borderRadius: BorderRadius.circular(QuorumRadius.sm),
          border: Border.all(
            color: highlight
                ? c.brandTeal.withValues(alpha: 0.45)
                : c.borderStrong,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 13, color: highlight ? c.brandTeal : c.textSecondary),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.4,
                fontWeight: FontWeight.w500,
                color: highlight ? c.brandTeal : c.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openCreateNodeDialog(
      BuildContext context, QuorumStore s) async {
    final nameCtrl = TextEditingController();
    final promptCtrl = TextEditingController();
    String kind = 'agent_step';
    String granularity = 'standard';
    bool leaderAutoPrompt = true;

    final selectedNode = s.buildDraftNodes
            .where((n) => n.id == s.selectedDraftNodeId)
            .firstOrNull ??
        (s.buildDraftNodes.isNotEmpty ? s.buildDraftNodes.last : null);
    // Attach strategy: 'after' | 'parallel' | 'root' | 'custom'
    String attachMode = selectedNode != null ? 'after' : 'root';
    final customDeps = <String>{
      if (selectedNode != null) selectedNode.id,
    };
    final defaultWorker = s.buildDraftTeam
            .where((m) => !m.isLeader)
            .firstOrNull
            ?.roleKey ??
        (s.buildDraftTeam.isNotEmpty ? s.buildDraftTeam.first.roleKey : 'coder');
    final pickedRoles = <String>{defaultWorker};

    await showQuorumDialog<void>(
      context: context,
      builder: (ctx) {
        final c = ctx.qc;
        return StatefulBuilder(
          builder: (ctx, setDlg) => Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: 540,
                margin: const EdgeInsets.all(24),
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: c.bgSurface,
                  borderRadius: BorderRadius.circular(QuorumRadius.lg),
                  border: Border.all(color: c.borderStrong),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('新建自定义节点',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: c.textPrimary)),
                      const SizedBox(height: 4),
                      Text(
                        '自由定义节点名称、类型、上下游连接（串行/并行/独立起点）、颗粒度与执行成员。',
                        style:
                            TextStyle(fontSize: 11.8, color: c.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      _dialogField(c, '节点名称（例如：前端页面开发、后端接口联调、安全审查）',
                          nameCtrl,
                          maxLines: 1),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          QuorumSelect<String>(
                            value: kind,
                            prefixLabel: '节点类型',
                            popoverWidth: 230,
                            options: const [
                              QuorumSelectOption(
                                  value: 'agent_step', label: '专员/多人协作'),
                              QuorumSelectOption(
                                  value: 'roundtable', label: '圆桌共议'),
                              QuorumSelectOption(
                                  value: 'leader_plan', label: 'Leader 拆解派工'),
                              QuorumSelectOption(
                                  value: 'parallel_dev', label: '并行模块开发'),
                              QuorumSelectOption(
                                  value: 'verify_gate', label: '质量检验与回环'),
                              QuorumSelectOption(
                                  value: 'human_gate', label: '人工审阅闸门'),
                            ],
                            onChanged: (v) => setDlg(() {
                              kind = v;
                              if (v == 'roundtable') {
                                pickedRoles
                                  ..clear()
                                  ..addAll(
                                      s.buildDraftTeam.map((m) => m.roleKey));
                              }
                            }),
                          ),
                          QuorumSegmentedControl<String>(
                            value: granularity,
                            compact: true,
                            items: const [
                              (value: 'coarse', label: '宏观阶段'),
                              (value: 'standard', label: '标准模块'),
                              (value: 'fine', label: '细粒度'),
                            ],
                            onChanged: (g) => setDlg(() => granularity = g),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text('接入流程图位置',
                          style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: c.textSecondary)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (selectedNode != null) ...[
                            _choiceChip(
                              c,
                              '接在「${selectedNode.name}」后',
                              attachMode == 'after',
                              () => setDlg(() => attachMode = 'after'),
                            ),
                            _choiceChip(
                              c,
                              '与「${selectedNode.name}」同步并行',
                              attachMode == 'parallel',
                              () => setDlg(() => attachMode = 'parallel'),
                            ),
                          ],
                          _choiceChip(
                            c,
                            '独立起点（无上游）',
                            attachMode == 'root',
                            () => setDlg(() => attachMode = 'root'),
                          ),
                          if (s.buildDraftNodes.isNotEmpty)
                            _choiceChip(
                              c,
                              '自由多选上游连线',
                              attachMode == 'custom',
                              () => setDlg(() => attachMode = 'custom'),
                            ),
                        ],
                      ),
                      if (attachMode == 'custom') ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final up in s.buildDraftNodes)
                              QuorumPressable(
                                onTap: () => setDlg(() {
                                  if (customDeps.contains(up.id)) {
                                    customDeps.remove(up.id);
                                  } else {
                                    customDeps.add(up.id);
                                  }
                                }),
                                child: QuorumPill(
                                  label: up.name,
                                  icon: customDeps.contains(up.id)
                                      ? Icons.link_rounded
                                      : Icons.add_link_rounded,
                                  bg: customDeps.contains(up.id)
                                      ? c.brandTealSoft
                                      : c.bgApp,
                                  fg: customDeps.contains(up.id)
                                      ? c.brandTeal
                                      : c.textMuted,
                                ),
                              ),
                          ],
                        ),
                      ],
                      if (s.buildDraftTeam.isNotEmpty &&
                          kind != 'human_gate' &&
                          kind != 'leader_plan') ...[
                        const SizedBox(height: 10),
                        Text('参与/负责成员（可多选同节点协作）',
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: c.textSecondary)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final m in s.buildDraftTeam)
                              QuorumPressable(
                                onTap: () => setDlg(() {
                                  if (pickedRoles.contains(m.roleKey)) {
                                    if (pickedRoles.length > 1) {
                                      pickedRoles.remove(m.roleKey);
                                    }
                                  } else {
                                    pickedRoles.add(m.roleKey);
                                  }
                                }),
                                child: QuorumPill(
                                  label: m.roleTitle,
                                  icon: pickedRoles.contains(m.roleKey)
                                      ? Icons.check_circle_rounded
                                      : Icons.radio_button_unchecked_rounded,
                                  bg: pickedRoles.contains(m.roleKey)
                                      ? c.brandTealSoft
                                      : c.bgApp,
                                  fg: pickedRoles.contains(m.roleKey)
                                      ? c.brandTeal
                                      : c.textMuted,
                                ),
                              ),
                          ],
                        ),
                      ],
                      if (kind != 'human_gate' && kind != 'leader_plan') ...[
                        const SizedBox(height: 10),
                        _boolChip(
                          c,
                          label: '留空提示词时由 Leader 自动撰写本节点专属提示词',
                          value: leaderAutoPrompt,
                          onToggle: () => setDlg(
                              () => leaderAutoPrompt = !leaderAutoPrompt),
                        ),
                        const SizedBox(height: 8),
                        _dialogField(
                            c, '节点专属提示词 / 指令（可选，留空由 Leader 自动撰写）', promptCtrl,
                            maxLines: 3),
                      ],
                      const SizedBox(height: 14),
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
                            label: '添加到画布',
                            icon: Icons.add_rounded,
                            style: QuorumButtonStyle.primary,
                            compact: true,
                            onTap: () {
                              final deps = switch (attachMode) {
                                'after' when selectedNode != null => [
                                    selectedNode.id
                                  ],
                                'parallel' when selectedNode != null =>
                                  List<String>.from(selectedNode.dependsOn),
                                'custom' => customDeps.toList(),
                                _ => <String>[],
                              };
                              s.addCustomWorkflowNode(
                                name: nameCtrl.text,
                                kind: kind,
                                dependsOn: deps,
                                granularity: granularity,
                                participantRoles: pickedRoles.toList(),
                                assigneeRole: pickedRoles.isNotEmpty
                                    ? pickedRoles.first
                                    : '',
                                workerPrompt: promptCtrl.text,
                                leaderAuthoredPrompt: leaderAutoPrompt,
                              );
                              Navigator.of(ctx).pop();
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    nameCtrl.dispose();
    promptCtrl.dispose();
  }

  Widget _choiceChip(
      QuorumColors c, String label, bool selected, VoidCallback onTap) {
    return QuorumPressable(
      onTap: onTap,
      child: QuorumPill(
        label: label,
        bg: selected ? c.brandTealSoft : c.bgApp,
        fg: selected ? c.brandTeal : c.textSecondary,
      ),
    );
  }

  Future<void> _openSaveTeamDialog(BuildContext context, QuorumStore s) async {
    final nextNum = s.savedTeams.length + 1;
    final nameCtrl = TextEditingController(text: '团队 $nextNum · 自定义战队');
    final descCtrl = TextEditingController();
    await showQuorumDialog<void>(
      context: context,
      builder: (ctx) {
        final c = ctx.qc;
        return Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 440,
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
                  Text('保存为独立团队',
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary)),
                  const SizedBox(height: 4),
                  Text('保存后可在工作台与设置中自由切换「团队 1 / 团队 2 / 团队 $nextNum」。',
                      style: TextStyle(fontSize: 11.8, color: c.textSecondary)),
                  const SizedBox(height: 12),
                  _dialogField(c, '团队名称', nameCtrl, maxLines: 1),
                  const SizedBox(height: 10),
                  _dialogField(c, '团队定位说明（可选）', descCtrl, maxLines: 2),
                  const SizedBox(height: 14),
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
                        label: '创建团队',
                        icon: Icons.check_rounded,
                        style: QuorumButtonStyle.primary,
                        compact: true,
                        onTap: () async {
                          final saved = await s.saveCurrentAsNewTeam(
                            name: nameCtrl.text,
                            description: descCtrl.text,
                          );
                          if (saved != null && ctx.mounted) {
                            Navigator.of(ctx).pop();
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
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  Future<void> _openSaveWorkflowDialog(
      BuildContext context, QuorumStore s) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    await showQuorumDialog<void>(
      context: context,
      builder: (ctx) {
        final c = ctx.qc;
        return Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 440,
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
                  Text('保存为自定义工作流',
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary)),
                  const SizedBox(height: 4),
                  Text('保存后可随时在工作台「流程」下拉菜单中一键切换调用。',
                      style: TextStyle(fontSize: 11.8, color: c.textSecondary)),
                  const SizedBox(height: 12),
                  _dialogField(c, '工作流名称', nameCtrl, maxLines: 1),
                  const SizedBox(height: 10),
                  _dialogField(c, '适用场景说明（可选）', descCtrl, maxLines: 2),
                  const SizedBox(height: 14),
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
                        label: '保存工作流',
                        icon: Icons.check_rounded,
                        style: QuorumButtonStyle.primary,
                        compact: true,
                        onTap: () async {
                          final saved = await s.saveCurrentAsNewWorkflow(
                            name: nameCtrl.text,
                            description: descCtrl.text,
                          );
                          if (saved != null && ctx.mounted) {
                            Navigator.of(ctx).pop();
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
    nameCtrl.dispose();
    descCtrl.dispose();
  }

  Color _parseHex(String hex, Color fallback) {
    final cleaned = hex.replaceFirst('#', '').trim();
    if (cleaned.length == 6) {
      final v = int.tryParse('FF$cleaned', radix: 16);
      if (v != null) return Color(v);
    }
    return fallback;
  }
}

// ─── Shared Workflow Node Metadata Helpers (reused by WorkbenchScreen) ───────

({Color color, Color soft, IconData icon, String shortLabel}) workflowNodeMeta(
    QuorumColors c, String kind) {
  return switch (kind) {
    'roundtable' => (
        color: c.accent,
        soft: c.accentSoft,
        icon: Icons.groups_outlined,
        shortLabel: '圆桌共议',
      ),
    'leader_plan' => (
        color: c.inkBtn,
        soft: c.bgSubtle,
        icon: Icons.architecture_rounded,
        shortLabel: 'Leader 派工',
      ),
    'parallel_dev' => (
        color: c.brandTeal,
        soft: c.brandTealSoft,
        icon: Icons.layers_outlined,
        shortLabel: '并行开发',
      ),
    'verify_gate' => (
        color: c.warning,
        soft: c.warningSoft,
        icon: Icons.verified_outlined,
        shortLabel: '检验回环',
      ),
    'human_gate' => (
        color: c.danger,
        soft: c.dangerSoft,
        icon: Icons.front_hand_outlined,
        shortLabel: '人工闸门',
      ),
    _ => (
        color: c.success,
        soft: c.successSoft,
        icon: Icons.precision_manufacturing_outlined,
        shortLabel: '专员执行',
      ),
  };
}

String _roleTitleLookup(List<WishTeamMember> team, String key) {
  for (final m in team) {
    if (m.roleKey == key) return m.roleTitle;
  }
  return key.isEmpty ? '默认角色' : key;
}

String describeWorkflowNodeActors(
    WishWorkflowNode n, List<WishTeamMember> team) {
  return switch (n.kind) {
    'roundtable' =>
      '${n.participantRoles.isEmpty ? team.length : n.participantRoles.length} 人 · ${n.consensusMode == 'unanimous' ? '全员同意定案' : '单轮交叉评审'}${n.pauseForReview ? ' · 完后给用户看' : ''}',
    'leader_plan' =>
      '${_roleTitleLookup(team, n.assigneeRole)}${n.requireApproval ? ' · 含人工确认' : ''}',
    'parallel_dev' => '按派工单并行调度 Workers',
    'verify_gate' =>
      '${n.useAiJudge ? '${_roleTitleLookup(team, n.assigneeRole)} ≥${n.minScore}分' : '静态+命令校验'}${n.shellCommand.isNotEmpty ? ' · 命令' : ''}',
    'human_gate' => '人工放行或附意见打回',
    _ => n.participantRoles.length > 1
        ? '${n.participantRoles.map((rk) => _roleTitleLookup(team, rk)).join(' + ')} · 协作'
        : '${_roleTitleLookup(team, n.participantRoles.isNotEmpty ? n.participantRoles.first : n.assigneeRole)} · ${n.permissionMode == 'read-only' ? '只读' : '写入'}',
  };
}

String describeWorkflowNodeRouting(
  WishWorkflowNode n,
  List<WishTeamMember> team,
  List<WishWorkflowNode> allNodes,
) {
  if (n.kind == 'verify_gate') {
    if (n.failStrategy == 'stop') return '未过则停止交人工';
    final target = switch (n.failStrategy) {
      'specific_role' => '指定「${_roleTitleLookup(team, n.fixRole)}」修',
      'goto_node' =>
        '回跳「${allNodes.where((x) => x.id == n.gotoNodeId).firstOrNull?.name ?? '上游节点'}」',
      _ => '打回归属 Worker 修',
    };
    return '不通过(≤${n.maxLoops}轮) → $target';
  }
  if (n.kind == 'human_gate') {
    final target = allNodes
            .where((x) => x.id == n.gotoNodeId)
            .firstOrNull
            ?.name ??
        '上游节点';
    return '打回 → 回跳「$target」';
  }
  return '';
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'models/quorum_models.dart';
import 'screens/settings_screen.dart';
import 'screens/workbench_screen.dart';
import 'services/window_bridge.dart';
import 'state/quorum_store.dart';
import 'theme/quorum_theme.dart';
import 'widgets/command_palette.dart';
import 'widgets/emil_motion.dart';
import 'widgets/engineering_drawer.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const QuorumApp());
}

class QuorumApp extends StatefulWidget {
  const QuorumApp({super.key});

  @override
  State<QuorumApp> createState() => _QuorumAppState();
}

class _QuorumAppState extends State<QuorumApp> {
  final QuorumStore _store = QuorumStore();

  @override
  void initState() {
    super.initState();
    _store.init();
  }

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        return MaterialApp(
          title: 'Quorum — 多 AI 共议与协同研发桌面端',
          debugShowCheckedModeBanner: false,
          themeMode: _store.themeMode,
          theme: buildQuorumTheme(Brightness.light),
          darkTheme: buildQuorumTheme(Brightness.dark),
          home: QuorumShell(store: _store),
        );
      },
    );
  }
}

class QuorumShell extends StatefulWidget {
  const QuorumShell({super.key, required this.store});

  final QuorumStore store;

  @override
  State<QuorumShell> createState() => _QuorumShellState();
}

class _QuorumShellState extends State<QuorumShell> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    final c = context.qc;

    if (s.booting) {
      return Scaffold(
        backgroundColor: c.bgApp,
        body: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const QuorumLogoMark(size: 54),
                  const SizedBox(height: 16),
                  Text('Quorum',
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: c.textPrimary)),
                  const SizedBox(height: 8),
                  Text('正在初始化工作台并探测本机 AI CLI...',
                      style: TextStyle(fontSize: 12.5, color: c.textSecondary)),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: 140,
                    child: LinearProgressIndicator(
                      minHeight: 2.5,
                      borderRadius: BorderRadius.circular(4),
                      color: c.brandTeal,
                      backgroundColor: c.border,
                    ),
                  ),
                ],
              ),
            ),
            if (DesktopWindowBridge.isDesktopHost)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 40,
                child: Row(
                  children: [
                    Expanded(child: _WindowDragRegion(child: SizedBox.expand())),
                    _Win11CaptionButtons(),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    if (s.bootError != null) {
      return Scaffold(
        backgroundColor: c.bgApp,
        body: Stack(
          children: [
            Center(
              child: Container(
                width: 480,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: c.bgSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: c.borderStrong),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const QuorumLogoMark(size: 36),
                    const SizedBox(height: 14),
                    Text('连接本地 Rust 调度引擎失败',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary)),
                    const SizedBox(height: 8),
                    SelectableText(s.bootError!,
                        style:
                            kMonoStyle.copyWith(fontSize: 12, color: c.danger)),
                    const SizedBox(height: 16),
                    QuorumButton(
                      label: '重试连接',
                      icon: Icons.refresh_rounded,
                      style: QuorumButtonStyle.primary,
                      onTap: s.init,
                    ),
                  ],
                ),
              ),
            ),
            if (DesktopWindowBridge.isDesktopHost)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 40,
                child: Row(
                  children: [
                    Expanded(child: _WindowDragRegion(child: SizedBox.expand())),
                    _Win11CaptionButtons(),
                  ],
                ),
              ),
          ],
        ),
      );
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            showQuorumCommandPalette(context, s),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          // Orca-inspired unified Shell Frame background: rail, sidebar, and header sit flush on bgRail,
          // while the primary workspace rises as one crisp rounded hairline Shell Card.
          backgroundColor: c.bgRail,
          body: Stack(
            children: [
              Row(
                children: [
                  _buildLeftRail(context, c, s),
                  _buildFleetSidebar(context, c, s),
                  Expanded(
                    child: Column(
                      children: [
                        _buildTopbar(context, c, s),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(6, 0, 8, 8),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: c.bgApp,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: c.border),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(child: _buildMainView(s)),
                                    EngineeringDrawer(store: s),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              // Sonner-inspired Stacked Bottom-Right Toast Overlay
              Positioned(
                right: 18,
                bottom: 18,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: s.toasts
                      .map((t) => _ToastCard(
                            key: ValueKey(t.id),
                            toast: t,
                            onDismiss: () => s.dismissToast(t.id),
                          ))
                      .toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeftRail(
      BuildContext context, QuorumColors c, QuorumStore s) {
    final runningCnt = s.runningTotal;

    return Container(
      width: 58,
      decoration: BoxDecoration(
        color: c.bgRail,
        border: Border(right: BorderSide(color: c.border)),
      ),
      child: Column(
        children: [
          _WindowDragRegion(
            child: Container(
              height: 40,
              alignment: Alignment.center,
              child: const Tooltip(
                message: 'Quorum · 多模型协同工作台',
                child: QuorumLogoMark(size: 28),
              ),
            ),
          ),
          const SizedBox(height: 8),
          _railButton(
            c,
            icon: Icons.layers_outlined,
            label: '工作台',
            tooltip: '一句话需求输入、任务执行与成品交付',
            active: s.activeNav == QuorumNav.workbench,
            badge: runningCnt,
            accentBadge: true,
            onTap: () => s.setNav(QuorumNav.workbench),
          ),
          _railButton(
            c,
            icon: Icons.account_tree_outlined,
            label: '工作流',
            tooltip: '自由编排 DAG 流程图、并行分支、节点颗粒度与模板库',
            active: s.activeNav == QuorumNav.workflow,
            badge: s.buildDraftNodes.where((n) => n.enabled).length,
            onTap: s.openWorkflow,
          ),
          _railButton(
            c,
            icon: Icons.groups_outlined,
            label: '团队',
            tooltip: '管理多套独立团队（团队 1 / 团队 2）、Leader 与 Workers 编制',
            active: s.activeNav == QuorumNav.team,
            badge: s.buildDraftTeam.length,
            onTap: s.openTeam,
          ),
          const Spacer(),
          _railButton(
            c,
            icon: Icons.search_rounded,
            label: '命令',
            tooltip: '命令面板 (Ctrl+K)',
            onTap: () => showQuorumCommandPalette(context, s),
          ),
          _railButton(
            c,
            icon: Icons.settings_outlined,
            label: '设置',
            tooltip: '本地 CLI、模型 API 与常规外观设置',
            active: s.activeNav == QuorumNav.settings,
            onTap: () => s.openSettings(),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  Widget _railButton(
    QuorumColors c, {
    required IconData icon,
    required String label,
    bool active = false,
    int badge = 0,
    bool accentBadge = false,
    String? tooltip,
    required VoidCallback onTap,
  }) {
    Widget child = Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: QuorumPressable(
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedContainer(
              duration: QuorumMotion.fast,
              curve: QuorumMotion.easeOut,
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: active ? c.bgSurface : Colors.transparent,
                borderRadius: BorderRadius.circular(QuorumRadius.sm),
                border: Border.all(
                    color: active ? c.border : Colors.transparent),
                boxShadow: active
                    ? [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 3,
                          offset: const Offset(0, 1),
                        )
                      ]
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon,
                      size: 18,
                      color: active ? c.textPrimary : c.textSecondary),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: active ? c.textPrimary : c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (badge > 0)
              Positioned(
                top: 2,
                right: 2,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 16),
                  height: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: accentBadge ? c.brandTeal : c.inkBtn,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '$badge',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: accentBadge ? Colors.white : c.inkBtnFg,
                      fontFeatures: kTabularNums,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (tooltip != null) child = Tooltip(message: tooltip, child: child);
    return child;
  }

  /// Resizable Unified Fleet Sidebar
  Widget _buildFleetSidebar(
      BuildContext context, QuorumColors c, QuorumStore s) {
    final q = s.searchQuery.trim().toLowerCase();
    bool matchText(String a, [String b = '']) =>
        q.isEmpty ||
        a.toLowerCase().contains(q) ||
        b.toLowerCase().contains(q);
    bool passFleet(String st) {
      if (s.fleetFilter == FleetFilter.active) return st == 'running';
      if (s.fleetFilter == FleetFilter.attention) {
        return st == 'waiting_approval' ||
            st == 'waiting_gate' ||
            st == 'failed';
      }
      return true;
    }

    final builds = s.wishes
        .where((w) => passFleet(w.status) && matchText(w.title, w.wishPrompt))
        .toList();

    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedContainer(
      duration: reduce ? Duration.zero : QuorumMotion.drawerDuration,
      curve: QuorumMotion.drawer,
      width: s.sidebarOpen ? s.sidebarWidth : 0,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: c.bgSidebar,
        border: s.sidebarOpen
            ? Border(right: BorderSide(color: c.border))
            : null,
      ),
      child: OverflowBox(
        maxWidth: s.sidebarWidth,
        minWidth: s.sidebarWidth,
        alignment: Alignment.topRight,
        child: Row(
          children: [
            Expanded(
              child: Column(
                children: [
                  // Project & New Task Header (single unambiguous primary action)
                  _WindowDragRegion(
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.fromLTRB(12, 0, 10, 0),
                      alignment: Alignment.centerLeft,
                      child: Row(
                        children: [
                          Text(
                            'Quorum',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                              color: c.textPrimary,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            'v${s.version}',
                            style: kMonoStyle.copyWith(
                                fontSize: 10.5, color: c.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 10, 10),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: QuorumSelect<String>(
                                value: s.activeProjectId,
                                placeholder: '点击 + 选择项目目录',
                                popoverWidth: 230,
                                options: s.projects
                                    .map((p) => QuorumSelectOption(
                                          value: p.id,
                                          label: p.name,
                                          subtitle: p.path,
                                        ))
                                    .toList(),
                                onChanged: s.switchProject,
                              ),
                            ),
                            const SizedBox(width: 5),
                            QuorumButton(
                              label: '',
                              icon: Icons.add_rounded,
                              compact: true,
                              tooltip: '添加本地项目目录',
                              onTap: s.pickAndAddProject,
                            ),
                            const SizedBox(width: 4),
                            QuorumButton(
                              label: '',
                              icon: Icons.folder_open_outlined,
                              compact: true,
                              tooltip: '在资源管理器中打开目录',
                              onTap: s.activeProject == null
                                  ? null
                                  : () => s.api
                                      .openFolder(s.activeProject!.path),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: QuorumButton(
                            label: '新建协作任务',
                            icon: Icons.add_rounded,
                            style: QuorumButtonStyle.primary,
                            compact: true,
                            onTap: s.startNewBuild,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: QuorumSegmentedControl<FleetFilter>(
                            value: s.fleetFilter,
                            compact: true,
                            items: const [
                              (value: FleetFilter.all, label: '全部'),
                              (value: FleetFilter.active, label: '运行中'),
                              (value: FleetFilter.attention, label: '待确认'),
                            ],
                            onChanged: s.setFleetFilter,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 29,
                          child: TextField(
                            controller: _searchCtrl,
                            onChanged: s.setSearchQuery,
                            style:
                                TextStyle(fontSize: 12, color: c.textPrimary),
                            decoration: InputDecoration(
                              hintText: '筛选协作任务...',
                              hintStyle: TextStyle(
                                  fontSize: 11.8, color: c.textMuted),
                              prefixIcon: Icon(Icons.search_rounded,
                                  size: 14, color: c.textMuted),
                              prefixIconConstraints:
                                  const BoxConstraints(minWidth: 28),
                              contentPadding: EdgeInsets.zero,
                              filled: true,
                              fillColor: c.bgSurface,
                              border: OutlineInputBorder(
                                borderRadius:
                                    BorderRadius.circular(QuorumRadius.sm),
                                borderSide: BorderSide(color: c.border),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius:
                                    BorderRadius.circular(QuorumRadius.sm),
                                borderSide: BorderSide(color: c.border),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: c.border),

                  // Single Unified Task List
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 16),
                      children: [
                        _fleetGroupTitle(c, '协作任务 (${builds.length})'),
                        if (builds.isEmpty)
                          _fleetEmpty(c, '暂无任务记录，点击上方新建')
                        else
                          for (final w in builds)
                            _fleetItem(
                              c,
                              title: w.title,
                              sub: _wishTaskSubtitle(w),
                              badge: '#${w.iteration}',
                              dotColor: statusColorFor(w.status, c),
                              pulse: w.status == 'running',
                              selected: s.activeNav == QuorumNav.workbench &&
                                  s.activeWishId == w.id,
                              onTap: () => s.openBuild(w.id),
                              onDelete: () async {
                                await s.api.deleteWish(w.id);
                                s.wishes.removeWhere((x) => x.id == w.id);
                                if (s.activeWishId == w.id) {
                                  s.activeWishId = '';
                                }
                                s.touch();
                              },
                            ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
                // Drag resizer
                MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragUpdate: (d) =>
                        s.resizeSidebar(s.sidebarWidth + d.delta.dx),
                    child: const SizedBox(width: 4),
                  ),
                ),
              ],
            ),
      ),
    );
  }

  Widget _fleetGroupTitle(QuorumColors c, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 8, 6, 4),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: c.textMuted,
          ),
        ),
      );

  Widget _fleetEmpty(QuorumColors c, String text) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Text(text, style: TextStyle(fontSize: 11.8, color: c.textMuted)),
      );

  Widget _fleetItem(
    QuorumColors c, {
    required String title,
    required String sub,
    required String badge,
    required Color dotColor,
    bool pulse = false,
    required bool selected,
    required VoidCallback onTap,
    required VoidCallback onDelete,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: QuorumPressable(
        onTap: onTap,
        scaleDown: 0.985,
        child: AnimatedContainer(
          duration: QuorumMotion.fast,
          curve: QuorumMotion.easeOut,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? c.bgSurface : Colors.transparent,
            borderRadius: BorderRadius.circular(QuorumRadius.sm),
            border:
                Border.all(color: selected ? c.border : Colors.transparent),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  QuorumStatusDot(color: dotColor, pulse: pulse, size: 6.5),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.2,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w500,
                        color: c.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  QuorumPill(label: badge, mono: true),
                  const SizedBox(width: 2),
                  GestureDetector(
                    onTap: onDelete,
                    child: Icon(Icons.close_rounded,
                        size: 13, color: c.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.8, color: c.textMuted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _wishTaskSubtitle(WishRun w) {
    if (w.status == 'completed') {
      final score = w.qaRounds.isNotEmpty ? ' · ${w.qaRounds.last.score}分' : '';
      return '${w.deliverableFiles.length} 个文件$score';
    }
    if (w.activeNodeId.isNotEmpty) {
      final nr =
          w.nodeRuns.where((n) => n.nodeId == w.activeNodeId).firstOrNull;
      if (nr != null) return '${nr.nodeName} · ${runStatusLabel(w.status)}';
    }
    return runStatusLabel(w.status);
  }

  Widget _buildTopbar(BuildContext context, QuorumColors c, QuorumStore s) {
    final settingsLabel = switch (s.activeSettingsTab) {
      SettingsTab.cli => '本地 CLI',
      SettingsTab.api => '模型 API',
      SettingsTab.general => '常规与外观',
    };
    final viewTitle = switch (s.activeNav) {
      QuorumNav.workbench =>
        s.activeWish != null ? s.activeWish!.title : '工作台',
      QuorumNav.workflow => '工作流编排',
      QuorumNav.team => '角色与团队',
      QuorumNav.settings => '设置 · $settingsLabel',
    };
    final usableN = s.usableProviders.length;
    final installedN = s.installedProviders.length;
    final probing = s.isProbingProviders;
    final firstQuota = s.usableProviders
        .where((p) => p.quotaSummary.isNotEmpty)
        .firstOrNull;
    final quotaText = probing
        ? '探测本机 AI...'
        : (firstQuota != null
            ? 'AI 可用 $usableN/$installedN · ${firstQuota.id} ${firstQuota.quotaSummary}'
            : 'AI 可用 $usableN/$installedN');

    final isDesktop = DesktopWindowBridge.isDesktopHost;
    return Container(
      height: 42,
      padding: EdgeInsets.only(left: 10, right: isDesktop ? 0 : 14),
      color: c.bgRail,
      child: Row(
        children: [
          QuorumButton(
            label: '',
            icon: Icons.view_sidebar_outlined,
            compact: true,
            style: QuorumButtonStyle.ghost,
            tooltip: '展开/收起侧边栏',
            onTap: s.toggleSidebar,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: _WindowDragRegion(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        viewTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary),
                      ),
                    ),
                  ),
                ),
                if (s.activeWorktreeBranch.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  QuorumPressable(
                    onTap: () => s.openDrawer(DrawerTab.worktrees),
                    child: QuorumPill(
                      label: '沙箱 · ${s.activeWorktreeBranch}',
                      icon: Icons.account_tree_outlined,
                      bg: c.brandTealSoft,
                      fg: c.brandTeal,
                      mono: true,
                    ),
                  ),
                ] else if (s.activeGit.isRepo) ...[
                  const SizedBox(width: 8),
                  QuorumPressable(
                    onTap: () => s.openDrawer(DrawerTab.diff),
                    child: QuorumPill(
                      label:
                          '${s.activeGit.branch}${s.activeGit.changedFiles.isNotEmpty ? ' · ${s.activeGit.changedFiles.length} 变更' : ' · 干净'}',
                      icon: Icons.call_split_rounded,
                      mono: true,
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                const Expanded(
                  child: _WindowDragRegion(child: SizedBox.expand()),
                ),
              ],
            ),
          ),
          if (s.runningTotal > 0) ...[
            QuorumPill(
              label: '${s.runningTotal} 运行中',
              dotColor: c.accent,
              bg: c.accentSoft,
              fg: c.accent,
            ),
            const SizedBox(width: 6),
          ],
          if (!s.wsConnected) ...[
            QuorumPill(
              label: '重连中...',
              dotColor: c.warning,
              bg: c.warningSoft,
              fg: c.warning,
            ),
            const SizedBox(width: 6),
          ],
          Tooltip(
            message: '查看并配置本地 CLI 可用性、订阅额度与模型 API',
            child: QuorumPressable(
              onTap: () => s.openSettings(SettingsTab.cli),
              child: Container(
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  color: c.bgApp,
                  borderRadius: BorderRadius.circular(QuorumRadius.sm),
                  border: Border.all(color: c.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    QuorumStatusDot(
                      color: probing
                          ? c.textMuted
                          : (usableN > 0
                              ? c.success
                              : (installedN > 0 ? c.warning : c.textMuted)),
                      pulse: probing,
                      size: 6.5,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      quotaText,
                      style: TextStyle(
                        fontSize: 11.4,
                        fontWeight: FontWeight.w500,
                        color: probing ? c.textSecondary : c.textPrimary,
                        fontFeatures: kTabularNums,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Tooltip(
            message: s.aiChanTheaterMode
                ? '当前：AI 娘立绘剧场模式（点击切换为极简模式）'
                : '当前：极简模式（点击开启 AI 娘立绘剧场）',
            child: QuorumButton(
              label: s.aiChanTheaterMode ? 'AI娘剧场' : '极简模式',
              icon: s.aiChanTheaterMode
                  ? Icons.auto_awesome_rounded
                  : Icons.view_agenda_outlined,
              compact: true,
              style: s.aiChanTheaterMode
                  ? QuorumButtonStyle.secondary
                  : QuorumButtonStyle.ghost,
              onTap: s.toggleAiChanTheaterMode,
            ),
          ),
          const SizedBox(width: 6),
          QuorumButton(
            label: '工程抽屉',
            icon: Icons.vertical_split_outlined,
            compact: true,
            style: s.drawerOpen
                ? QuorumButtonStyle.secondary
                : QuorumButtonStyle.ghost,
            onTap: () => s.toggleDrawer(),
          ),
          if (isDesktop) ...[
            const SizedBox(width: 8),
            Container(width: 1, height: 18, color: c.border),
            const _Win11CaptionButtons(),
          ],
        ],
      ),
    );
  }

  Widget _buildMainView(QuorumStore s) {
    return switch (s.activeNav) {
      QuorumNav.workbench => WorkbenchScreen(store: s),
      QuorumNav.workflow => WorkflowStudioScreen(store: s),
      QuorumNav.team => TeamStudioScreen(store: s),
      QuorumNav.settings => SettingsScreen(store: s),
    };
  }
}

class _WindowDragRegion extends StatelessWidget {
  const _WindowDragRegion({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!DesktopWindowBridge.isDesktopHost) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => DesktopWindowBridge.startDrag(),
      onDoubleTap: DesktopWindowBridge.toggleMaximize,
      child: child,
    );
  }
}

/// Native-proportioned Windows 11 Caption Buttons (Minimize / Maximize / Close)
/// integrated directly into the 40px borderless topbar.
class _Win11CaptionButtons extends StatelessWidget {
  const _Win11CaptionButtons();

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Win11CaptionBtn(
          tooltip: '最小化',
          icon: Icons.remove_rounded,
          iconSize: 15,
          hoverBg: c.bgHover,
          iconColor: c.textSecondary,
          hoverIconColor: c.textPrimary,
          onTap: DesktopWindowBridge.minimize,
        ),
        _Win11CaptionBtn(
          tooltip: '最大化 / 还原',
          icon: Icons.crop_square_rounded,
          iconSize: 13.5,
          hoverBg: c.bgHover,
          iconColor: c.textSecondary,
          hoverIconColor: c.textPrimary,
          onTap: DesktopWindowBridge.toggleMaximize,
        ),
        _Win11CaptionBtn(
          tooltip: '关闭',
          icon: Icons.close_rounded,
          iconSize: 15,
          hoverBg: const Color(0xFFC42B1C),
          iconColor: c.textSecondary,
          hoverIconColor: Colors.white,
          onTap: DesktopWindowBridge.close,
        ),
      ],
    );
  }
}

class _Win11CaptionBtn extends StatefulWidget {
  const _Win11CaptionBtn({
    required this.tooltip,
    required this.icon,
    required this.iconSize,
    required this.hoverBg,
    required this.iconColor,
    required this.hoverIconColor,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final double iconSize;
  final Color hoverBg;
  final Color iconColor;
  final Color hoverIconColor;
  final VoidCallback onTap;

  @override
  State<_Win11CaptionBtn> createState() => _Win11CaptionBtnState();
}

class _Win11CaptionBtnState extends State<_Win11CaptionBtn> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: QuorumMotion.fast,
            width: 46,
            height: 40,
            color: _hovered ? widget.hoverBg : Colors.transparent,
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: _hovered ? widget.hoverIconColor : widget.iconColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _ToastCard extends StatefulWidget {
  const _ToastCard({super.key, required this.toast, required this.onDismiss});

  final ToastMessage toast;
  final VoidCallback onDismiss;

  @override
  State<_ToastCard> createState() => _ToastCardState();
}

class _ToastCardState extends State<_ToastCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: QuorumMotion.toast)
      ..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final accent = switch (widget.toast.kind) {
      'success' => c.success,
      'warning' => c.warning,
      'error' => c.danger,
      _ => c.inkBtn,
    };
    final curve = CurvedAnimation(parent: _ctrl, curve: QuorumMotion.easeOut);
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.25),
          end: Offset.zero,
        ).animate(curve),
        child: Container(
          width: 310,
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: c.borderStrong),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.14),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 3,
                height: widget.toast.body.isNotEmpty ? 34 : 18,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.toast.title,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: c.textPrimary,
                      ),
                    ),
                    if (widget.toast.body.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.toast.body,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(fontSize: 11.5, color: c.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              GestureDetector(
                onTap: widget.onDismiss,
                child: Icon(Icons.close_rounded, size: 14, color: c.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

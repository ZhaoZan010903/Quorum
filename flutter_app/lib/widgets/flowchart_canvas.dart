import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/quorum_models.dart';
import '../screens/settings_screen.dart';
import '../theme/quorum_theme.dart';
import 'ai_chan_registry.dart';
import 'emil_motion.dart';

/// True Visual Flowchart / DAG Canvas shared by BOTH:
/// - Workflow Studio Designer (editable: `+并行`, `+后续`, interactive `+ 新建节点` canvas card, auto-scroll)
/// - Workbench Live Run Monitor (live parallel branches pulsing simultaneously with animated active edges!)
class QuorumFlowchartCanvas extends StatefulWidget {
  const QuorumFlowchartCanvas({
    super.key,
    required this.nodes,
    required this.team,
    required this.selectedNodeId,
    required this.onSelectNode,
    this.nodeRuns = const [],
    this.editable = false,
    this.showAiChan = true,
    this.onAddParallelBranch,
    this.onAddDownstream,
    this.onAddNewNode,
  });

  final List<WishWorkflowNode> nodes;
  final List<WishTeamMember> team;
  final String selectedNodeId;
  final ValueChanged<WishWorkflowNode> onSelectNode;
  final List<WishWorkflowNodeRun> nodeRuns;
  final bool editable;
  final bool showAiChan;
  final ValueChanged<WishWorkflowNode>? onAddParallelBranch;
  final ValueChanged<WishWorkflowNode>? onAddDownstream;
  final VoidCallback? onAddNewNode;

  @override
  State<QuorumFlowchartCanvas> createState() => _QuorumFlowchartCanvasState();
}

class _QuorumFlowchartCanvasState extends State<QuorumFlowchartCanvas>
    with SingleTickerProviderStateMixin {
  static const double _cardW = 224;
  static const double _cardH = 112;
  static const double _ghostW = 148;
  static const double _colGap = 52;
  static const double _rowGap = 18;
  static const double _padX = 18;
  static const double _padY = 18;

  final ScrollController _hScroll = ScrollController();
  late final AnimationController _flowCtrl;
  Map<String, Rect> _lastRects = const {};

  bool get _hasRunningNode =>
      widget.nodeRuns.any((r) => r.status == 'running');

  @override
  void initState() {
    super.initState();
    _flowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncFlowAnimation();
  }

  @override
  void didUpdateWidget(covariant QuorumFlowchartCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncFlowAnimation();
    if (widget.selectedNodeId != oldWidget.selectedNodeId ||
        widget.nodes.length > oldWidget.nodes.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToSelected();
      });
    }
  }

  void _syncFlowAnimation() {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_hasRunningNode && !reduce) {
      if (!_flowCtrl.isAnimating) _flowCtrl.repeat();
    } else {
      if (_flowCtrl.isAnimating) _flowCtrl.stop();
    }
  }

  void _scrollToSelected() {
    if (!_hScroll.hasClients || widget.selectedNodeId.isEmpty) return;
    final rect = _lastRects[widget.selectedNodeId];
    if (rect == null) return;
    final pos = _hScroll.position;
    final viewport = pos.viewportDimension;
    final cur = pos.pixels;
    if (rect.left < cur + 16) {
      final target = math.max(0.0, rect.left - 24);
      _hScroll.animateTo(
        target,
        duration: QuorumMotion.medium,
        curve: QuorumMotion.easeOut,
      );
    } else if (rect.right > cur + viewport - 16) {
      final target = math.min(pos.maxScrollExtent, rect.right - viewport + 36);
      _hScroll.animateTo(
        target,
        duration: QuorumMotion.medium,
        curve: QuorumMotion.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _flowCtrl.dispose();
    _hScroll.dispose();
    super.dispose();
  }

  Map<String, List<String>> _effectiveDeps() {
    final nodes = widget.nodes;
    final ids = nodes.map((n) => n.id).toSet();
    final hasExplicit = nodes.any(
      (n) => n.dependsOn.any((d) => d != n.id && ids.contains(d)),
    );
    final map = <String, List<String>>{};
    if (hasExplicit) {
      for (final n in nodes) {
        map[n.id] = n.dependsOn
            .where((d) => d != n.id && ids.contains(d))
            .toList();
      }
    } else {
      for (int i = 0; i < nodes.length; i++) {
        map[nodes[i].id] = i == 0 ? const [] : [nodes[i - 1].id];
      }
    }
    return map;
  }

  /// Topological depth assignment: sibling parallel nodes sharing the same upstream land in the SAME column!
  Map<String, int> _computeColumns(Map<String, List<String>> deps) {
    final col = <String, int>{};
    final visiting = <String>{};

    int depthOf(String id) {
      if (col.containsKey(id)) return col[id]!;
      if (!visiting.add(id)) return 0; // Cycle guard
      final ds = deps[id] ?? const [];
      int d = 0;
      for (final up in ds) {
        d = math.max(d, depthOf(up) + 1);
      }
      visiting.remove(id);
      col[id] = d;
      return d;
    }

    for (final n in widget.nodes) {
      depthOf(n.id);
    }
    return col;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final nodes = widget.nodes;
    final showAddGhost = widget.editable && widget.onAddNewNode != null;

    if (nodes.isEmpty) {
      if (!showAddGhost) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.all(20),
        child: _buildAddGhostCard(c),
      );
    }

    final deps = _effectiveDeps();
    final colsMap = _computeColumns(deps);
    final maxCol = colsMap.values.fold<int>(0, math.max);

    final columns = List.generate(maxCol + 1, (_) => <WishWorkflowNode>[]);
    for (final n in nodes) {
      columns[colsMap[n.id] ?? 0].add(n);
    }
    final maxRows = columns.fold<int>(1, (m, col) => math.max(m, col.length));
    final hasLoopback = nodes.any(
      (n) =>
          (n.kind == 'verify_gate' &&
              n.failStrategy == 'goto_node' &&
              n.gotoNodeId.isNotEmpty) ||
          (n.kind == 'human_gate' && n.gotoNodeId.isNotEmpty),
    );

    final baseW = _padX * 2 + (maxCol + 1) * _cardW + maxCol * _colGap;
    final canvasW = showAddGhost ? baseW + _colGap + _ghostW : baseW;
    final contentH = maxRows * _cardH + (maxRows - 1) * _rowGap;
    final canvasH = _padY * 2 + contentH + (hasLoopback ? 30 : 0);

    // Compute exact centered position of each card inside its column
    final rects = <String, Rect>{};
    for (int colIdx = 0; colIdx < columns.length; colIdx++) {
      final list = columns[colIdx];
      final colTotalH = list.length * _cardH + (list.length - 1) * _rowGap;
      final startY = _padY + (contentH - colTotalH) / 2;
      final x = _padX + colIdx * (_cardW + _colGap);
      for (int r = 0; r < list.length; r++) {
        final y = startY + r * (_cardH + _rowGap);
        rects[list[r].id] = Rect.fromLTWH(x, y, _cardW, _cardH);
      }
    }
    _lastRects = rects;

    Rect? ghostRect;
    final leafIds = <String>[];
    if (showAddGhost) {
      final gx = _padX + (maxCol + 1) * (_cardW + _colGap);
      final gy = _padY + (contentH - _cardH) / 2;
      ghostRect = Rect.fromLTWH(gx, gy, _ghostW, _cardH);
      final hasChildren = <String>{};
      for (final ds in deps.values) {
        hasChildren.addAll(ds);
      }
      for (final n in nodes) {
        if (!hasChildren.contains(n.id)) leafIds.add(n.id);
      }
    }

    return Scrollbar(
      controller: _hScroll,
      thumbVisibility: true,
      interactive: true,
      child: SingleChildScrollView(
        controller: _hScroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 10),
        child: SizedBox(
          width: canvasW,
          height: canvasH,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Smooth Bezier DAG edges + animated energy pulses + dashed loopback arcs
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _flowCtrl,
                  builder: (_, _) => CustomPaint(
                    painter: _FlowchartEdgePainter(
                      nodes: nodes,
                      deps: deps,
                      rects: rects,
                      nodeRuns: widget.nodeRuns,
                      lineColor: c.borderFocus,
                      activeColor: c.brandTeal,
                      loopColor: c.warning,
                      bottomRailY: _padY + contentH + 18,
                      ghostRect: ghostRect,
                      leafIds: leafIds,
                      flowPhase: _hasRunningNode ? _flowCtrl.value : -1,
                    ),
                  ),
                ),
              ),

              // Interactive Flowchart Node Cards
              for (int i = 0; i < nodes.length; i++)
                Positioned(
                  left: rects[nodes[i].id]!.left,
                  top: rects[nodes[i].id]!.top,
                  width: _cardW,
                  height: _cardH,
                  child: _buildNodeCard(
                    context,
                    c,
                    nodes[i],
                    i,
                    columns[colsMap[nodes[i].id] ?? 0].length > 1,
                  ),
                ),

              // Canvas-Native Interactive `+ 新建节点` Ghost Card
              if (ghostRect != null)
                Positioned(
                  left: ghostRect.left,
                  top: ghostRect.top,
                  width: ghostRect.width,
                  height: ghostRect.height,
                  child: _buildAddGhostCard(c),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAddGhostCard(QuorumColors c) {
    return QuorumPressable(
      onTap: widget.onAddNewNode,
      scaleDown: 0.975,
      child: CustomPaint(
        painter: _DashedRRectPainter(
          color: c.brandTeal.withValues(alpha: 0.55),
          radius: QuorumRadius.sm,
        ),
        child: Container(
          decoration: BoxDecoration(
            color: c.brandTealSoft.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(QuorumRadius.sm),
          ),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: c.bgSurface,
                  shape: BoxShape.circle,
                  border:
                      Border.all(color: c.brandTeal.withValues(alpha: 0.45)),
                ),
                child: Icon(Icons.add_rounded, size: 17, color: c.brandTeal),
              ),
              const SizedBox(height: 6),
              Text(
                '新增节点',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.brandTeal,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '自定义名称 / 连线',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10, color: c.textSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNodeCard(
    BuildContext context,
    QuorumColors c,
    WishWorkflowNode node,
    int index,
    bool isParallelLane,
  ) {
    final meta = workflowNodeMeta(c, node.kind);
    final selected = node.id == widget.selectedNodeId;
    final nr = widget.nodeRuns.where((r) => r.nodeId == node.id).firstOrNull;
    final isLive = widget.nodeRuns.isNotEmpty;

    final st = nr?.status ?? (node.enabled ? 'pending' : 'skipped');
    final isRunning = isLive && st == 'running';
    final Color borderColor;
    if (selected) {
      borderColor = isLive ? c.inkBtn : meta.color;
    } else if (isRunning) {
      borderColor = c.brandTeal;
    } else if (isLive && st == 'failed') {
      borderColor = c.danger;
    } else if (isLive && st == 'passed') {
      borderColor = c.success.withValues(alpha: 0.55);
    } else {
      borderColor = c.borderStrong;
    }

    final granLabel = switch (node.granularity) {
      'coarse' => '宏观',
      'fine' => '细粒度',
      _ => '标准',
    };

    final stColor = switch (st) {
      'passed' => c.success,
      'running' => c.brandTeal,
      'waiting_gate' || 'looping' => c.warning,
      'failed' => c.danger,
      _ => c.textMuted,
    };
    final stText = switch (st) {
      'passed' => nr?.score != null ? '通过 ${nr!.score}分' : '已通过',
      'running' => '执行中...',
      'waiting_gate' => '待确认',
      'looping' => '回环 #${nr?.attempts ?? 1}',
      'failed' => nr?.score != null ? '未过 ${nr!.score}分' : '未通过',
      'skipped' => '已跳过',
      _ => '待执行',
    };

    final subtitle = isLive && (nr?.verdict.isNotEmpty == true)
        ? nr!.verdict
        : describeWorkflowNodeActors(node, widget.team);

    return Opacity(
      opacity: node.enabled ? 1.0 : 0.48,
      child: QuorumPressable(
        onTap: () => widget.onSelectNode(node),
        scaleDown: 0.985,
        child: AnimatedContainer(
          duration: QuorumMotion.fast,
          curve: QuorumMotion.easeOut,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: BorderRadius.circular(QuorumRadius.sm),
            border: Border.all(
              color: borderColor,
              width: (selected || isRunning) ? 1.6 : 1,
            ),
            boxShadow: (selected || isRunning)
                ? [
                    BoxShadow(
                      color: (isRunning ? c.brandTeal : meta.color)
                          .withValues(alpha: 0.14),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top badge row: status (live) OR kind + granularity (edit)
              Row(
                children: [
                  if (isLive) ...[
                    QuorumStatusDot(color: stColor, pulse: isRunning, size: 7),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        stText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: stColor,
                        ),
                      ),
                    ),
                    if ((nr?.elapsedMs ?? 0) > 0)
                      Text(
                        '${(nr!.elapsedMs / 1000).toStringAsFixed(1)}s',
                        style: kMonoStyle.copyWith(
                            fontSize: 9.8, color: c.textMuted),
                      ),
                  ] else ...[
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: meta.soft,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(meta.icon, size: 11, color: meta.color),
                              const SizedBox(width: 3),
                              Flexible(
                                child: Text(
                                  meta.shortLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: meta.color,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    if (isParallelLane)
                      Container(
                        margin: const EdgeInsets.only(right: 4),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4.5, vertical: 1),
                        decoration: BoxDecoration(
                          color: c.brandTealSoft,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '并行',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            color: c.brandTeal,
                          ),
                        ),
                      ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4.5, vertical: 1),
                      decoration: BoxDecoration(
                        color: c.bgSubtle,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        granLabel,
                        style: TextStyle(
                          fontSize: 9.5,
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              // Node title + responsible AI-chan expression portrait(s)
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (widget.showAiChan && widget.team.isNotEmpty) ...[
                      _buildNodeAiChanStack(node, st),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            node.name,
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
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: QuorumType.badge,
                              color: c.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // Bottom action / indicator row
              Row(
                children: [
                  Expanded(
                    child: node.workerPrompt.trim().isNotEmpty
                        ? Text(
                            '✓ 已配提示词',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.8,
                              fontWeight: FontWeight.w600,
                              color: c.brandTeal,
                            ),
                          )
                        : (node.leaderAuthoredPrompt &&
                                node.kind != 'human_gate' &&
                                node.kind != 'leader_plan')
                            ? Text(
                                '✦ Leader写提示词',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9.8,
                                  color: c.accent,
                                ),
                              )
                            : (isParallelLane && isLive)
                                ? Text(
                                    '∥ 并行分支',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 9.8,
                                      fontWeight: FontWeight.w600,
                                      color: c.brandTeal,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                  ),
                  const SizedBox(width: 4),
                  if (widget.editable && widget.onAddParallelBranch != null)
                    Tooltip(
                      message: '在同列添加一个并行分支节点（同步执行）',
                      child: GestureDetector(
                        onTap: () => widget.onAddParallelBranch!(node),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: c.brandTealSoft,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '+并行',
                            style: TextStyle(
                              fontSize: 9.6,
                              fontWeight: FontWeight.w600,
                              color: c.brandTeal,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (widget.editable && widget.onAddDownstream != null) ...[
                    const SizedBox(width: 4),
                    Tooltip(
                      message: '在右侧追加一个下游连接节点',
                      child: GestureDetector(
                        onTap: () => widget.onAddDownstream!(node),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: c.bgSubtle,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '+后续',
                            style: TextStyle(
                              fontSize: 9.6,
                              fontWeight: FontWeight.w600,
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNodeAiChanStack(WishWorkflowNode node, String status) {
    final roleKeys = <String>[
      if (node.participantRoles.isNotEmpty)
        ...node.participantRoles
      else if (node.assigneeRole.isNotEmpty)
        node.assigneeRole
      else if (node.kind == 'roundtable')
        ...widget.team.map((m) => m.roleKey)
      else if (widget.team.isNotEmpty)
        widget.team.first.roleKey,
    ];
    final actors = <WishTeamMember>[];
    for (final rk in roleKeys) {
      final m = widget.team.where((x) => x.roleKey == rk).firstOrNull;
      if (m != null && !actors.any((a) => a.roleKey == m.roleKey)) {
        actors.add(m);
      }
      if (actors.length >= 2) break;
    }
    if (actors.isEmpty && widget.team.isNotEmpty) {
      actors.add(widget.team.first);
    }
    final mood = AiChanRegistry.moodForStance(status);
    if (actors.length == 1) {
      return AiChanAvatar(
        profile: AiChanRegistry.forMember(actors.first, team: widget.team),
        mood: mood,
        size: 32,
        highlighted: status == 'running',
      );
    }
    return SizedBox(
      width: 44,
      height: 32,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            top: 2,
            child: AiChanAvatar(
              profile: AiChanRegistry.forMember(actors[0], team: widget.team),
              mood: mood,
              size: 28,
            ),
          ),
          Positioned(
            left: 16,
            top: 2,
            child: AiChanAvatar(
              profile: AiChanRegistry.forMember(actors[1], team: widget.team),
              mood: mood,
              size: 28,
              highlighted: status == 'running',
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  _DashedRRectPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.3
      ..style = PaintingStyle.stroke;
    for (final metric in path.computeMetrics()) {
      double d = 0;
      while (d < metric.length) {
        final next = math.min(d + 5, metric.length);
        canvas.drawPath(metric.extractPath(d, next), paint);
        d += 9;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

class _FlowchartEdgePainter extends CustomPainter {
  _FlowchartEdgePainter({
    required this.nodes,
    required this.deps,
    required this.rects,
    required this.nodeRuns,
    required this.lineColor,
    required this.activeColor,
    required this.loopColor,
    required this.bottomRailY,
    this.ghostRect,
    this.leafIds = const [],
    this.flowPhase = -1,
  });

  final List<WishWorkflowNode> nodes;
  final Map<String, List<String>> deps;
  final Map<String, Rect> rects;
  final List<WishWorkflowNodeRun> nodeRuns;
  final Color lineColor;
  final Color activeColor;
  final Color loopColor;
  final double bottomRailY;
  final Rect? ghostRect;
  final List<String> leafIds;
  final double flowPhase;

  @override
  void paint(Canvas canvas, Size size) {
    final statusById = {for (final r in nodeRuns) r.nodeId: r.status};

    // 1. Draw forward smooth cubic Bezier DAG edges
    for (final n in nodes) {
      final dst = rects[n.id];
      if (dst == null) continue;
      for (final upId in deps[n.id] ?? const <String>[]) {
        final src = rects[upId];
        if (src == null) continue;
        final isRunningEdge = statusById[n.id] == 'running';
        final isActive = statusById[upId] == 'passed' || isRunningEdge;
        final paint = Paint()
          ..color = isActive ? activeColor : lineColor
          ..strokeWidth = isActive ? 1.8 : 1.35
          ..style = PaintingStyle.stroke;

        final start = Offset(src.right, src.center.dy);
        final end = Offset(dst.left, dst.center.dy);
        final midDx = math.max(24.0, (end.dx - start.dx) * 0.5);

        final path = Path()
          ..moveTo(start.dx, start.dy)
          ..cubicTo(
            start.dx + midDx,
            start.dy,
            end.dx - midDx,
            end.dy,
            end.dx - 4,
            end.dy,
          );
        canvas.drawPath(path, paint);

        // Animated traveling pulse bead along edges feeding into a live running node
        if (isRunningEdge && flowPhase >= 0) {
          for (final metric in path.computeMetrics()) {
            final t = (flowPhase % 1.0) * metric.length;
            final tangent = metric.getTangentForOffset(t);
            if (tangent != null) {
              canvas.drawCircle(
                tangent.position,
                4.8,
                Paint()..color = activeColor.withValues(alpha: 0.22),
              );
              canvas.drawCircle(
                tangent.position,
                2.5,
                Paint()..color = activeColor,
              );
            }
          }
        }

        // Crisp directional arrowhead
        final arrow = Path()
          ..moveTo(end.dx, end.dy)
          ..lineTo(end.dx - 7, end.dy - 4)
          ..lineTo(end.dx - 7, end.dy + 4)
          ..close();
        canvas.drawPath(
          arrow,
          Paint()
            ..color = isActive ? activeColor : lineColor
            ..style = PaintingStyle.fill,
        );
      }
    }

    // 1.5 Subtle dashed connectors from leaf nodes into the interactive `+ 新增节点` ghost card
    if (ghostRect != null) {
      final gp = Paint()
        ..color = lineColor.withValues(alpha: 0.55)
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke;
      for (final leafId in leafIds) {
        final src = rects[leafId];
        if (src == null) continue;
        final start = Offset(src.right, src.center.dy);
        final end = Offset(ghostRect!.left, ghostRect!.center.dy);
        final midDx = math.max(22.0, (end.dx - start.dx) * 0.5);
        final path = Path()
          ..moveTo(start.dx, start.dy)
          ..cubicTo(
            start.dx + midDx,
            start.dy,
            end.dx - midDx,
            end.dy,
            end.dx,
            end.dy,
          );
        for (final metric in path.computeMetrics()) {
          double d = 0;
          while (d < metric.length) {
            final next = math.min(d + 4, metric.length);
            canvas.drawPath(metric.extractPath(d, next), gp);
            d += 8;
          }
        }
      }
    }

    // 2. Draw loopback dashed rails for verify_gate(goto_node) / human_gate
    for (final n in nodes) {
      final isLoop = (n.kind == 'verify_gate' &&
              n.failStrategy == 'goto_node' &&
              n.gotoNodeId.isNotEmpty) ||
          (n.kind == 'human_gate' && n.gotoNodeId.isNotEmpty);
      if (!isLoop) continue;
      final src = rects[n.id];
      final dst = rects[n.gotoNodeId];
      if (src == null || dst == null || n.gotoNodeId == n.id) continue;

      final p = Paint()
        ..color = loopColor.withValues(alpha: 0.78)
        ..strokeWidth = 1.4
        ..style = PaintingStyle.stroke;

      final start = Offset(src.center.dx, src.bottom);
      final end = Offset(dst.center.dx, dst.bottom);
      final y = bottomRailY;
      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..lineTo(start.dx, y - 6)
        ..quadraticBezierTo(start.dx, y, start.dx - 6, y)
        ..lineTo(end.dx + 6, y)
        ..quadraticBezierTo(end.dx, y, end.dx, y - 6)
        ..lineTo(end.dx, end.dy + 4);

      for (final metric in path.computeMetrics()) {
        double d = 0;
        while (d < metric.length) {
          final next = math.min(d + 5, metric.length);
          canvas.drawPath(metric.extractPath(d, next), p);
          d += 9;
        }
      }
      final upArrow = Path()
        ..moveTo(end.dx, end.dy)
        ..lineTo(end.dx - 4, end.dy + 6)
        ..lineTo(end.dx + 4, end.dy + 6)
        ..close();
      canvas.drawPath(
        upArrow,
        Paint()
          ..color = loopColor
          ..style = PaintingStyle.fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FlowchartEdgePainter oldDelegate) => true;
}

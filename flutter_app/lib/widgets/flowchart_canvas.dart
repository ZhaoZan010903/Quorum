import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/quorum_models.dart';
import '../screens/settings_screen.dart';
import '../theme/quorum_theme.dart';
import 'emil_motion.dart';

/// True Visual Flowchart / DAG Canvas shared by BOTH:
/// - Settings Flowchart Designer (editable, with 1-click `+ 并行分支` & `+ 下游节点` actions)
/// - Workbench Live Run Monitor (live parallel branches pulsing simultaneously with status/score!)
class QuorumFlowchartCanvas extends StatelessWidget {
  const QuorumFlowchartCanvas({
    super.key,
    required this.nodes,
    required this.team,
    required this.selectedNodeId,
    required this.onSelectNode,
    this.nodeRuns = const [],
    this.editable = false,
    this.onAddParallelBranch,
    this.onAddDownstream,
  });

  final List<WishWorkflowNode> nodes;
  final List<WishTeamMember> team;
  final String selectedNodeId;
  final ValueChanged<WishWorkflowNode> onSelectNode;
  final List<WishWorkflowNodeRun> nodeRuns;
  final bool editable;
  final ValueChanged<WishWorkflowNode>? onAddParallelBranch;
  final ValueChanged<WishWorkflowNode>? onAddDownstream;

  static const double _cardW = 212;
  static const double _cardH = 104;
  static const double _colGap = 54;
  static const double _rowGap = 18;
  static const double _padX = 18;
  static const double _padY = 18;

  Map<String, List<String>> _effectiveDeps() {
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

    for (final n in nodes) {
      depthOf(n.id);
    }
    return col;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    if (nodes.isEmpty) return const SizedBox.shrink();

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
          (n.kind == 'verify_gate' && n.failStrategy == 'goto_node' && n.gotoNodeId.isNotEmpty) ||
          (n.kind == 'human_gate' && n.gotoNodeId.isNotEmpty),
    );

    final canvasW =
        _padX * 2 + (maxCol + 1) * _cardW + maxCol * _colGap;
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

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: canvasW,
        height: canvasH,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            // Smooth Bezier DAG edges + dashed loopback arcs
            Positioned.fill(
              child: CustomPaint(
                painter: _FlowchartEdgePainter(
                  nodes: nodes,
                  deps: deps,
                  rects: rects,
                  nodeRuns: nodeRuns,
                  lineColor: c.borderFocus,
                  activeColor: c.brandTeal,
                  loopColor: c.warning,
                  bottomRailY: _padY + contentH + 18,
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
                child: _buildNodeCard(context, c, nodes[i], i, columns[colsMap[nodes[i].id] ?? 0].length > 1),
              ),
          ],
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
    final selected = node.id == selectedNodeId;
    final nr = nodeRuns.where((r) => r.nodeId == node.id).firstOrNull;
    final isLive = nodeRuns.isNotEmpty;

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
        : describeWorkflowNodeActors(node, team);

    return Opacity(
      opacity: node.enabled ? 1.0 : 0.48,
      child: QuorumPressable(
        onTap: () => onSelectNode(node),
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
              const SizedBox(height: 5),
              // Node title
              Text(
                node.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.4,
                  fontWeight: FontWeight.w600,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(height: 2.5),
              // Actors / live verdict
              Expanded(
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.6,
                    color: c.textSecondary,
                  ),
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
                  if (editable && onAddParallelBranch != null)
                    Tooltip(
                      message: '在同列添加一个并行分支节点（同步执行）',
                      child: GestureDetector(
                        onTap: () => onAddParallelBranch!(node),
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
                  if (editable && onAddDownstream != null) ...[
                    const SizedBox(width: 4),
                    Tooltip(
                      message: '在右侧追加一个下游连接节点',
                      child: GestureDetector(
                        onTap: () => onAddDownstream!(node),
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
  });

  final List<WishWorkflowNode> nodes;
  final Map<String, List<String>> deps;
  final Map<String, Rect> rects;
  final List<WishWorkflowNodeRun> nodeRuns;
  final Color lineColor;
  final Color activeColor;
  final Color loopColor;
  final double bottomRailY;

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
        final isActive = statusById[upId] == 'passed' ||
            statusById[n.id] == 'running';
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

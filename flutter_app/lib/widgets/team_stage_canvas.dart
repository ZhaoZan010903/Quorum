import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/quorum_models.dart';
import '../theme/quorum_theme.dart';
import 'ai_chan_registry.dart';
import 'emil_motion.dart';

/// CC-haha-inspired Spatial Agent Teams Canvas with Orca-restrained surface craft:
/// - Tactical dot-grid canvas with subtle atmospheric radial aura
/// - Smooth anti-aliased Bezier org links connecting Leader -> Workers
/// - Large illustrated AI-chan character cards strictly faithful to each member's REAL model
/// - Direct click-to-inspect interaction + floating bottom quick-recruit dock
class TeamStageCanvas extends StatelessWidget {
  const TeamStageCanvas({
    super.key,
    required this.team,
    required this.selectedRoleKey,
    required this.showAiChan,
    required this.onSelectMember,
    required this.onQuickAddRole,
    this.providerLookup,
  });

  final List<WishTeamMember> team;
  final String selectedRoleKey;
  final bool showAiChan;
  final ValueChanged<WishTeamMember> onSelectMember;
  final ValueChanged<String> onQuickAddRole;
  final AgentProvider? Function(String providerId)? providerLookup;

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final leader = team.where((m) => m.isLeader).firstOrNull ??
        (team.isNotEmpty ? team.first : null);
    final workers = team.where((m) => m != leader).toList();

    final selectedMember = team
            .where((m) => m.roleKey == selectedRoleKey)
            .firstOrNull ??
        leader;
    final auraColor = selectedMember != null
        ? AiChanRegistry.forMember(selectedMember, team: team).accentFor(context)
        : c.brandTeal;

    return LayoutBuilder(
      builder: (ctx, box) {
        final availW = box.maxWidth.isFinite ? box.maxWidth : 640.0;
        // Responsive worker card sizing so 1050x800 and 1920x1080 both look balanced
        final cols = availW >= 620
            ? math.min(3, math.max(1, workers.length))
            : (availW >= 400 ? math.min(2, math.max(1, workers.length)) : 1);
        final cardW = ((availW - 44 - (cols - 1) * 14) / cols).clamp(158.0, 214.0);
        final leaderW = math.min(340.0, math.max(240.0, availW - 44));
        const leaderH = 136.0;
        const workerH = 204.0;
        const gapY = 44.0;
        const padTop = 22.0;
        const rowGap = 14.0;

        final workerRows = workers.isEmpty ? 0 : (workers.length / cols).ceil();
        final stageH = padTop +
            leaderH +
            (workerRows > 0
                ? gapY + workerRows * workerH + (workerRows - 1) * rowGap
                : 0) +
            74.0;

        // Compute deterministic node centers for crisp Bezier links
        final canvasW = math.max(availW, cols * cardW + (cols - 1) * 14 + 44);
        final leaderCenterX = canvasW / 2;
        final leaderBottomY = padTop + leaderH;

        final workerRects = <Rect>[];
        for (int i = 0; i < workers.length; i++) {
          final r = i ~/ cols;
          final cIdx = i % cols;
          final itemsInRow = math.min(cols, workers.length - r * cols);
          final rowW = itemsInRow * cardW + (itemsInRow - 1) * 14.0;
          final startX = (canvasW - rowW) / 2;
          final left = startX + cIdx * (cardW + 14.0);
          final top = padTop + leaderH + gapY + r * (workerH + rowGap);
          workerRects.add(Rect.fromLTWH(left, top, cardW, workerH));
        }

        return Container(
          color: c.bgApp,
          child: Stack(
            children: [
              // Layer 1: Tactical dot grid + subtle spotlight aura
              Positioned.fill(
                child: CustomPaint(
                  painter: _StageAtmospherePainter(
                    dotColor:
                        c.textMuted.withValues(alpha: isDark ? 0.14 : 0.16),
                    auraColor: auraColor.withValues(alpha: isDark ? 0.11 : 0.07),
                  ),
                ),
              ),

              // Layer 2: Scrollable spatial org graph
              Positioned.fill(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 62),
                  child: SizedBox(
                    width: canvasW,
                    height: stageH,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (leader != null && workerRects.isNotEmpty)
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _OrgBezierPainter(
                                origin: Offset(leaderCenterX, leaderBottomY),
                                targets: [
                                  for (int i = 0; i < workers.length; i++)
                                    (
                                      point: Offset(
                                        workerRects[i].center.dx,
                                        workerRects[i].top,
                                      ),
                                      color: AiChanRegistry.forMember(
                                        workers[i],
                                        team: team,
                                      ).accentFor(ctx),
                                      active: workers[i].roleKey ==
                                              selectedRoleKey ||
                                          leader.roleKey == selectedRoleKey,
                                    ),
                                ],
                                baseLineColor: c.borderStrong,
                              ),
                            ),
                          ),

                        // Leader Hero Character Card
                        if (leader != null)
                          Positioned(
                            left: leaderCenterX - leaderW / 2,
                            top: padTop,
                            width: leaderW,
                            height: leaderH,
                            child: _LeaderStageCard(
                              member: leader,
                              team: team,
                              provider: providerLookup?.call(leader.providerId),
                              selected: leader.roleKey == selectedRoleKey,
                              showAiChan: showAiChan,
                              onTap: () => onSelectMember(leader),
                            ),
                          ),

                        // Worker Character Cards
                        for (int i = 0; i < workers.length; i++)
                          Positioned.fromRect(
                            rect: workerRects[i],
                            child: _WorkerStageCard(
                              member: workers[i],
                              team: team,
                              provider:
                                  providerLookup?.call(workers[i].providerId),
                              selected: workers[i].roleKey == selectedRoleKey,
                              showAiChan: showAiChan,
                              onTap: () => onSelectMember(workers[i]),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),

              // Layer 3: Top-left stage status badge (Orca low-noise whisper)
              Positioned(
                left: 16,
                top: 12,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: c.bgSurface.withValues(alpha: 0.88),
                    borderRadius: BorderRadius.circular(QuorumRadius.pill),
                    border: Border.all(color: c.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      QuorumStatusDot(color: c.brandTeal, size: 6),
                      const SizedBox(width: 6),
                      Text(
                        '${team.length} 名成员 · 点击任意角色编辑',
                        style: TextStyle(
                          fontSize: QuorumType.badge,
                          fontWeight: FontWeight.w500,
                          color: c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Layer 4: Floating Bottom Quick-Recruit Dock (CC-haha studio bar)
              Positioned(
                left: 14,
                right: 14,
                bottom: 12,
                child: Center(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: c.bgSurface.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(QuorumRadius.pill),
                      border: Border.all(color: c.borderStrong),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black
                              .withValues(alpha: isDark ? 0.34 : 0.08),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 6, right: 6),
                            child: Text(
                              '招募成员',
                              style: TextStyle(
                                fontSize: QuorumType.badge,
                                fontWeight: FontWeight.w600,
                                color: c.textMuted,
                              ),
                            ),
                          ),
                          for (final item in const [
                            ('frontend', '+ 前端'),
                            ('backend', '+ 后端'),
                            ('designer', '+ 视觉'),
                            ('qa', '+ QA'),
                            ('custom', '+ 自定义'),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: QuorumPressable(
                                onTap: () => onQuickAddRole(item.$1),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: c.bgSubtle,
                                    borderRadius: BorderRadius.circular(
                                        QuorumRadius.pill),
                                  ),
                                  child: Text(
                                    item.$2,
                                    style: TextStyle(
                                      fontSize: QuorumType.badge,
                                      fontWeight: FontWeight.w600,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LeaderStageCard extends StatefulWidget {
  const _LeaderStageCard({
    required this.member,
    required this.team,
    required this.selected,
    required this.showAiChan,
    required this.onTap,
    this.provider,
  });

  final WishTeamMember member;
  final List<WishTeamMember> team;
  final AgentProvider? provider;
  final bool selected;
  final bool showAiChan;
  final VoidCallback onTap;

  @override
  State<_LeaderStageCard> createState() => _LeaderStageCardState();
}

class _LeaderStageCardState extends State<_LeaderStageCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final m = widget.member;
    final profile = AiChanRegistry.forMember(m, team: widget.team);
    final tint = profile.accentFor(context);
    final usable = widget.provider?.usable ?? true;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: QuorumMotion.fast,
          curve: QuorumMotion.easeOut,
          transform: Matrix4.translationValues(0, _hovered ? -2 : 0, 0),
          padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: BorderRadius.circular(QuorumRadius.lg),
            border: Border.all(
              color: widget.selected
                  ? tint
                  : (_hovered ? c.borderStrong : c.border),
              width: widget.selected ? 1.8 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: widget.selected
                    ? tint.withValues(alpha: isDark ? 0.24 : 0.14)
                    : Colors.black.withValues(alpha: isDark ? 0.26 : 0.05),
                blurRadius: widget.selected ? 22 : 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: [
              if (widget.showAiChan)
                Container(
                  width: 90,
                  height: 112,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(QuorumRadius.md),
                    gradient: RadialGradient(
                      center: const Alignment(0, 0.25),
                      radius: 0.9,
                      colors: [
                        tint.withValues(alpha: isDark ? 0.22 : 0.14),
                        tint.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                  child: Center(
                    child: AiChanBustPortrait(
                      profile: profile,
                      mood: AiChanMood.smile,
                      height: 108,
                      highlighted: widget.selected,
                    ),
                  ),
                )
              else
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: tint.withValues(alpha: 0.14),
                    border: Border.all(color: tint.withValues(alpha: 0.45)),
                  ),
                  child: Icon(Icons.workspace_premium_rounded,
                      size: 20, color: tint),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: tint.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'LEADER',
                            style: kMonoStyle.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: tint,
                            ),
                          ),
                        ),
                        if (widget.showAiChan)
                          Text(
                            profile.name,
                            style: TextStyle(
                              fontSize: QuorumType.badge,
                              fontWeight: FontWeight.w600,
                              color: tint,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      AiChanRegistry.formatLeaderTitle(m.roleTitle),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: QuorumType.body,
                        fontWeight: FontWeight.w700,
                        color: c.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        QuorumStatusDot(
                          color: usable ? c.success : c.warning,
                          size: 6,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            '${m.providerId} / ${m.model.isNotEmpty ? m.model : '默认'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: kMonoStyle.copyWith(
                              fontSize: QuorumType.badge,
                              color: c.textSecondary,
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
        ),
      ),
    );
  }
}

class _WorkerStageCard extends StatefulWidget {
  const _WorkerStageCard({
    required this.member,
    required this.team,
    required this.selected,
    required this.showAiChan,
    required this.onTap,
    this.provider,
  });

  final WishTeamMember member;
  final List<WishTeamMember> team;
  final AgentProvider? provider;
  final bool selected;
  final bool showAiChan;
  final VoidCallback onTap;

  @override
  State<_WorkerStageCard> createState() => _WorkerStageCardState();
}

class _WorkerStageCardState extends State<_WorkerStageCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final m = widget.member;
    final profile = AiChanRegistry.forMember(m, team: widget.team);
    final tint = profile.accentFor(context);
    final usable = widget.provider?.usable ?? true;
    final permLabel = switch (m.permissionMode) {
      'read-only' => '只读',
      'full-access' => '完全',
      _ => '写入',
    };

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: QuorumMotion.fast,
          curve: QuorumMotion.easeOut,
          transform: Matrix4.translationValues(0, _hovered ? -3 : 0, 0),
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: BorderRadius.circular(QuorumRadius.md),
            border: Border.all(
              color: widget.selected
                  ? tint
                  : (_hovered ? c.borderStrong : c.border),
              width: widget.selected ? 1.8 : 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: widget.selected
                    ? tint.withValues(alpha: isDark ? 0.22 : 0.14)
                    : Colors.black.withValues(alpha: isDark ? 0.22 : 0.045),
                blurRadius: widget.selected ? 18 : 10,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(QuorumRadius.md - 1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top illustrated character zone
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          tint.withValues(alpha: isDark ? 0.15 : 0.09),
                          c.bgSurface,
                        ],
                      ),
                    ),
                    child: Stack(
                      children: [
                        if (widget.showAiChan)
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: AiChanBustPortrait(
                                profile: profile,
                                mood: AiChanRegistry.idleMoodForMember(m),
                                height: 124,
                                highlighted: widget.selected,
                              ),
                            ),
                          )
                        else
                          Center(
                            child: Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: tint.withValues(alpha: 0.14),
                                border: Border.all(
                                    color: tint.withValues(alpha: 0.4)),
                              ),
                              child: Center(
                                child: Text(
                                  m.roleTitle.isNotEmpty
                                      ? m.roleTitle.substring(0, 1)
                                      : 'W',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: tint,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        // Top-left honest AI-chan badge
                        if (widget.showAiChan)
                          Positioned(
                            left: 8,
                            top: 7,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: c.bgSurface.withValues(alpha: 0.88),
                                borderRadius:
                                    BorderRadius.circular(QuorumRadius.xs),
                                border: Border.all(
                                    color: tint.withValues(alpha: 0.3)),
                              ),
                              child: Text(
                                profile.name,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: tint,
                                ),
                              ),
                            ),
                          ),
                        // Top-right live availability dot
                        Positioned(
                          right: 9,
                          top: 10,
                          child: QuorumStatusDot(
                            color: usable ? c.success : c.warning,
                            size: 6.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Bottom crisp Orca metadata footer
                Container(
                  padding: const EdgeInsets.fromLTRB(10, 7, 10, 9),
                  decoration: BoxDecoration(
                    color: c.bgSurface,
                    border: Border(top: BorderSide(color: c.border)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.roleTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: QuorumType.control,
                          fontWeight: FontWeight.w600,
                          color: c.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              m.model.isNotEmpty ? m.model : m.providerId,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: kMonoStyle.copyWith(
                                fontSize: 10.5,
                                color: c.textMuted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1),
                            decoration: BoxDecoration(
                              color: c.bgSubtle,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              permLabel,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w500,
                                color: c.textSecondary,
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
          ),
        ),
      ),
    );
  }
}

class _StageAtmospherePainter extends CustomPainter {
  const _StageAtmospherePainter({
    required this.dotColor,
    required this.auraColor,
  });

  final Color dotColor;
  final Color auraColor;

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle radial spotlight centered behind the Leader & upper stage
    final center = Offset(size.width * 0.5, 110);
    final auraPaint = Paint()
      ..shader = RadialGradient(
        colors: [auraColor, auraColor.withValues(alpha: 0)],
      ).createShader(Rect.fromCircle(center: center, radius: 260));
    canvas.drawCircle(center, 260, auraPaint);

    // Fine 22px tactical dot grid
    final dotPaint = Paint()..color = dotColor;
    const step = 22.0;
    for (double y = 14; y < size.height; y += step) {
      for (double x = 14; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 0.95, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StageAtmospherePainter old) =>
      old.dotColor != dotColor || old.auraColor != auraColor;
}

class _OrgBezierPainter extends CustomPainter {
  const _OrgBezierPainter({
    required this.origin,
    required this.targets,
    required this.baseLineColor,
  });

  final Offset origin;
  final List<({Offset point, Color color, bool active})> targets;
  final Color baseLineColor;

  @override
  void paint(Canvas canvas, Size size) {
    for (final t in targets) {
      final dy = (t.point.dy - origin.dy).abs();
      final ctrl = math.max(24.0, dy * 0.52);
      final path = Path()
        ..moveTo(origin.dx, origin.dy)
        ..cubicTo(
          origin.dx,
          origin.dy + ctrl,
          t.point.dx,
          t.point.dy - ctrl,
          t.point.dx,
          t.point.dy,
        );
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = t.active ? 1.8 : 1.25
        ..color = t.active
            ? t.color.withValues(alpha: 0.65)
            : baseLineColor.withValues(alpha: 0.85);
      canvas.drawPath(path, paint);

      // Anchor dot at Worker card top
      canvas.drawCircle(
        t.point,
        t.active ? 3.2 : 2.4,
        Paint()..color = t.active ? t.color : baseLineColor,
      );
    }
    // Origin anchor dot beneath Leader card
    canvas.drawCircle(
      origin,
      3.4,
      Paint()..color = baseLineColor,
    );
  }

  @override
  bool shouldRepaint(covariant _OrgBezierPainter old) =>
      old.origin != origin ||
      old.targets.length != targets.length ||
      old.baseLineColor != baseLineColor;
}

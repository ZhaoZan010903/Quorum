import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/quorum_models.dart';
import '../theme/quorum_theme.dart';
import 'ai_chan_registry.dart';
import 'emil_motion.dart';

/// Tactical Visual-Novel Roundtable Stage combining:
/// - Transparent standing portraits & mood-synced expressions from `lmy414/ai-chan-sheets`
/// - CC-haha-inspired live message flight trajectories (`from -> to` luminous arcs)
/// - Orca-restrained tactical dot grid & low-noise ambient spotlighting
/// - Click-to-filter interaction on any standing AI-chan cast member
class AiChanRoundtableStage extends StatefulWidget {
  const AiChanRoundtableStage({
    super.key,
    required this.members,
    required this.allTeam,
    required this.messages,
    required this.runStatus,
    this.selectedRoleTitle = '',
    required this.onSelectRole,
  });

  final List<WishTeamMember> members;
  final List<WishTeamMember> allTeam;
  final List<WishMessage> messages;
  final String runStatus;
  final String selectedRoleTitle;
  final ValueChanged<String> onSelectRole;

  @override
  State<AiChanRoundtableStage> createState() => _AiChanRoundtableStageState();
}

class _AiChanRoundtableStageState extends State<AiChanRoundtableStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flightCtrl;

  bool get _isLive => widget.runStatus == 'running';

  @override
  void initState() {
    super.initState();
    _flightCtrl = AnimationController(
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
      if (!_flightCtrl.isAnimating) _flightCtrl.repeat();
    } else {
      if (_flightCtrl.isAnimating) _flightCtrl.stop();
    }
  }

  @override
  void dispose() {
    _flightCtrl.dispose();
    super.dispose();
  }

  String _stanceOf(WishMessage m) {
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

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final members = widget.members;
    if (members.isEmpty) return const SizedBox.shrink();

    // Order cast so Leader stands heroically centered when >= 3 members
    final ordered = <WishTeamMember>[];
    final leader = members.where((m) => m.isLeader).firstOrNull;
    final others = members.where((m) => m != leader).toList();
    if (leader != null && others.length >= 2) {
      final half = others.length ~/ 2;
      ordered.addAll(others.take(half));
      ordered.add(leader);
      ordered.addAll(others.skip(half));
    } else {
      ordered.addAll(members);
    }

    final latestMsg = widget.messages.isNotEmpty ? widget.messages.last : null;
    final hasCharter = widget.messages.any((m) => m.kind == 'consensus');
    final latestRound = widget.messages.fold<int>(
      0,
      (mx, m) => m.round > mx ? m.round : mx,
    );

    // Compute per-member stance & mood
    final stances = <String, String>{};
    int greenCount = 0;
    for (final m in ordered) {
      final mine = widget.messages
          .where((msg) => msg.roleTitle == m.roleTitle)
          .toList();
      final last = mine.isNotEmpty ? mine.last : null;
      final st = last == null ? 'waiting' : _stanceOf(last);
      stances[m.roleTitle] = st;
      if (st == 'green' || st == 'amend' || st == 'consensus') {
        greenCount++;
      }
    }

    // Active spotlight index + message flight source -> target indices
    int speakerIdx = latestMsg != null
        ? ordered.indexWhere((m) => m.roleTitle == latestMsg.roleTitle)
        : -1;
    if (speakerIdx < 0 && leader != null) {
      speakerIdx = ordered.indexOf(leader);
    }
    final flightTargets = <int>[];
    if (latestMsg != null && speakerIdx >= 0) {
      final replyTarget = latestMsg.replyTo.replaceFirst('@', '').trim();
      if (replyTarget.contains('全体') || replyTarget.isEmpty) {
        for (int i = 0; i < ordered.length; i++) {
          if (i != speakerIdx) flightTargets.add(i);
        }
      } else {
        final ti = ordered.indexWhere(
          (m) => m.roleTitle == replyTarget || replyTarget.contains(m.roleTitle),
        );
        if (ti >= 0 && ti != speakerIdx) {
          flightTargets.add(ti);
        }
      }
    }

    final spotlightProfile = speakerIdx >= 0
        ? AiChanRegistry.forMember(ordered[speakerIdx], team: widget.allTeam)
        : AiChanRegistry.claude;
    final spotlightColor = spotlightProfile.accentFor(context);
    final allGreen = greenCount >= ordered.length;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: allGreen ? c.success.withValues(alpha: 0.42) : c.borderStrong,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Column(
          children: [
            // Top Tactical Stage HUD Bar
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
              decoration: BoxDecoration(
                color: c.bgSubtle.withValues(alpha: 0.55),
                border: Border(bottom: BorderSide(color: c.border)),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      QuorumStatusDot(
                        color: allGreen ? c.success : spotlightColor,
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
                      if (widget.selectedRoleTitle.isNotEmpty)
                        QuorumPressable(
                          onTap: () => widget.onSelectRole(''),
                          child: QuorumPill(
                            label: '筛选: ${widget.selectedRoleTitle} ×',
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
                            ? '🟢 全员亮绿灯 ($greenCount/${ordered.length})'
                            : '🟢 绿灯进度 $greenCount/${ordered.length}',
                        bg: allGreen ? c.successSoft : c.bgSurface,
                        fg: allGreen ? c.success : c.textSecondary,
                      ),
                      if (hasCharter)
                        QuorumPill(
                          label: '✦ Leader 已终局拍板',
                          bg: c.accentSoft,
                          fg: c.accent,
                        ),
                    ],
                  ),
                ],
              ),
            ),

            // Standing AI-chan Cast Stage + Message Flight Arcs
            SizedBox(
              height: 222,
              width: double.infinity,
              child: LayoutBuilder(
                builder: (ctx, box) {
                  return Stack(
                    children: [
                      // 1. Subtle tactical dot grid + soft active-speaker radial aura
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _StageBackdropPainter(
                            dotColor: c.borderStrong.withValues(alpha: 0.45),
                            auraColor: spotlightColor,
                            speakerFraction: ordered.isNotEmpty && speakerIdx >= 0
                                ? (speakerIdx + 0.5) / ordered.length
                                : 0.5,
                          ),
                        ),
                      ),

                      // 2. Animated CC-haha style Message Flight Arcs (speaker -> target(s))
                      if (speakerIdx >= 0 && flightTargets.isNotEmpty)
                        Positioned.fill(
                          child: AnimatedBuilder(
                            animation: _flightCtrl,
                            builder: (_, _) => CustomPaint(
                              painter: _MessageFlightPainter(
                                count: ordered.length,
                                fromIdx: speakerIdx,
                                toIndices: flightTargets,
                                beamColor: spotlightColor,
                                phase: _isLive ? _flightCtrl.value : 0.65,
                                animateOrb: _isLive,
                              ),
                            ),
                          ),
                        ),

                      // 3. Standing AI-chan Cast Members (click any character to filter!)
                      Positioned.fill(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (int i = 0; i < ordered.length; i++)
                                Expanded(
                                  child: _buildCastSlot(
                                    context,
                                    c,
                                    ordered[i],
                                    stances[ordered[i].roleTitle] ?? 'waiting',
                                    isSpeaker: i == speakerIdx,
                                    isFiltered: widget.selectedRoleTitle ==
                                        ordered[i].roleTitle,
                                    anyFiltered:
                                        widget.selectedRoleTitle.isNotEmpty,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCastSlot(
    BuildContext context,
    QuorumColors c,
    WishTeamMember mem,
    String stance, {
    required bool isSpeaker,
    required bool isFiltered,
    required bool anyFiltered,
  }) {
    final profile = AiChanRegistry.forMember(mem, team: widget.allTeam);
    final tint = profile.accentFor(context);
    final mood = AiChanRegistry.moodForStance(stance);
    final active = anyFiltered ? isFiltered : (isSpeaker || stance == 'green' || stance == 'consensus');

    final Color stColor = switch (stance) {
      'green' || 'consensus' => c.success,
      'amend' => c.warning,
      'object' || 'error' => c.danger,
      'thinking' => tint,
      'proposal' => c.accent,
      _ => c.textMuted,
    };
    final String stText = switch (stance) {
      'consensus' => '✦ 拍板定案',
      'green' => '🟢 亮绿灯',
      'amend' => '🟡 补丁绿灯',
      'object' => '🔴 提异议',
      'thinking' => '💭 思考中',
      'error' => '异常',
      'proposal' => '已提案',
      _ => '候场中',
    };

    return Tooltip(
      message: '${mem.roleTitle} · ${profile.name}\n点击可筛选只看她的发言',
      child: QuorumPressable(
        onTap: () => widget.onSelectRole(
          isFiltered ? '' : mem.roleTitle,
        ),
        scaleDown: 0.98,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            // Standing portrait + floating mood expression bubble
            Expanded(
              child: Stack(
                alignment: Alignment.bottomCenter,
                clipBehavior: Clip.none,
                children: [
                  // Subtle glowing ground ring under active/green character
                  if (isSpeaker || stance == 'green' || isFiltered)
                    Positioned(
                      bottom: 2,
                      child: Container(
                        width: 78,
                        height: 16,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(40),
                          color: (stance == 'green' ? c.success : tint)
                              .withValues(alpha: 0.16),
                          border: Border.all(
                            color: (stance == 'green' ? c.success : tint)
                                .withValues(alpha: 0.35),
                          ),
                        ),
                      ),
                    ),
                  // Full transparent standing AI-chan portrait
                  AiChanStandPortrait(
                    profile: profile,
                    height: mem.isLeader ? 150 : 138,
                    active: active,
                  ),
                  // Floating mood expression close-up badge when she has a live reaction!
                  if (stance != 'waiting')
                    Positioned(
                      top: 2,
                      right: 6,
                      child: AiChanAvatar(
                        profile: profile,
                        mood: mood,
                        size: 30,
                        statusColor: stColor,
                        highlighted: isSpeaker || stance == 'green',
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 5),
            // Crisp Role + AI-chan Nameplate + Live Green-Light Pill
            Container(
              constraints: const BoxConstraints(maxWidth: 166),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: isFiltered
                    ? tint.withValues(alpha: 0.14)
                    : (stance == 'green'
                        ? c.successSoft.withValues(alpha: 0.85)
                        : c.bgApp.withValues(alpha: 0.92)),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isFiltered
                      ? tint
                      : (stance == 'green'
                          ? c.success.withValues(alpha: 0.45)
                          : (isSpeaker
                              ? tint.withValues(alpha: 0.5)
                              : c.border)),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    mem.roleTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: QuorumType.caption,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          profile.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: QuorumType.badge,
                            fontWeight: FontWeight.w500,
                            color: tint,
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        stText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: QuorumType.badge,
                          fontWeight: FontWeight.w600,
                          color: stColor,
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
    );
  }
}

class _StageBackdropPainter extends CustomPainter {
  _StageBackdropPainter({
    required this.dotColor,
    required this.auraColor,
    required this.speakerFraction,
  });

  final Color dotColor;
  final Color auraColor;
  final double speakerFraction;

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Soft radial spotlight behind active speaker
    final center = Offset(size.width * speakerFraction, size.height * 0.52);
    final aura = Paint()
      ..shader = RadialGradient(
        colors: [
          auraColor.withValues(alpha: 0.14),
          auraColor.withValues(alpha: 0.04),
          Colors.transparent,
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: size.height * 0.95));
    canvas.drawRect(Offset.zero & size, aura);

    // 2. Ultra-clean tactical dot matrix
    final dp = Paint()..color = dotColor;
    const step = 20.0;
    for (double y = 12; y < size.height - 6; y += step) {
      for (double x = 14; x < size.width - 8; x += step) {
        canvas.drawCircle(Offset(x, y), 0.85, dp);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _StageBackdropPainter oldDelegate) =>
      oldDelegate.speakerFraction != speakerFraction ||
      oldDelegate.auraColor != auraColor ||
      oldDelegate.dotColor != dotColor;
}

class _MessageFlightPainter extends CustomPainter {
  _MessageFlightPainter({
    required this.count,
    required this.fromIdx,
    required this.toIndices,
    required this.beamColor,
    required this.phase,
    required this.animateOrb,
  });

  final int count;
  final int fromIdx;
  final List<int> toIndices;
  final Color beamColor;
  final double phase;
  final bool animateOrb;

  @override
  void paint(Canvas canvas, Size size) {
    if (count < 2) return;
    final usableW = size.width - 24;
    double xOf(int idx) => 12 + (idx + 0.5) * (usableW / count);
    final anchorY = size.height * 0.28;

    final src = Offset(xOf(fromIdx), anchorY);
    final linePaint = Paint()
      ..color = beamColor.withValues(alpha: 0.32)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    for (final ti in toIndices) {
      final dst = Offset(xOf(ti), anchorY);
      final midX = (src.dx + dst.dx) / 2;
      final lift = math.min(44.0, (dst.dx - src.dx).abs() * 0.14 + 18);
      final ctrl = Offset(midX, math.max(8.0, anchorY - lift));

      final path = Path()
        ..moveTo(src.dx, src.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, dst.dx, dst.dy);

      // Dashed trajectory curve
      for (final metric in path.computeMetrics()) {
        double d = 0;
        while (d < metric.length) {
          final next = math.min(d + 5, metric.length);
          canvas.drawPath(metric.extractPath(d, next), linePaint);
          d += 9;
        }
        if (animateOrb) {
          final t = (phase % 1.0) * metric.length;
          final pos = metric.getTangentForOffset(t)?.position;
          if (pos != null) {
            canvas.drawCircle(
              pos,
              5.5,
              Paint()..color = beamColor.withValues(alpha: 0.24),
            );
            canvas.drawCircle(
              pos,
              2.8,
              Paint()..color = beamColor,
            );
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MessageFlightPainter oldDelegate) => true;
}

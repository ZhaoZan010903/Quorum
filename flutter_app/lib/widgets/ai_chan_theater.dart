import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/quorum_models.dart';
import '../theme/quorum_theme.dart';
import 'ai_chan_registry.dart';
import 'emil_motion.dart';

/// Realistic 2.5D Visual-Novel Roundtable Conference Room:
/// - High-res half-body bust portraits (`AiChanBustPortrait`) seated around a central
///   frosted elliptical conference table (zero horizontal squishing, zero shoe-pill bugs!)
/// - Automatic 8-expression inference (smile / calm / surprised / shy / pout / happy / serious / sad)
/// - Directed luminous speech beams + arrowheads shooting ACROSS the round table from Speaker -> Listener(s)
/// - Live Visual-Novel Speech Bubble Dock directly beneath the table showing WHO is talking to WHOM & WHAT they say
/// - Bidirectional sync with the right Chat Log (clicking any message replays that exact roundtable moment!)
class AiChanRoundtableStage extends StatefulWidget {
  const AiChanRoundtableStage({
    super.key,
    required this.members,
    required this.allTeam,
    required this.messages,
    required this.runStatus,
    this.selectedRoleTitle = '',
    required this.onSelectRole,
    this.focusedMessageId,
    this.onClearFocusMessage,
  });

  final List<WishTeamMember> members;
  final List<WishTeamMember> allTeam;
  final List<WishMessage> messages;
  final String runStatus;
  final String selectedRoleTitle;
  final ValueChanged<String> onSelectRole;
  final String? focusedMessageId;
  final VoidCallback? onClearFocusMessage;

  @override
  State<AiChanRoundtableStage> createState() => _AiChanRoundtableStageState();
}

class _AiChanRoundtableStageState extends State<AiChanRoundtableStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _beamCtrl;

  bool get _isLive => widget.runStatus == 'running';

  @override
  void initState() {
    super.initState();
    _beamCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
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
      if (!_beamCtrl.isAnimating) _beamCtrl.repeat();
    } else {
      if (_beamCtrl.isAnimating) _beamCtrl.stop();
    }
  }

  @override
  void dispose() {
    _beamCtrl.dispose();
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

  static String cleanDialogueExcerpt(String raw, {int maxChars = 150}) {
    final stripped = raw
        .replaceAll(RegExp(r'\[(?:GREEN|AGREE|AMEND|OBJECT|COUNTER)\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' [代码片段] ')
        .replaceAll(RegExp(r'[#*`>_]+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (stripped.length <= maxChars) return stripped;
    return '${stripped.substring(0, maxChars).trimRight()}…';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final members = widget.members;
    if (members.isEmpty) return const SizedBox.shrink();

    // Seat ordering: Leader takes top-left honored seat (index 0), followed by teammates
    final ordered = <WishTeamMember>[];
    final leader = members.where((m) => m.isLeader).firstOrNull;
    if (leader != null) ordered.add(leader);
    for (final m in members) {
      if (m != leader) ordered.add(m);
    }

    // Determine focused message (user-selected replay turn OR latest live message)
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
    final latestRound = activeMessages.fold<int>(
      0,
      (mx, m) => m.round > mx ? m.round : mx,
    );

    // Compute per-member stance & latest message up to the focused moment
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

    // Speaker & Listener target(s) for directed cross-table beam
    int speakerIdx = activeMsg != null
        ? ordered.indexWhere((m) => m.roleTitle == activeMsg.roleTitle)
        : -1;
    if (speakerIdx < 0 && ordered.isNotEmpty) speakerIdx = 0;

    final targetIndices = <int>[];
    String targetLabel = '全体成员';
    if (activeMsg != null && speakerIdx >= 0) {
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

    final speakerMember =
        speakerIdx >= 0 ? ordered[speakerIdx] : ordered.first;
    final speakerProfile =
        AiChanRegistry.forMember(speakerMember, team: widget.allTeam);
    final speakerColor = speakerProfile.accentFor(context);
    final speakerStance =
        activeMsg != null ? stanceOf(activeMsg) : (stances[speakerMember.roleTitle] ?? 'waiting');
    final speakerMood = AiChanRegistry.inferMood(
      stance: speakerStance,
      content: activeMsg?.content ?? '',
      isLeader: speakerMember.isLeader,
      allGreen: allGreen,
    );

    // Split members into Top Seats and Bottom Seats around the central elliptical conference table
    final topCount = ordered.length <= 2
        ? ordered.length
        : (ordered.length == 3 ? 1 : (ordered.length / 2).ceil());
    final topSeats = ordered.take(topCount).toList();
    final bottomSeats = ordered.skip(topCount).toList();

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: allGreen
              ? c.success.withValues(alpha: 0.42)
              : c.borderStrong,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── 1. Top Director HUD Bar (Crisp high-contrast status, ZERO neon mud!) ──
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 9),
              decoration: BoxDecoration(
                color: c.bgSubtle.withValues(alpha: 0.6),
                border: Border(bottom: BorderSide(color: c.border)),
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
                            color: allGreen ? c.success : speakerColor,
                            pulse: _isLive && !hasCharter,
                            size: 7.5,
                          ),
                          Text(
                            'AI 娘圆桌剧场 · 绿灯表决台',
                            style: TextStyle(
                              fontSize: QuorumType.control,
                              fontWeight: FontWeight.w700,
                              color: c.textPrimary,
                            ),
                          ),
                          if (latestRound > 0)
                            QuorumPill(label: 'R$latestRound', mono: true),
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
                            bg: allGreen
                                ? c.success.withValues(alpha: isDark ? 0.18 : 0.11)
                                : c.bgSurface,
                            fg: allGreen ? c.success : c.textSecondary,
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
                  const SizedBox(height: 6),
                  // Instant "Who is talking to Whom" Action Ticker
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: speakerColor.withValues(
                              alpha: isDark ? 0.18 : 0.10),
                          borderRadius: BorderRadius.circular(QuorumRadius.xs),
                          border: Border.all(
                              color: speakerColor.withValues(alpha: 0.35)),
                        ),
                        child: Text(
                          activeMsg != null
                              ? '${speakerMember.roleTitle}  ──▶  @$targetLabel'
                              : (_isLive
                                  ? '全体成员正在并发思考第一轮方案...'
                                  : '点击任意座位可筛选她的发言记录'),
                          style: TextStyle(
                            fontSize: QuorumType.badge,
                            fontWeight: FontWeight.w600,
                            color: speakerColor,
                          ),
                        ),
                      ),
                      if (isReplaying && widget.onClearFocusMessage != null)
                        QuorumPressable(
                          onTap: widget.onClearFocusMessage!,
                          child: QuorumPill(
                            label: '回放第 ${focusedIdx + 1} 条 · 回到实时 ×',
                            bg: c.warningSoft,
                            fg: c.warning,
                          ),
                        ),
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
                ],
              ),
            ),

            // ── 2. Realistic 2.5D Round Conference Table + Large Bust Portraits ──
            LayoutBuilder(
              builder: (ctx, box) {
                final stageW = box.maxWidth.isFinite ? box.maxWidth : 480.0;
                final hasBottom = bottomSeats.isNotEmpty;
                const seatH = 152.0;
                const tableH = 64.0;
                const padX = 12.0;
                const padY = 10.0;
                const gap = 6.0;
                final totalH = padY * 2 +
                    seatH +
                    gap +
                    tableH +
                    (hasBottom ? gap + seatH : 0);

                // Compute exact seat centers for crisp cross-table directed speech beams
                final seatAnchors = <Offset>[];
                final topRowY = padY + seatH;
                for (int i = 0; i < topSeats.length; i++) {
                  final segW = (stageW - padX * 2) / topSeats.length;
                  seatAnchors.add(Offset(padX + (i + 0.5) * segW, topRowY - 6));
                }
                final bottomRowTopY = padY + seatH + gap + tableH + gap;
                for (int i = 0; i < bottomSeats.length; i++) {
                  final segW = (stageW - padX * 2) / bottomSeats.length;
                  seatAnchors
                      .add(Offset(padX + (i + 0.5) * segW, bottomRowTopY + 6));
                }
                final tableCenterY = padY + seatH + gap + tableH / 2;

                return SizedBox(
                  height: totalH,
                  width: double.infinity,
                  child: Stack(
                    children: [
                      // Layer A: Subtle conference room backdrop + soft radial aura
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _ConferenceRoomPainter(
                            dotColor: c.borderStrong
                                .withValues(alpha: isDark ? 0.35 : 0.42),
                            auraColor: speakerColor,
                            auraCenter: speakerIdx >= 0 &&
                                    speakerIdx < seatAnchors.length
                                ? seatAnchors[speakerIdx]
                                : Offset(stageW / 2, tableCenterY),
                            tableRect: Rect.fromCenter(
                              center: Offset(stageW / 2, tableCenterY),
                              width: (stageW * 0.72).clamp(210.0, 420.0),
                              height: tableH - 8,
                            ),
                            isDark: isDark,
                            allGreen: allGreen,
                            accent: allGreen ? c.success : speakerColor,
                          ),
                        ),
                      ),

                      // Layer B: Directed Cross-Table Speech Beam + Animated Light Orb
                      if (activeMsg != null &&
                          speakerIdx >= 0 &&
                          speakerIdx < seatAnchors.length &&
                          targetIndices.isNotEmpty)
                        Positioned.fill(
                          child: AnimatedBuilder(
                            animation: _beamCtrl,
                            builder: (_, _) => CustomPaint(
                              painter: _TableSpeechBeamPainter(
                                from: seatAnchors[speakerIdx],
                                targets: [
                                  for (final ti in targetIndices)
                                    if (ti >= 0 && ti < seatAnchors.length)
                                      seatAnchors[ti],
                                ],
                                tableCenter: Offset(stageW / 2, tableCenterY),
                                color: speakerColor,
                                phase: _isLive ? _beamCtrl.value : 0.72,
                                animate: _isLive,
                              ),
                            ),
                          ),
                        ),

                      // Layer C: Central Conference Table Status Emblem
                      Positioned(
                        left: 0,
                        right: 0,
                        top: tableCenterY - 19,
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 5),
                            decoration: BoxDecoration(
                              color: c.bgSurface.withValues(alpha: 0.94),
                              borderRadius:
                                  BorderRadius.circular(QuorumRadius.pill),
                              border: Border.all(
                                color: (allGreen ? c.success : speakerColor)
                                    .withValues(alpha: 0.42),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                      alpha: isDark ? 0.28 : 0.06),
                                  blurRadius: 10,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  allGreen
                                      ? Icons.verified_rounded
                                      : Icons.record_voice_over_rounded,
                                  size: 13,
                                  color: allGreen ? c.success : speakerColor,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  allGreen
                                      ? '圆桌达成共识 · $greenCount/${ordered.length} 绿灯'
                                      : (activeMsg != null
                                          ? '第 ${activeMsg.round > 0 ? activeMsg.round : 1} 轮交锋中'
                                          : '圆桌会议就绪'),
                                  style: TextStyle(
                                    fontSize: QuorumType.badge,
                                    fontWeight: FontWeight.w700,
                                    color: c.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      // Layer D: Top Seated AI-chans
                      Positioned(
                        left: padX,
                        right: padX,
                        top: padY,
                        height: seatH,
                        child: Row(
                          children: [
                            for (int i = 0; i < topSeats.length; i++) ...[
                              if (i > 0) const SizedBox(width: 10),
                              Expanded(
                                child: _buildSeatCard(
                                  context,
                                  c,
                                  topSeats[i],
                                  stance: stances[topSeats[i].roleTitle] ??
                                      'waiting',
                                  lastMsg: lastMsgByRole[topSeats[i].roleTitle],
                                  isSpeaker: activeMsg != null &&
                                      i == speakerIdx,
                                  isListener: activeMsg != null &&
                                      targetIndices.contains(i) &&
                                      targetIndices.length == 1,
                                  isFiltered: widget.selectedRoleTitle ==
                                      topSeats[i].roleTitle,
                                  anyFiltered:
                                      widget.selectedRoleTitle.isNotEmpty,
                                  allGreen: allGreen,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      // Layer E: Bottom Seated AI-chans
                      if (hasBottom)
                        Positioned(
                          left: padX,
                          right: padX,
                          top: bottomRowTopY,
                          height: seatH,
                          child: Row(
                            children: [
                              for (int i = 0; i < bottomSeats.length; i++) ...[
                                if (i > 0) const SizedBox(width: 10),
                                Expanded(
                                  child: _buildSeatCard(
                                    context,
                                    c,
                                    bottomSeats[i],
                                    stance: stances[bottomSeats[i].roleTitle] ??
                                        'waiting',
                                    lastMsg: lastMsgByRole[
                                        bottomSeats[i].roleTitle],
                                    isSpeaker: activeMsg != null &&
                                        (topCount + i) == speakerIdx,
                                    isListener: activeMsg != null &&
                                        targetIndices.contains(topCount + i) &&
                                        targetIndices.length == 1,
                                    isFiltered: widget.selectedRoleTitle ==
                                        bottomSeats[i].roleTitle,
                                    anyFiltered:
                                        widget.selectedRoleTitle.isNotEmpty,
                                    allGreen: allGreen,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),

            // ── 3. Visual-Novel Live Speech Bubble Dock (WHO says WHAT to WHOM!) ──
            _buildLiveSpeechBubbleDock(
              context,
              c,
              isDark: isDark,
              speaker: speakerMember,
              profile: speakerProfile,
              mood: speakerMood,
              stance: speakerStance,
              msg: activeMsg,
              targetLabel: targetLabel,
              isLive: _isLive,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSeatCard(
    BuildContext context,
    QuorumColors c,
    WishTeamMember mem, {
    required String stance,
    required WishMessage? lastMsg,
    required bool isSpeaker,
    required bool isListener,
    required bool isFiltered,
    required bool anyFiltered,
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

    final Color stColor = switch (stance) {
      'green' || 'consensus' => c.success,
      'amend' => c.warning,
      'object' || 'error' => c.danger,
      'thinking' => tint,
      'proposal' => c.accent,
      _ => c.textMuted,
    };

    final String reactionChip = switch (stance) {
      'consensus' => '✦ 拍板定案',
      'green' => '🟢 亮绿灯',
      'amend' => '🟡 附条件',
      'object' => '💢 提异议',
      'thinking' => '💭 思考中',
      'error' => '💔 异常',
      'proposal' => mood == AiChanMood.surprised ? '⚡ 发现隐患' : '💬 已提案',
      _ => isListener ? '👀 倾听中' : '候场中',
    };

    final active = anyFiltered
        ? isFiltered
        : (isSpeaker || isListener || stance != 'waiting');

    final borderColor = isFiltered
        ? tint
        : (isSpeaker
            ? tint.withValues(alpha: 0.85)
            : (isListener
                ? c.accent.withValues(alpha: 0.65)
                : (stance == 'green'
                    ? c.success.withValues(alpha: 0.45)
                    : c.border)));

    return Tooltip(
      message:
          '${mem.roleTitle}（${profile.name} · $moodText）\n点击筛选她的全部发言',
      child: QuorumPressable(
        onTap: () => widget.onSelectRole(isFiltered ? '' : mem.roleTitle),
        scaleDown: 0.985,
        child: AnimatedContainer(
          duration: QuorumMotion.fast,
          curve: QuorumMotion.easeOut,
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: BorderRadius.circular(QuorumRadius.md),
            border: Border.all(
              color: borderColor,
              width: (isSpeaker || isFiltered) ? 1.8 : 1.0,
            ),
            boxShadow: (isSpeaker || isFiltered)
                ? [
                    BoxShadow(
                      color: tint.withValues(alpha: isDark ? 0.25 : 0.14),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : [
                    BoxShadow(
                      color:
                          Colors.black.withValues(alpha: isDark ? 0.18 : 0.03),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(QuorumRadius.md - 1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top: LARGE High-Res Dynamic Expression Bust Portrait + Floating Reaction Pill
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          (isSpeaker ? tint : stColor)
                              .withValues(alpha: isDark ? 0.16 : 0.08),
                          c.bgSurface,
                        ],
                      ),
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // Centered LARGE High-Res Bust Portrait (104px tall, faces clearly visible!)
                        Positioned.fill(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: AiChanBustPortrait(
                              profile: profile,
                              mood: mood,
                              height: 104,
                              active: active,
                              highlighted: isSpeaker || isFiltered,
                            ),
                          ),
                        ),
                        // Top-left: Speaker / Leader badge
                        Positioned(
                          left: 6,
                          top: 6,
                          child: isSpeaker
                              ? Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: tint,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    stance == 'thinking' ? '思考中' : '发言中',
                                    style: const TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                )
                              : (isListener
                                  ? Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: c.accentSoft,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                            color: c.accent
                                                .withValues(alpha: 0.4)),
                                      ),
                                      child: Text(
                                        '@被点名',
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700,
                                          color: c.accent,
                                        ),
                                      ),
                                    )
                                  : (mem.isLeader
                                      ? Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 5, vertical: 1.5),
                                          decoration: BoxDecoration(
                                            color: c.bgSurface
                                                .withValues(alpha: 0.9),
                                            borderRadius:
                                                BorderRadius.circular(4),
                                            border: Border.all(
                                                color: tint
                                                    .withValues(alpha: 0.35)),
                                          ),
                                          child: Text(
                                            'LEADER',
                                            style: kMonoStyle.copyWith(
                                              fontSize: 8.8,
                                              fontWeight: FontWeight.w700,
                                              color: tint,
                                            ),
                                          ),
                                        )
                                      : const SizedBox.shrink())),
                        ),
                        // Top-right: Crisp high-contrast status/emotion pill (ZERO opaque neon mud!)
                        Positioned(
                          right: 6,
                          top: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: c.bgSurface.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                  color: stColor.withValues(alpha: 0.38)),
                            ),
                            child: Text(
                              reactionChip,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: stColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Bottom: Clean High-Contrast Nameplate (full role name + AI-chan + live mood!)
                Container(
                  padding: const EdgeInsets.fromLTRB(9, 5, 9, 6),
                  decoration: BoxDecoration(
                    color: stance == 'green'
                        ? c.success.withValues(alpha: isDark ? 0.12 : 0.06)
                        : c.bgApp.withValues(alpha: 0.65),
                    border: Border(top: BorderSide(color: c.border)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        mem.roleTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: QuorumType.caption,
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
                          const SizedBox(width: 5),
                          Text(
                            '· $moodText',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              color: c.textMuted,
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

  Widget _buildLiveSpeechBubbleDock(
    BuildContext context,
    QuorumColors c, {
    required bool isDark,
    required WishTeamMember speaker,
    required AiChanProfile profile,
    required AiChanMood mood,
    required String stance,
    required WishMessage? msg,
    required String targetLabel,
    required bool isLive,
  }) {
    final tint = profile.accentFor(context);
    final isThinking = msg != null && msg.content.trim().isEmpty && isLive;
    final excerpt = msg == null
        ? (isLive
            ? '圆桌会议已开场，成员们正在并发思考并准备抛出第一轮观点与风险评估...'
            : '圆桌会议已就绪。点击右侧聊天记录中任意一条发言，即可在此圆桌同步回放当时的表情与指向气泡。')
        : (isThinking
            ? '正在深度思考并组织发言内容...'
            : cleanDialogueExcerpt(msg.content));

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
      decoration: BoxDecoration(
        color: isDark ? c.bgSubtle.withValues(alpha: 0.72) : c.bgApp,
        border: Border(
          top: BorderSide(
            color: tint.withValues(alpha: 0.35),
            width: 1.5,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Big Close-Up Expression Bust of the Active Speaker
          ClipRRect(
            borderRadius: BorderRadius.circular(QuorumRadius.sm),
            child: Container(
              width: 64,
              height: 74,
              decoration: BoxDecoration(
                color: c.bgSurface,
                borderRadius: BorderRadius.circular(QuorumRadius.sm),
                border: Border.all(color: tint.withValues(alpha: 0.45)),
              ),
              child: AiChanBustPortrait(
                profile: profile,
                mood: mood,
                height: 72,
                highlighted: true,
              ),
            ),
          ),
          const SizedBox(width: 11),
          // Speech Bubble Content Card with Left Pointer Accent
          Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
              decoration: BoxDecoration(
                color: c.bgSurface,
                borderRadius: BorderRadius.circular(QuorumRadius.md),
                border: Border.all(color: tint.withValues(alpha: 0.32)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        speaker.roleTitle,
                        style: TextStyle(
                          fontSize: QuorumType.control,
                          fontWeight: FontWeight.w700,
                          color: c.textPrimary,
                        ),
                      ),
                      if (msg != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: tint.withValues(alpha: 0.11),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            '对 @$targetLabel 说',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: tint,
                            ),
                          ),
                        ),
                      QuorumPill(
                        label: AiChanRegistry.moodLabel(mood),
                        bg: c.bgSubtle,
                        fg: c.textSecondary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    excerpt,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: QuorumType.caption,
                      height: 1.52,
                      color: isThinking ? tint : c.textPrimary,
                      fontStyle:
                          isThinking ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConferenceRoomPainter extends CustomPainter {
  const _ConferenceRoomPainter({
    required this.dotColor,
    required this.auraColor,
    required this.auraCenter,
    required this.tableRect,
    required this.isDark,
    required this.allGreen,
    required this.accent,
  });

  final Color dotColor;
  final Color auraColor;
  final Offset auraCenter;
  final Rect tableRect;
  final bool isDark;
  final bool allGreen;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Soft radial spotlight behind active speaker
    final aura = Paint()
      ..shader = RadialGradient(
        colors: [
          auraColor.withValues(alpha: isDark ? 0.16 : 0.10),
          auraColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: auraCenter, radius: 190));
    canvas.drawRect(Offset.zero & size, aura);

    // 2. Fine architectural dot matrix
    final dp = Paint()..color = dotColor;
    const step = 22.0;
    for (double y = 12; y < size.height - 6; y += step) {
      for (double x = 14; x < size.width - 8; x += step) {
        canvas.drawCircle(Offset(x, y), 0.85, dp);
      }
    }

    // 3. 2.5D Frosted Elliptical Round Conference Table
    final shadowRect = tableRect.shift(const Offset(0, 6));
    canvas.drawOval(
      shadowRect,
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.32 : 0.07)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );

    final tableGrad = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: isDark
          ? [const Color(0xFF202636), const Color(0xFF161A25)]
          : [const Color(0xFFFFFFFF), const Color(0xFFF1F4F9)],
    );
    canvas.drawOval(
      tableRect,
      Paint()..shader = tableGrad.createShader(tableRect),
    );

    // Outer table rim
    canvas.drawOval(
      tableRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = accent.withValues(alpha: allGreen ? 0.45 : 0.28),
    );

    // Inner decorative concentric ring
    final innerRect = tableRect.deflate(9);
    if (innerRect.width > 20 && innerRect.height > 10) {
      canvas.drawOval(
        innerRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = accent.withValues(alpha: 0.14),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ConferenceRoomPainter old) =>
      old.auraCenter != auraCenter ||
      old.auraColor != auraColor ||
      old.allGreen != allGreen ||
      old.tableRect != tableRect;
}

class _TableSpeechBeamPainter extends CustomPainter {
  const _TableSpeechBeamPainter({
    required this.from,
    required this.targets,
    required this.tableCenter,
    required this.color,
    required this.phase,
    required this.animate,
  });

  final Offset from;
  final List<Offset> targets;
  final Offset tableCenter;
  final Color color;
  final double phase;
  final bool animate;

  @override
  void paint(Canvas canvas, Size size) {
    final strokePaint = Paint()
      ..color = color.withValues(alpha: 0.52)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (final to in targets) {
      // Smooth curved arc pulled gracefully across the round conference table center
      final ctrl = Offset(
        (from.dx + to.dx + tableCenter.dx) / 3,
        (from.dy + to.dy + tableCenter.dy) / 3,
      );
      final path = Path()
        ..moveTo(from.dx, from.dy)
        ..quadraticBezierTo(ctrl.dx, ctrl.dy, to.dx, to.dy);

      for (final metric in path.computeMetrics()) {
        double d = 0;
        while (d < metric.length) {
          final next = math.min(d + 6, metric.length);
          canvas.drawPath(metric.extractPath(d, next), strokePaint);
          d += 11;
        }

        // Draw crisp arrowhead at target end
        final endTan = metric.getTangentForOffset(metric.length - 2);
        if (endTan != null) {
          final tip = endTan.position;
          final angle = math.atan2(endTan.vector.dy, endTan.vector.dx);
          const arrowLen = 7.5;
          final p1 = Offset(
            tip.dx - arrowLen * math.cos(angle - 0.48),
            tip.dy - arrowLen * math.sin(angle - 0.48),
          );
          final p2 = Offset(
            tip.dx - arrowLen * math.cos(angle + 0.48),
            tip.dy - arrowLen * math.sin(angle + 0.48),
          );
          final arrowPath = Path()
            ..moveTo(tip.dx, tip.dy)
            ..lineTo(p1.dx, p1.dy)
            ..lineTo(p2.dx, p2.dy)
            ..close();
          canvas.drawPath(arrowPath, Paint()..color = color);
        }

        // Traveling luminous message pulse orb
        if (animate) {
          final t = (phase % 1.0) * metric.length;
          final pos = metric.getTangentForOffset(t)?.position;
          if (pos != null) {
            canvas.drawCircle(
              pos,
              6.0,
              Paint()..color = color.withValues(alpha: 0.24),
            );
            canvas.drawCircle(pos, 3.0, Paint()..color = color);
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TableSpeechBeamPainter old) => true;
}

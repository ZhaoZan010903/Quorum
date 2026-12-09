import 'package:flutter/material.dart';

import '../models/quorum_models.dart';
import '../theme/quorum_theme.dart';

/// Expression states extracted from `lmy414/ai-chan-sheets` (ZipZipPipe / CC BY-NC-SA 4.0).
enum AiChanMood { calm, happy, serious, pout, sad }

/// Metadata & asset resolver for each built-in AI-chan persona.
class AiChanProfile {
  const AiChanProfile({
    required this.key,
    required this.name,
    required this.subtitle,
    required this.colorLight,
    required this.colorDark,
  });

  final String key;
  final String name;
  final String subtitle;
  final Color colorLight;
  final Color colorDark;

  String get standAsset => 'assets/aichan/$key/stand.png';

  String exprAsset(AiChanMood mood) => 'assets/aichan/$key/${mood.name}.png';

  Color accentFor(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? colorDark : colorLight;
}

abstract final class AiChanRegistry {
  static const claude = AiChanProfile(
    key: 'claude',
    name: 'Claude 娘',
    subtitle: '橘发菊花纹 · 架构与深度推演',
    colorLight: Color(0xFFD97736),
    colorDark: Color(0xFFFB923C),
  );

  static const gemini = AiChanProfile(
    key: 'gemini',
    name: 'Gemini 娘',
    subtitle: '四角星猫耳 · 多模态与视觉交互',
    colorLight: Color(0xFF6366F1),
    colorDark: Color(0xFF818CF8),
  );

  static const gpt = AiChanProfile(
    key: 'gpt',
    name: 'GPT 白龙娘',
    subtitle: '白紫龙角 · 全栈工程与核心编码',
    colorLight: Color(0xFF0D9488),
    colorDark: Color(0xFF2DD4BF),
  );

  static const deepseek = AiChanProfile(
    key: 'deepseek',
    name: 'DeepSeek 鲸鱼娘',
    subtitle: '深海鲸尾 · 硬核推理与严格质检',
    colorLight: Color(0xFF2563EB),
    colorDark: Color(0xFF60A5FA),
  );

  static const grok = AiChanProfile(
    key: 'grok',
    name: 'Grok 娘',
    subtitle: '金发吸血鬼 · 锋利质疑与安全审查',
    colorLight: Color(0xFFE11D48),
    colorDark: Color(0xFFFB7185),
  );

  static const qwen = AiChanProfile(
    key: 'qwen',
    name: '通义千问娘',
    subtitle: '国风执扇 · 中文语境与系统统筹',
    colorLight: Color(0xFF7C3AED),
    colorDark: Color(0xFFA78BFA),
  );

  static const glm = AiChanProfile(
    key: 'glm',
    name: '智谱 GLM 娘',
    subtitle: '阔耳狐娘 · 敏捷交付与工具调用',
    colorLight: Color(0xFFD97706),
    colorDark: Color(0xFFFBBF24),
  );

  static const kimi = AiChanProfile(
    key: 'kimi',
    name: 'Kimi 娘',
    subtitle: '长笛与月 · 长上下文与文档整理',
    colorLight: Color(0xFF0891B2),
    colorDark: Color(0xFF22D3EE),
  );

  static const List<AiChanProfile> all = [
    claude,
    gemini,
    gpt,
    deepseek,
    grok,
    qwen,
    glm,
    kimi,
  ];

  static AiChanProfile? matchByHint(String text) {
    final l = text.toLowerCase();
    if (l.contains('claude') || l.contains('opus') || l.contains('sonnet')) {
      return claude;
    }
    if (l.contains('gemini') || l.contains('neon') || l.contains('carbon') || l.contains('argon')) {
      return gemini;
    }
    if (l.contains('gpt') || l.contains('codex') || l.contains('openai') || l.contains('o3') || l.contains('o4')) {
      return gpt;
    }
    if (l.contains('deepseek')) return deepseek;
    if (l.contains('grok') || l.contains('xai')) return grok;
    if (l.contains('qwen') || l.contains('千问')) return qwen;
    if (l.contains('glm') || l.contains('zhipu') || l.contains('智谱')) return glm;
    if (l.contains('kimi') || l.contains('moonshot')) return kimi;
    return null;
  }

  /// Resolves a visually distinct AI-chan for each team member.
  /// Respects explicit model family first, and ensures teammates sharing the same
  /// CLI/model still receive distinct iconic AI-chan personas by role affinity.
  static AiChanProfile forMember(
    WishTeamMember m, {
    List<WishTeamMember> team = const [],
  }) {
    final modelMatch = matchByHint('${m.model} ${m.providerId}');
    final roleLower = '${m.roleKey} ${m.roleTitle}'.toLowerCase();

    // Check if another earlier member already took this exact modelMatch
    final idx = team.indexWhere((x) => x.roleKey == m.roleKey);
    if (modelMatch != null) {
      final usedByEarlier = idx > 0 &&
          team.take(idx).any((other) {
            final om = matchByHint('${other.model} ${other.providerId}');
            return om?.key == modelMatch.key;
          });
      if (!usedByEarlier) return modelMatch;
    }

    // Role-affinity distinct assignment so every member on stage is instantly recognizable
    if (m.isLeader || roleLower.contains('leader') || roleLower.contains('总控') || roleLower.contains('架构')) {
      return modelMatch ?? claude;
    }
    if (roleLower.contains('界面') || roleLower.contains('前端') || roleLower.contains('视觉') || roleLower.contains('design')) {
      return gemini;
    }
    if (roleLower.contains('测试') || roleLower.contains('验收') || roleLower.contains('qa') || roleLower.contains('审')) {
      return deepseek;
    }
    if (roleLower.contains('后端') || roleLower.contains('核心') || roleLower.contains('code') || roleLower.contains('dev')) {
      return gpt;
    }
    if (roleLower.contains('安全') || roleLower.contains('sec')) {
      return grok;
    }
    if (roleLower.contains('文档') || roleLower.contains('doc')) {
      return kimi;
    }

    final fallbackIdx = (idx >= 0 ? idx : m.roleTitle.hashCode.abs()) % all.length;
    return all[fallbackIdx];
  }

  static AiChanProfile forMessage(
    WishMessage msg, {
    List<WishTeamMember> team = const [],
  }) {
    final member = team
        .where((m) =>
            m.roleTitle == msg.roleTitle ||
            m.roleKey == msg.roleTitle)
        .firstOrNull;
    if (member != null) {
      return forMember(member, team: team);
    }
    final byModel = matchByHint(msg.personaName);
    if (byModel != null) return byModel;
    final lower = msg.roleTitle.toLowerCase();
    if (lower.contains('leader') || lower.contains('总控') || lower.contains('架构')) {
      return claude;
    }
    if (lower.contains('界面') || lower.contains('前端') || lower.contains('视觉')) {
      return gemini;
    }
    if (lower.contains('测试') || lower.contains('验收') || lower.contains('qa')) {
      return deepseek;
    }
    return gpt;
  }

  static AiChanMood moodForStance(String stance) => switch (stance) {
        'green' || 'passed' => AiChanMood.happy,
        'consensus' || 'thinking' || 'running' || 'proposal' => AiChanMood.serious,
        'object' || 'amend' || 'looping' => AiChanMood.pout,
        'error' || 'failed' => AiChanMood.sad,
        _ => AiChanMood.calm,
      };
}

/// Crisp circular framed AI-chan expression avatar (used in Bubbles, DAG Nodes, Quorum Bar).
class AiChanAvatar extends StatelessWidget {
  const AiChanAvatar({
    super.key,
    required this.profile,
    this.mood = AiChanMood.calm,
    this.size = 34,
    this.statusColor,
    this.highlighted = false,
  });

  final AiChanProfile profile;
  final AiChanMood mood;
  final double size;
  final Color? statusColor;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final tint = profile.accentFor(context);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedContainer(
            duration: QuorumMotion.fast,
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  tint.withValues(alpha: highlighted ? 0.22 : 0.12),
                  c.bgSurface,
                ],
              ),
              border: Border.all(
                color: highlighted
                    ? tint
                    : tint.withValues(alpha: 0.35),
                width: highlighted ? 1.8 : 1.1,
              ),
              boxShadow: highlighted
                  ? [
                      BoxShadow(
                        color: tint.withValues(alpha: 0.25),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: ClipOval(
              child: Image.asset(
                profile.exprAsset(mood),
                width: size,
                height: size,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => Center(
                  child: Text(
                    profile.name.substring(0, 1),
                    style: TextStyle(
                      fontSize: size * 0.42,
                      fontWeight: FontWeight.w700,
                      color: tint,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (statusColor != null)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: size >= 34 ? 11 : 9,
                height: size >= 34 ? 11 : 9,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.bgSurface, width: 1.8),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Full / half transparent AI-chan standing portrait for Roundtable Stage & Team Org-Chart.
class AiChanStandPortrait extends StatelessWidget {
  const AiChanStandPortrait({
    super.key,
    required this.profile,
    this.height = 148,
    this.active = true,
  });

  final AiChanProfile profile;
  final double height;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final tint = profile.accentFor(context);
    return AnimatedScale(
      scale: active ? 1.0 : 0.94,
      duration: QuorumMotion.medium,
      curve: QuorumMotion.easeOut,
      alignment: Alignment.bottomCenter,
      child: AnimatedOpacity(
        opacity: active ? 1.0 : 0.62,
        duration: QuorumMotion.medium,
        curve: QuorumMotion.easeOut,
        child: Image.asset(
          profile.standAsset,
          height: height,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, _, _) => SizedBox(
            width: height * 0.65,
            height: height,
            child: Center(
              child: Icon(Icons.person_outline_rounded,
                  size: height * 0.4, color: tint),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../models/quorum_models.dart';
import '../theme/quorum_theme.dart';

/// Full 8-expression bust states extracted from `lmy414/ai-chan-sheets` (ZipZipPipe / CC BY-NC-SA 4.0).
enum AiChanMood { smile, calm, surprised, shy, pout, happy, serious, sad }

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
    if (l.contains('claude') ||
        l.contains('opus') ||
        l.contains('sonnet') ||
        l.contains('haiku') ||
        l.contains('anthropic')) {
      return claude;
    }
    if (l.contains('gemini') ||
        l.contains('neon') ||
        l.contains('carbon') ||
        l.contains('argon') ||
        l.contains('hydrogen') ||
        l.contains('google')) {
      return gemini;
    }
    if (l.contains('gpt') ||
        l.contains('codex') ||
        l.contains('openai') ||
        l.contains('astra') ||
        l.contains('o3') ||
        l.contains('o4')) {
      return gpt;
    }
    if (l.contains('deepseek')) return deepseek;
    if (l.contains('grok') || l.contains('xai')) return grok;
    if (l.contains('qwen') || l.contains('千问') || l.contains('dashscope')) {
      return qwen;
    }
    if (l.contains('glm') || l.contains('zhipu') || l.contains('智谱')) {
      return glm;
    }
    if (l.contains('kimi') || l.contains('moonshot')) return kimi;
    return null;
  }

  /// Returns true when the member's actual model/provider explicitly matched an AI-chan.
  static bool isModelMatched(WishTeamMember m) =>
      matchByHint('${m.model} ${m.providerId}') != null;

  /// Formats Leader title without ever producing "Leader · Leader · ...".
  static String formatLeaderTitle(String roleTitle) {
    final t = roleTitle.trim();
    if (t.isEmpty) return 'Leader';
    if (t.toLowerCase().contains('leader') || t.contains('总控')) return t;
    return 'Leader · $t';
  }

  /// Strictly resolves the AI-chan matching the member's ACTUAL configured model first.
  /// NEVER mislabels a `gemini-*` member as GPT or DeepSeek just to avoid duplicates!
  /// Only falls back to role affinity when the model string is empty or an unknown custom slug.
  static AiChanProfile forMember(
    WishTeamMember m, {
    List<WishTeamMember> team = const [],
  }) {
    final byModel = matchByHint(m.model);
    if (byModel != null) return byModel;
    final byProvider = matchByHint(m.providerId);
    if (byProvider != null) return byProvider;

    // Fallback ONLY when model/provider has no recognized AI-chan family
    final roleLower = '${m.roleKey} ${m.roleTitle}'.toLowerCase();
    if (m.isLeader ||
        roleLower.contains('leader') ||
        roleLower.contains('总控') ||
        roleLower.contains('架构')) {
      return claude;
    }
    if (roleLower.contains('界面') ||
        roleLower.contains('前端') ||
        roleLower.contains('视觉') ||
        roleLower.contains('design')) {
      return gemini;
    }
    if (roleLower.contains('测试') ||
        roleLower.contains('验收') ||
        roleLower.contains('qa') ||
        roleLower.contains('审')) {
      return deepseek;
    }
    if (roleLower.contains('后端') ||
        roleLower.contains('核心') ||
        roleLower.contains('code') ||
        roleLower.contains('dev')) {
      return gpt;
    }
    if (roleLower.contains('安全') || roleLower.contains('sec')) {
      return grok;
    }
    if (roleLower.contains('文档') || roleLower.contains('doc')) {
      return kimi;
    }
    final idx = team.indexWhere((x) => x.roleKey == m.roleKey);
    final fallbackIdx =
        (idx >= 0 ? idx : m.roleTitle.hashCode.abs()) % all.length;
    return all[fallbackIdx];
  }

  /// Natural idle expression per role so same-model teammates still show lively personality.
  static AiChanMood idleMoodForMember(WishTeamMember m) {
    if (m.isLeader) return AiChanMood.serious;
    final r = '${m.roleKey} ${m.roleTitle}'.toLowerCase();
    if (r.contains('界面') || r.contains('视觉') || r.contains('前端')) {
      return AiChanMood.happy;
    }
    if (r.contains('测试') || r.contains('验收') || r.contains('qa')) {
      return AiChanMood.pout;
    }
    return AiChanMood.calm;
  }

  static AiChanProfile forMessage(
    WishMessage msg, {
    List<WishTeamMember> team = const [],
  }) {
    final byPersona = matchByHint(msg.personaName);
    if (byPersona != null) return byPersona;
    final member = team
        .where((m) =>
            m.roleTitle == msg.roleTitle || m.roleKey == msg.roleTitle)
        .firstOrNull;
    if (member != null) {
      return forMember(member, team: team);
    }
    final lower = msg.roleTitle.toLowerCase();
    if (lower.contains('leader') ||
        lower.contains('总控') ||
        lower.contains('架构')) {
      return claude;
    }
    if (lower.contains('界面') ||
        lower.contains('前端') ||
        lower.contains('视觉')) {
      return gemini;
    }
    if (lower.contains('测试') || lower.contains('验收') || lower.contains('qa')) {
      return deepseek;
    }
    return gpt;
  }

  static String moodLabel(AiChanMood mood) => switch (mood) {
        AiChanMood.smile => '自然微笑',
        AiChanMood.calm => '平静倾听',
        AiChanMood.surprised => '惊讶发现',
        AiChanMood.shy => '附议微调',
        AiChanMood.pout => '鼓腮质疑',
        AiChanMood.happy => '闭眼绿灯',
        AiChanMood.serious => '认真专注',
        AiChanMood.sad => '委屈异常',
      };

  static AiChanMood moodForStance(String stance) => switch (stance) {
        'green' || 'passed' => AiChanMood.happy,
        'consensus' || 'thinking' || 'running' || 'proposal' =>
          AiChanMood.serious,
        'amend' => AiChanMood.shy,
        'object' || 'looping' => AiChanMood.pout,
        'error' || 'failed' => AiChanMood.sad,
        'waiting' => AiChanMood.calm,
        _ => AiChanMood.smile,
      };

  /// Rich context-aware expression inference driven by live status, role, @mention, and content.
  static AiChanMood inferMood({
    required String stance,
    String content = '',
    bool isLeader = false,
    bool isMentioned = false,
    bool allGreen = false,
  }) {
    if (stance == 'error' || stance == 'failed') return AiChanMood.sad;
    if (stance == 'object' || stance == 'looping') return AiChanMood.pout;
    if (stance == 'thinking' || stance == 'running') return AiChanMood.serious;
    if (stance == 'green' || stance == 'passed') return AiChanMood.happy;
    if (stance == 'amend') return AiChanMood.shy;
    if (stance == 'consensus') {
      return allGreen ? AiChanMood.happy : AiChanMood.serious;
    }
    if (stance == 'waiting') {
      if (isMentioned) return AiChanMood.surprised;
      return isLeader ? AiChanMood.smile : AiChanMood.calm;
    }
    final t = content.trim();
    if (t.contains('隐患') ||
        t.contains('风险') ||
        t.contains('阻塞') ||
        t.contains('竞态') ||
        t.contains('漏洞') ||
        t.contains('冲突') ||
        t.contains('注意') ||
        t.contains('警告')) {
      return AiChanMood.surprised;
    }
    if (t.contains('收到') ||
        t.contains('赞同') ||
        t.contains('认可') ||
        t.contains('同意') ||
        t.contains('不错')) {
      return AiChanMood.smile;
    }
    if (t.contains('微调') || t.contains('建议补充') || t.contains('小修')) {
      return AiChanMood.shy;
    }
    return isMentioned ? AiChanMood.surprised : AiChanMood.serious;
  }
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

/// High-resolution visual-novel half-body bust portrait with automatic animated mood transitions.
/// Shows facial expressions (smile, surprised, shy, pout, happy, serious, sad) clearly at large size!
class AiChanBustPortrait extends StatelessWidget {
  const AiChanBustPortrait({
    super.key,
    required this.profile,
    required this.mood,
    this.height = 148,
    this.active = true,
    this.highlighted = false,
  });

  final AiChanProfile profile;
  final AiChanMood mood;
  final double height;
  final bool active;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final tint = profile.accentFor(context);
    return AnimatedScale(
      scale: highlighted ? 1.04 : (active ? 1.0 : 0.94),
      duration: QuorumMotion.medium,
      curve: QuorumMotion.easeOut,
      alignment: Alignment.bottomCenter,
      child: AnimatedOpacity(
        opacity: active ? 1.0 : 0.72,
        duration: QuorumMotion.medium,
        curve: QuorumMotion.easeOut,
        child: AnimatedSwitcher(
          duration: QuorumMotion.medium,
          switchInCurve: QuorumMotion.easeOut,
          switchOutCurve: QuorumMotion.easeOut,
          child: Image.asset(
            profile.exprAsset(mood),
            key: ValueKey('${profile.key}_${mood.name}'),
            height: height,
            fit: BoxFit.contain,
            alignment: Alignment.bottomCenter,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) => SizedBox(
              width: height * 0.84,
              height: height,
              child: Center(
                child: Icon(Icons.person_outline_rounded,
                    size: height * 0.4, color: tint),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full / half transparent AI-chan standing portrait for Team Stage & Cast Dock.
class AiChanStandPortrait extends StatelessWidget {
  const AiChanStandPortrait({
    super.key,
    required this.profile,
    this.height = 148,
    this.active = true,
    this.highlighted = false,
  });

  final AiChanProfile profile;
  final double height;
  final bool active;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final tint = profile.accentFor(context);
    return AnimatedScale(
      scale: highlighted ? 1.03 : (active ? 1.0 : 0.94),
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

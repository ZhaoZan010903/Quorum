import 'package:flutter/material.dart';

/// Strictly enforced concentric border-radius scale (Emil rule: outer = inner + padding).
abstract final class QuorumRadius {
  /// Chips, micro badges, segmented active thumb (with 3px padding -> 8px outer).
  static const double xs = 5.0;

  /// Buttons, inputs, select triggers, list rows, inner controls.
  static const double sm = 8.0;

  /// Primary cards, popovers, panels (padding 4-6px around sm controls).
  static const double md = 12.0;

  /// Large modals and composer frames (padding 8px around sm controls).
  static const double lg = 16.0;

  /// Reserved strictly for circular status dots and tiny numeric counters.
  static const double pill = 999.0;
}

/// Emil Kowalski canonical curves + Apple fluid motion tokens (asymmetric enter/exit).
abstract final class QuorumMotion {
  /// Strong ease-out for UI entrances, dropdowns, presses, segmented pills.
  static const Curve easeOut = Cubic(0.23, 1.0, 0.32, 1.0);

  /// Strong ease-in-out for on-screen morphing and movement.
  static const Curve easeInOut = Cubic(0.77, 0.0, 0.175, 1.0);

  /// iOS / Orca-style smooth drawer glide curve.
  static const Curve drawer = Cubic(0.32, 0.72, 0.0, 1.0);

  static const Duration press = Duration(milliseconds: 110);
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration popover = Duration(milliseconds: 170);
  static const Duration popoverExit = Duration(milliseconds: 110);
  static const Duration modal = Duration(milliseconds: 190);
  static const Duration modalExit = Duration(milliseconds: 130);
  static const Duration medium = Duration(milliseconds: 210);
  static const Duration drawerDuration = Duration(milliseconds: 220);
  static const Duration toast = Duration(milliseconds: 250);
}

@immutable
class QuorumColors extends ThemeExtension<QuorumColors> {
  const QuorumColors({
    required this.bgApp,
    required this.bgRail,
    required this.bgSidebar,
    required this.bgSurface,
    required this.bgSubtle,
    required this.bgHover,
    required this.border,
    required this.borderStrong,
    required this.borderFocus,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.inkBtn,
    required this.inkBtnHover,
    required this.inkBtnFg,
    required this.brandTeal,
    required this.brandTealSoft,
    required this.accent,
    required this.accentSoft,
    required this.purple,
    required this.purpleSoft,
    required this.success,
    required this.successSoft,
    required this.warning,
    required this.warningSoft,
    required this.danger,
    required this.dangerSoft,
    required this.terminalBg,
    required this.terminalFg,
  });

  final Color bgApp;
  final Color bgRail;
  final Color bgSidebar;
  final Color bgSurface;
  final Color bgSubtle;
  final Color bgHover;
  final Color border;
  final Color borderStrong;
  final Color borderFocus;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color inkBtn;
  final Color inkBtnHover;
  final Color inkBtnFg;
  final Color brandTeal;
  final Color brandTealSoft;
  final Color accent;
  final Color accentSoft;
  final Color purple;
  final Color purpleSoft;
  final Color success;
  final Color successSoft;
  final Color warning;
  final Color warningSoft;
  final Color danger;
  final Color dangerSoft;
  final Color terminalBg;
  final Color terminalFg;

  static const light = QuorumColors(
    bgApp: Color(0xFFF7F7F8),
    bgRail: Color(0xFFEFEFF1),
    bgSidebar: Color(0xFFF4F4F6),
    bgSurface: Color(0xFFFFFFFF),
    bgSubtle: Color(0xFFF1F2F4),
    bgHover: Color(0x0C111214),
    border: Color(0x16111214),
    borderStrong: Color(0x28111214),
    borderFocus: Color(0x5C111214),
    textPrimary: Color(0xFF111214),
    textSecondary: Color(0xFF595D66),
    textMuted: Color(0xFF8B909A),
    inkBtn: Color(0xFF141518),
    inkBtnHover: Color(0xFF272930),
    inkBtnFg: Color(0xFFFFFFFF),
    brandTeal: Color(0xFF0F766E),
    brandTealSoft: Color(0x140F766E),
    accent: Color(0xFF2563EB),
    accentSoft: Color(0x142563EB),
    purple: Color(0xFF4F46E5),
    purpleSoft: Color(0x124F46E5),
    success: Color(0xFF0F766E),
    successSoft: Color(0x140F766E),
    warning: Color(0xFFB45309),
    warningSoft: Color(0x16B45309),
    danger: Color(0xFFB91C1C),
    dangerSoft: Color(0x14B91C1C),
    terminalBg: Color(0xFF111317),
    terminalFg: Color(0xFFDCDFE6),
  );

  static const dark = QuorumColors(
    bgApp: Color(0xFF0D0E11),
    bgRail: Color(0xFF090A0D),
    bgSidebar: Color(0xFF111216),
    bgSurface: Color(0xFF16181E),
    bgSubtle: Color(0xFF1E2028),
    bgHover: Color(0x10FFFFFF),
    border: Color(0x16FFFFFF),
    borderStrong: Color(0x28FFFFFF),
    borderFocus: Color(0x58FFFFFF),
    textPrimary: Color(0xFFEDEDEF),
    textSecondary: Color(0xFF9A9FA8),
    textMuted: Color(0xFF686D78),
    inkBtn: Color(0xFFF3F4F6),
    inkBtnHover: Color(0xFFFFFFFF),
    inkBtnFg: Color(0xFF111214),
    brandTeal: Color(0xFF2DD4BF),
    brandTealSoft: Color(0x1E2DD4BF),
    accent: Color(0xFF60A5FA),
    accentSoft: Color(0x1E60A5FA),
    purple: Color(0xFF818CF8),
    purpleSoft: Color(0x1C818CF8),
    success: Color(0xFF34D399),
    successSoft: Color(0x1C34D399),
    warning: Color(0xFFFBBF24),
    warningSoft: Color(0x1CFBBF24),
    danger: Color(0xFFF87171),
    dangerSoft: Color(0x1CF87171),
    terminalBg: Color(0xFF08090C),
    terminalFg: Color(0xFFCBD5E1),
  );

  @override
  QuorumColors copyWith({Color? bgApp}) => this;

  @override
  QuorumColors lerp(ThemeExtension<QuorumColors>? other, double t) {
    if (other is! QuorumColors) return this;
    return QuorumColors(
      bgApp: Color.lerp(bgApp, other.bgApp, t)!,
      bgRail: Color.lerp(bgRail, other.bgRail, t)!,
      bgSidebar: Color.lerp(bgSidebar, other.bgSidebar, t)!,
      bgSurface: Color.lerp(bgSurface, other.bgSurface, t)!,
      bgSubtle: Color.lerp(bgSubtle, other.bgSubtle, t)!,
      bgHover: Color.lerp(bgHover, other.bgHover, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      borderFocus: Color.lerp(borderFocus, other.borderFocus, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      inkBtn: Color.lerp(inkBtn, other.inkBtn, t)!,
      inkBtnHover: Color.lerp(inkBtnHover, other.inkBtnHover, t)!,
      inkBtnFg: Color.lerp(inkBtnFg, other.inkBtnFg, t)!,
      brandTeal: Color.lerp(brandTeal, other.brandTeal, t)!,
      brandTealSoft: Color.lerp(brandTealSoft, other.brandTealSoft, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      purple: Color.lerp(purple, other.purple, t)!,
      purpleSoft: Color.lerp(purpleSoft, other.purpleSoft, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSoft: Color.lerp(successSoft, other.successSoft, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningSoft: Color.lerp(warningSoft, other.warningSoft, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerSoft: Color.lerp(dangerSoft, other.dangerSoft, t)!,
      terminalBg: Color.lerp(terminalBg, other.terminalBg, t)!,
      terminalFg: Color.lerp(terminalFg, other.terminalFg, t)!,
    );
  }
}

extension QuorumThemeExt on BuildContext {
  QuorumColors get qc =>
      Theme.of(this).extension<QuorumColors>() ?? QuorumColors.light;
}

ThemeData buildQuorumTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final c = isDark ? QuorumColors.dark : QuorumColors.light;
  const fontFallback = <String>[
    'Segoe UI Variable',
    'Segoe UI',
    'Microsoft YaHei UI',
    'PingFang SC',
  ];

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: c.bgApp,
    fontFamily: 'Segoe UI Variable',
    fontFamilyFallback: fontFallback,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: c.inkBtn,
      onPrimary: c.inkBtnFg,
      secondary: c.brandTeal,
      onSecondary: Colors.white,
      error: c.danger,
      onError: Colors.white,
      surface: c.bgSurface,
      onSurface: c.textPrimary,
    ),
    dividerColor: c.border,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: c.bgHover,
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 420),
      showDuration: const Duration(seconds: 4),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF23262F) : const Color(0xFF181A20),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      textStyle: const TextStyle(
        color: Color(0xFFF3F4F6),
        fontSize: 11.5,
        height: 1.35,
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbVisibility: WidgetStateProperty.all(false),
      thickness: WidgetStateProperty.all(6),
      radius: const Radius.circular(6),
      thumbColor: WidgetStateProperty.all(c.borderStrong),
    ),
    textTheme: TextTheme(
      headlineSmall: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.35,
        color: c.textPrimary,
      ),
      titleMedium: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        color: c.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontSize: 13,
        height: 1.5,
        color: c.textPrimary,
      ),
      bodySmall: TextStyle(
        fontSize: 12,
        height: 1.4,
        color: c.textSecondary,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.15,
        color: c.textMuted,
      ),
    ),
    extensions: [c],
  );
}

const TextStyle kMonoStyle = TextStyle(
  fontFamily: 'Cascadia Code',
  fontFamilyFallback: ['JetBrains Mono', 'Consolas', 'monospace'],
);

const List<FontFeature> kTabularNums = [FontFeature.tabularFigures()];

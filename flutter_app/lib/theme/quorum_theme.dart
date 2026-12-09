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

  /// Smooth drawer glide curve.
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

/// Strict 6-step Integer Type Scale (inspired by Orca's AST-enforced typography rules).
/// Eliminates blurry fractional pixel sizes (10.6 / 11.4 / 12.5) on Windows DPI displays.
abstract final class QuorumType {
  static const double display = 22.0; // Page & task titles (w700)
  static const double title = 16.0;   // Section & charter headers (w600)
  static const double body = 14.0;    // Primary prose, Markdown bubbles, inputs (w400)
  static const double control = 13.0; // Buttons, node titles, sidebar items (w500)
  static const double caption = 12.0; // Secondary metadata, timestamps, code (w400)
  static const double badge = 11.0;   // Floor size: micro pills & badges only (w600)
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
    bgApp: Color(0xFFF5F7FB),
    bgRail: Color(0xFFEDF0F6),
    bgSidebar: Color(0xFFF9FAFC),
    bgSurface: Color(0xFFFFFFFF),
    bgSubtle: Color(0xFFF1F4F9),
    bgHover: Color(0x0B0F172A),
    border: Color(0x130F172A),
    borderStrong: Color(0x220F172A),
    borderFocus: Color(0x521677FF),
    textPrimary: Color(0xFF0F172A),
    textSecondary: Color(0xFF475569),
    textMuted: Color(0xFF8892A4),
    inkBtn: Color(0xFF111827),
    inkBtnHover: Color(0xFF1F2937),
    inkBtnFg: Color(0xFFFFFFFF),
    brandTeal: Color(0xFF0D9488),
    brandTealSoft: Color(0x140D9488),
    accent: Color(0xFF1677FF),
    accentSoft: Color(0x141677FF),
    purple: Color(0xFF6366F1),
    purpleSoft: Color(0x146366F1),
    success: Color(0xFF10B981),
    successSoft: Color(0x1610B981),
    warning: Color(0xFFD97706),
    warningSoft: Color(0x16D97706),
    danger: Color(0xFFDC2626),
    dangerSoft: Color(0x14DC2626),
    terminalBg: Color(0xFF0F141C),
    terminalFg: Color(0xFFE2E8F0),
  );

  static const dark = QuorumColors(
    bgApp: Color(0xFF0B0E14),
    bgRail: Color(0xFF080A0F),
    bgSidebar: Color(0xFF0F131B),
    bgSurface: Color(0xFF151A24),
    bgSubtle: Color(0xFF1D2432),
    bgHover: Color(0x12FFFFFF),
    border: Color(0x16FFFFFF),
    borderStrong: Color(0x28FFFFFF),
    borderFocus: Color(0x664096FF),
    textPrimary: Color(0xFFF1F5F9),
    textSecondary: Color(0xFF94A3B8),
    textMuted: Color(0xFF64748B),
    inkBtn: Color(0xFFF8FAFC),
    inkBtnHover: Color(0xFFFFFFFF),
    inkBtnFg: Color(0xFF0F172A),
    brandTeal: Color(0xFF2DD4BF),
    brandTealSoft: Color(0x1F2DD4BF),
    accent: Color(0xFF4096FF),
    accentSoft: Color(0x1F4096FF),
    purple: Color(0xFF818CF8),
    purpleSoft: Color(0x1F818CF8),
    success: Color(0xFF34D399),
    successSoft: Color(0x1F34D399),
    warning: Color(0xFFFBBF24),
    warningSoft: Color(0x1FFBBF24),
    danger: Color(0xFFF87171),
    dangerSoft: Color(0x1FF87171),
    terminalBg: Color(0xFF07090E),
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
    'Noto Sans SC',
    'HarmonyOS Sans SC',
    'MiSans',
    'Segoe UI Variable',
    'Microsoft YaHei UI',
    'PingFang SC',
  ];

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: c.bgApp,
    fontFamily: 'Geist',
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
        fontSize: QuorumType.display,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.45,
        height: 1.35,
        color: c.textPrimary,
      ),
      titleMedium: TextStyle(
        fontSize: QuorumType.title,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        height: 1.4,
        color: c.textPrimary,
      ),
      titleSmall: TextStyle(
        fontSize: QuorumType.control,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: c.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontSize: QuorumType.body,
        height: 1.62,
        color: c.textPrimary,
      ),
      bodySmall: TextStyle(
        fontSize: QuorumType.caption,
        height: 1.5,
        color: c.textSecondary,
      ),
      labelMedium: TextStyle(
        fontSize: QuorumType.control,
        fontWeight: FontWeight.w500,
        color: c.textPrimary,
      ),
      labelSmall: TextStyle(
        fontSize: QuorumType.badge,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.15,
        color: c.textMuted,
      ),
    ),
    extensions: [c],
  );
}

const TextStyle kMonoStyle = TextStyle(
  fontFamily: 'Cascadia Code',
  fontFamilyFallback: [
    'JetBrains Mono',
    'Cascadia Mono',
    'Consolas',
    'Noto Sans SC',
    'monospace',
  ],
);

const List<FontFeature> kTabularNums = [FontFeature.tabularFigures()];

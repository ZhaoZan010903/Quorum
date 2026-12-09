import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../models/quorum_models.dart';
import '../theme/quorum_theme.dart';

/// Quorum V2 Swiss Dual-Concentric-Arc "Q" Vector Logo Mark.
class QuorumLogoMark extends StatelessWidget {
  const QuorumLogoMark({super.key, this.size = 32});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _QuorumLogoPainter()),
    );
  }
}

class _QuorumLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 64.0;
    canvas.save();
    canvas.scale(s, s);

    final rrect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(2, 2, 60, 60),
      const Radius.circular(15),
    );
    final bgPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF191C24), Color(0xFF0F1116)],
      ).createShader(const Rect.fromLTWH(0, 0, 64, 64));
    canvas.drawRRect(rrect, bgPaint);

    // Subtle specular top hairline rim
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = Colors.white.withValues(alpha: 0.14),
    );

    const center = Offset(32, 32);
    const deg = math.pi / 180.0;

    // Upper-left crisp white concentric council arcs
    final whiteOuter = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.8
      ..strokeCap = StrokeCap.butt
      ..color = const Color(0xFFFAFAFA);
    final whiteInner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.butt
      ..color = const Color(0xFFFAFAFA);

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: 18.5),
      140 * deg,
      170 * deg,
      false,
      whiteOuter,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: 12.2),
      142 * deg,
      166 * deg,
      false,
      whiteInner,
    );

    // Lower-right ocean-teal concentric arcs + decisive Q tail
    final tealShader = const LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: [Color(0xFF14B8A6), Color(0xFF0F766E)],
    ).createShader(const Rect.fromLTWH(10, 10, 48, 48));

    final tealOuter = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.8
      ..strokeCap = StrokeCap.butt
      ..shader = tealShader;
    final tealInner = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.2
      ..strokeCap = StrokeCap.butt
      ..shader = tealShader;

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: 18.5),
      -40 * deg,
      170 * deg,
      false,
      tealOuter,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: 12.2),
      -38 * deg,
      166 * deg,
      false,
      tealInner,
    );
    canvas.drawLine(
      const Offset(44.2, 44.2),
      const Offset(50.4, 50.4),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.2
        ..strokeCap = StrokeCap.butt
        ..shader = tealShader,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Emil's pointer-down tactile feedback: instant scale(0.97) on press down,
/// 110ms strong ease-out, never waits for release.
class QuorumPressable extends StatefulWidget {
  const QuorumPressable({
    super.key,
    required this.child,
    this.onTap,
    this.scaleDown = 0.97,
    this.enabled = true,
    this.cursor = SystemMouseCursors.click,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double scaleDown;
  final bool enabled;
  final MouseCursor cursor;

  @override
  State<QuorumPressable> createState() => _QuorumPressableState();
}

class _QuorumPressableState extends State<QuorumPressable> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final active = widget.enabled && widget.onTap != null;
    return MouseRegion(
      cursor: active ? widget.cursor : SystemMouseCursors.basic,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: active ? (_) => setState(() => _pressed = true) : null,
        onTapUp: active ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: active ? () => setState(() => _pressed = false) : null,
        onTap: active ? widget.onTap : null,
        child: AnimatedScale(
          scale: (_pressed && !reduce) ? widget.scaleDown : 1.0,
          duration: QuorumMotion.press,
          curve: QuorumMotion.easeOut,
          child: widget.child,
        ),
      ),
    );
  }
}

enum QuorumButtonStyle { primary, secondary, ghost, danger, teal }

class QuorumButton extends StatefulWidget {
  const QuorumButton({
    super.key,
    required this.label,
    this.icon,
    this.onTap,
    this.style = QuorumButtonStyle.secondary,
    this.compact = false,
    this.loading = false,
    this.tooltip,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final QuorumButtonStyle style;
  final bool compact;
  final bool loading;
  final String? tooltip;

  @override
  State<QuorumButton> createState() => _QuorumButtonState();
}

class _QuorumButtonState extends State<QuorumButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final enabled = !widget.loading && widget.onTap != null;

    Color bg;
    Color hoverBg;
    Color fg;
    Color border;
    switch (widget.style) {
      case QuorumButtonStyle.primary:
        bg = c.inkBtn;
        hoverBg = c.inkBtnHover;
        fg = c.inkBtnFg;
        border = Colors.transparent;
      case QuorumButtonStyle.teal:
        bg = c.brandTeal;
        hoverBg = c.brandTeal.withValues(alpha: 0.9);
        fg = Colors.white;
        border = Colors.transparent;
      case QuorumButtonStyle.secondary:
        bg = c.bgSurface;
        hoverBg = c.bgSubtle;
        fg = c.textPrimary;
        border = _hovered ? c.borderFocus : c.borderStrong;
      case QuorumButtonStyle.ghost:
        bg = Colors.transparent;
        hoverBg = c.bgHover;
        fg = _hovered ? c.textPrimary : c.textSecondary;
        border = Colors.transparent;
      case QuorumButtonStyle.danger:
        bg = c.dangerSoft;
        hoverBg = c.danger.withValues(alpha: 0.16);
        fg = c.danger;
        border = c.danger.withValues(alpha: 0.25);
    }

    Widget btn = MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: QuorumPressable(
        enabled: enabled,
        onTap: widget.onTap,
        child: AnimatedOpacity(
          opacity: enabled ? 1.0 : 0.48,
          duration: QuorumMotion.fast,
          child: AnimatedContainer(
            duration: QuorumMotion.fast,
            curve: QuorumMotion.easeOut,
            height: widget.compact ? 28 : 32,
            padding: EdgeInsets.symmetric(horizontal: widget.compact ? 10 : 13),
            decoration: BoxDecoration(
              color: (_hovered && enabled) ? hoverBg : bg,
              borderRadius: BorderRadius.circular(QuorumRadius.sm),
              border: Border.all(color: border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.loading) ...[
                  SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.8,
                      color: fg,
                    ),
                  ),
                  const SizedBox(width: 6),
                ] else if (widget.icon != null) ...[
                  Icon(widget.icon, size: widget.compact ? 13.5 : 15, color: fg),
                  if (widget.label.isNotEmpty) const SizedBox(width: 5),
                ],
                if (widget.label.isNotEmpty)
                  Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: widget.compact ? 12 : 12.5,
                      fontWeight: FontWeight.w500,
                      color: fg,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      btn = Tooltip(message: widget.tooltip!, child: btn);
    }
    return btn;
  }
}

/// Animated sliding pill segmented control (190ms Emil ease-out).
class QuorumSegmentedControl<T> extends StatelessWidget {
  const QuorumSegmentedControl({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.compact = false,
  });

  final T value;
  final List<({T value, String label})> items;
  final ValueChanged<T> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final activeIdx = math.max(0, items.indexWhere((e) => e.value == value));
    final h = compact ? 26.0 : 30.0;

    return Container(
      height: h,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.bgSubtle,
        borderRadius: BorderRadius.circular(QuorumRadius.sm),
        border: Border.all(color: c.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final fillWidth =
              constraints.hasTightWidth && constraints.maxWidth.isFinite;
          if (!fillWidth) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: items.map((it) {
                final sel = it.value == value;
                return QuorumPressable(
                  onTap: () => onChanged(it.value),
                  scaleDown: 0.98,
                  child: AnimatedContainer(
                    duration: QuorumMotion.popover,
                    curve: QuorumMotion.easeOut,
                    padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: sel ? c.bgSurface : Colors.transparent,
                      borderRadius: BorderRadius.circular(QuorumRadius.xs),
                      boxShadow: sel
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.06),
                                blurRadius: 3,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      it.label,
                      style: TextStyle(
                        fontSize: compact ? 11.5 : 12,
                        fontWeight: sel ? FontWeight.w600 : FontWeight.w500,
                        color: sel ? c.textPrimary : c.textSecondary,
                      ),
                    ),
                  ),
                );
              }).toList(),
            );
          }

          final segW = constraints.maxWidth / items.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: QuorumMotion.popover,
                curve: QuorumMotion.easeOut,
                left: activeIdx * segW,
                top: 0,
                bottom: 0,
                width: segW,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.bgSurface,
                    borderRadius: BorderRadius.circular(QuorumRadius.xs),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.07),
                        blurRadius: 3,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: items.map((it) {
                  final sel = it.value == value;
                  return Expanded(
                    child: QuorumPressable(
                      onTap: () => onChanged(it.value),
                      scaleDown: 0.98,
                      child: Center(
                        child: Text(
                          it.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: compact ? 11.5 : 12,
                            fontWeight: sel ? FontWeight.w600 : FontWeight.w500,
                            color: sel ? c.textPrimary : c.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Option descriptor for [QuorumSelect].
class QuorumSelectOption<T> {
  const QuorumSelectOption({
    required this.value,
    required this.label,
    this.subtitle,
    this.badge,
    this.dotColor,
    this.group,
    this.secondary = false,
  });

  final T value;
  final String label;
  final String? subtitle;
  final String? badge;
  final Color? dotColor;
  final String? group;
  /// Secondary items (e.g. 18 uninstalled CLI recipes) stay collapsed behind an
  /// expand toggle so the popover stays compact, calm, and never fills the screen!
  final bool secondary;
}

/// Origin-aware custom popover select replacing ugly native OS dropdowns.
/// Scales 0.95 -> 1.0 + fades over 175ms Emil ease-out, anchored directly to trigger.
class QuorumSelect<T> extends StatefulWidget {
  const QuorumSelect({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.placeholder = '选择...',
    this.prefixLabel,
    this.width,
    this.popoverWidth = 280,
    this.compact = true,
    this.searchable = false,
    this.secondaryToggleLabel = '展开未安装配方',
  });

  final T value;
  final List<QuorumSelectOption<T>> options;
  final ValueChanged<T> onChanged;
  final String placeholder;
  final String? prefixLabel;
  final double? width;
  final double popoverWidth;
  final bool compact;
  final bool searchable;
  final String secondaryToggleLabel;

  @override
  State<QuorumSelect<T>> createState() => _QuorumSelectState<T>();
}

class _QuorumSelectState<T> extends State<QuorumSelect<T>>
    with SingleTickerProviderStateMixin {
  final LayerLink _link = LayerLink();
  final OverlayPortalController _portal = OverlayPortalController();
  late final AnimationController _anim;
  bool _hovered = false;
  bool _openAbove = false;
  bool _showSecondary = false;
  String _query = '';
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _popFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: QuorumMotion.popover,
      reverseDuration: QuorumMotion.popoverExit,
    );
  }

  @override
  void dispose() {
    _anim.dispose();
    _searchCtrl.dispose();
    _popFocus.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_portal.isShowing) {
      _close();
    } else {
      final box = context.findRenderObject() as RenderBox?;
      if (box != null) {
        final pos = box.localToGlobal(Offset.zero);
        final screenH = MediaQuery.sizeOf(context).height;
        _openAbove = (screenH - pos.dy - box.size.height) < 280;
      }
      _query = '';
      _searchCtrl.clear();
      _showSecondary = false;
      _portal.show();
      _anim.forward(from: 0);
    }
  }

  Future<void> _close() async {
    if (!_portal.isShowing) return;
    await _anim.reverse();
    if (_portal.isShowing) _portal.hide();
  }

  QuorumSelectOption<T>? get _selected {
    for (final o in widget.options) {
      if (o.value == widget.value) return o;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final sel = _selected;
    final h = widget.compact ? 29.0 : 34.0;

    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: _buildPopover,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: QuorumPressable(
            onTap: _toggle,
            scaleDown: 0.985,
            child: SizedBox(
              width: widget.width,
              height: h,
              child: AnimatedContainer(
                duration: QuorumMotion.fast,
                curve: QuorumMotion.easeOut,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  color: _hovered ? c.bgSubtle : c.bgSurface,
                  borderRadius: BorderRadius.circular(QuorumRadius.sm),
                  border: Border.all(
                    color: _portal.isShowing
                        ? c.borderFocus
                        : (_hovered ? c.borderStrong : c.border),
                  ),
                ),
                child: Row(
                  mainAxisSize: widget.width != null
                      ? MainAxisSize.max
                      : MainAxisSize.min,
                  children: [
                    if (sel?.dotColor != null) ...[
                      Container(
                        width: 6.5,
                      height: 6.5,
                      decoration: BoxDecoration(
                        color: sel!.dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (widget.prefixLabel != null) ...[
                    Text(
                      widget.prefixLabel!,
                      style: TextStyle(fontSize: 11.5, color: c.textMuted),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    fit: widget.width != null ? FlexFit.tight : FlexFit.loose,
                    child: Text(
                      sel?.label ?? widget.placeholder,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: sel != null ? c.textPrimary : c.textMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 15,
                    color: c.textMuted,
                  ),
                ],
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }

  Widget _buildPopover(BuildContext overlayCtx) {
    final c = context.qc;
    final primaryOpts = widget.options.where((o) => !o.secondary).toList();
    final secondaryOpts = widget.options.where((o) => o.secondary).toList();
    final q = _query.trim().toLowerCase();

    final visible = <QuorumSelectOption<T>>[
      ...primaryOpts,
      if (_showSecondary || q.isNotEmpty) ...secondaryOpts,
    ].where((o) {
      if (q.isEmpty) return true;
      return o.label.toLowerCase().contains(q) ||
          (o.subtitle ?? '').toLowerCase().contains(q) ||
          (o.group ?? '').toLowerCase().contains(q);
    }).toList();

    final curve = CurvedAnimation(parent: _anim, curve: QuorumMotion.easeOut);
    final alignment =
        _openAbove ? Alignment.bottomLeft : Alignment.topLeft;

    return Stack(
      children: [
        // Dismiss scrim
        Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _close(),
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: _openAbove ? Alignment.topLeft : Alignment.bottomLeft,
          followerAnchor: alignment,
          offset: Offset(0, _openAbove ? -5 : 5),
          child: KeyboardListener(
            focusNode: _popFocus,
            autofocus: !widget.searchable && widget.options.length <= 7,
            onKeyEvent: (ev) {
              if (ev is KeyDownEvent &&
                  ev.logicalKey == LogicalKeyboardKey.escape) {
                _close();
              }
            },
            child: FadeTransition(
              opacity: curve,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.96, end: 1.0).animate(curve),
                alignment: alignment,
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    width: widget.popoverWidth,
                    constraints: const BoxConstraints(maxHeight: 340),
                    decoration: BoxDecoration(
                      color: c.bgSurface,
                      borderRadius: BorderRadius.circular(QuorumRadius.md),
                      border: Border.all(color: c.borderStrong),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.14),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(QuorumRadius.md),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.searchable || widget.options.length > 7)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
                              child: SizedBox(
                                height: 30,
                                child: TextField(
                                  controller: _searchCtrl,
                                  onChanged: (v) => setState(() => _query = v),
                                  style: TextStyle(
                                      fontSize: 12, color: c.textPrimary),
                                  decoration: InputDecoration(
                                    hintText: '搜索...',
                                    hintStyle: TextStyle(
                                        fontSize: 12, color: c.textMuted),
                                    prefixIcon: Icon(Icons.search_rounded,
                                        size: 14, color: c.textMuted),
                                    prefixIconConstraints:
                                        const BoxConstraints(minWidth: 30),
                                    contentPadding: EdgeInsets.zero,
                                    filled: true,
                                    fillColor: c.bgSubtle,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(QuorumRadius.sm),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Flexible(
                            child: StatefulBuilder(
                              builder: (ctx, setPopState) {
                                final rows = <Widget>[];
                                String? lastGroup;
                                for (final o in visible) {
                                  if (o.group != null && o.group != lastGroup) {
                                    lastGroup = o.group;
                                    rows.add(
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                            10, 8, 10, 3),
                                        child: Text(
                                          o.group!,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w600,
                                            color: c.textMuted,
                                            letterSpacing: 0.3,
                                          ),
                                        ),
                                      ),
                                    );
                                  }
                                  final isSel = o.value == widget.value;
                                  rows.add(
                                    _PopoverOptionRow(
                                      label: o.label,
                                      subtitle: o.subtitle,
                                      badge: o.badge,
                                      dotColor: o.dotColor,
                                      selected: isSel,
                                      onTap: () {
                                        widget.onChanged(o.value);
                                        _close();
                                      },
                                    ),
                                  );
                                }
                                if (secondaryOpts.isNotEmpty && q.isEmpty) {
                                  rows.add(Divider(height: 1, color: c.border));
                                  rows.add(
                                    InkWell(
                                      onTap: () {
                                        setState(() =>
                                            _showSecondary = !_showSecondary);
                                        setPopState(() {});
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 8),
                                        child: Row(
                                          children: [
                                            Icon(
                                              _showSecondary
                                                  ? Icons.expand_less_rounded
                                                  : Icons.expand_more_rounded,
                                              size: 14,
                                              color: c.textMuted,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              _showSecondary
                                                  ? '收起未安装配方'
                                                  : '${widget.secondaryToggleLabel} (${secondaryOpts.length})',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: c.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                if (rows.isEmpty) {
                                  return Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: Text(
                                      '无匹配选项',
                                      style: TextStyle(
                                          fontSize: 12, color: c.textMuted),
                                    ),
                                  );
                                }
                                return ListView(
                                  padding: const EdgeInsets.symmetric(
                                      vertical: 4),
                                  shrinkWrap: true,
                                  children: rows,
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PopoverOptionRow extends StatefulWidget {
  const _PopoverOptionRow({
    required this.label,
    this.subtitle,
    this.badge,
    this.dotColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String? subtitle;
  final String? badge;
  final Color? dotColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PopoverOptionRow> createState() => _PopoverOptionRowState();
}

class _PopoverOptionRowState extends State<_PopoverOptionRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: widget.selected
                ? c.accentSoft
                : (_hover ? c.bgHover : Colors.transparent),
            borderRadius: BorderRadius.circular(QuorumRadius.sm - 1),
          ),
          child: Row(
            children: [
              if (widget.dotColor != null) ...[
                Container(
                  width: 6.5,
                  height: 6.5,
                  decoration: BoxDecoration(
                    color: widget.dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.2,
                        fontWeight:
                            widget.selected ? FontWeight.w600 : FontWeight.w500,
                        color: c.textPrimary,
                      ),
                    ),
                    if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
                      Text(
                        widget.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, color: c.textMuted),
                      ),
                  ],
                ),
              ),
              if (widget.badge != null && widget.badge!.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  widget.badge!,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: c.textSecondary,
                    fontFeatures: kTabularNums,
                  ),
                ),
              ],
              if (widget.selected) ...[
                const SizedBox(width: 6),
                Icon(Icons.check_rounded, size: 14, color: c.accent),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class QuorumStatusDot extends StatefulWidget {
  const QuorumStatusDot({
    super.key,
    required this.color,
    this.pulse = false,
    this.size = 7,
  });

  final Color color;
  final bool pulse;
  final double size;

  @override
  State<QuorumStatusDot> createState() => _QuorumStatusDotState();
}

class _QuorumStatusDotState extends State<QuorumStatusDot>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  @override
  void initState() {
    super.initState();
    if (widget.pulse) _initAnim();
  }

  void _initAnim() {
    _ctrl ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant QuorumStatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pulse && _ctrl == null) {
      _initAnim();
    } else if (!widget.pulse && _ctrl != null) {
      _ctrl!.dispose();
      _ctrl = null;
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
    );
    if (!widget.pulse || _ctrl == null || MediaQuery.disableAnimationsOf(context)) {
      return dot;
    }
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 1.0).animate(_ctrl!),
      child: dot,
    );
  }
}

class QuorumPill extends StatelessWidget {
  const QuorumPill({
    super.key,
    required this.label,
    this.bg,
    this.fg,
    this.dotColor,
    this.mono = false,
    this.icon,
  });

  final String label;
  final Color? bg;
  final Color? fg;
  final Color? dotColor;
  final bool mono;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final textColor = fg ?? c.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg ?? c.bgSubtle,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dotColor != null) ...[
            QuorumStatusDot(color: dotColor!, size: 6),
            const SizedBox(width: 5),
          ],
          if (icon != null) ...[
            Icon(icon, size: 11.5, color: textColor),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: (mono ? kMonoStyle : const TextStyle()).copyWith(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: textColor,
              fontFeatures: kTabularNums,
            ),
          ),
        ],
      ),
    );
  }
}

/// Fine-grained origin-aware Plugin / MCP Picker (replaces loud bright-green pill).
/// Lets users inspect exact detected plugins/MCP and select per-role subsets or toggle off.
class QuorumPluginPicker extends StatefulWidget {
  const QuorumPluginPicker({
    super.key,
    required this.enabled,
    required this.availablePlugins,
    required this.selectedPlugins,
    required this.onChanged,
  });

  final bool enabled;
  final List<PluginSummary> availablePlugins;
  final List<String> selectedPlugins;
  final void Function(bool enabled, List<String> selected) onChanged;

  @override
  State<QuorumPluginPicker> createState() => _QuorumPluginPickerState();
}

class _QuorumPluginPickerState extends State<QuorumPluginPicker>
    with SingleTickerProviderStateMixin {
  final LayerLink _link = LayerLink();
  final OverlayPortalController _portal = OverlayPortalController();
  late final AnimationController _anim;
  bool _hovered = false;
  bool _openAbove = false;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: QuorumMotion.popover,
      reverseDuration: QuorumMotion.popoverExit,
    );
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_portal.isShowing) {
      _close();
    } else {
      final box = context.findRenderObject() as RenderBox?;
      if (box != null) {
        final pos = box.localToGlobal(Offset.zero);
        final screenH = MediaQuery.sizeOf(context).height;
        _openAbove = (screenH - pos.dy - box.size.height) < 280;
      }
      _portal.show();
      _anim.forward(from: 0);
    }
  }

  Future<void> _close() async {
    if (!_portal.isShowing) return;
    await _anim.reverse();
    if (_portal.isShowing) _portal.hide();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final total = widget.availablePlugins.length;
    final picked = widget.selectedPlugins.length;
    final label = !widget.enabled
        ? '插件关闭'
        : (picked > 0 && total > 0
            ? '插件 $picked/$total'
            : (total > 0 ? '插件 $total' : '插件开'));

    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: _buildPopover,
        child: Tooltip(
          message: widget.enabled
              ? '点击查看并按角色精细勾选官方插件 / MCP'
              : '已关闭插件调用，点击开启或挑选插件',
          child: MouseRegion(
            onEnter: (_) => setState(() => _hovered = true),
            onExit: (_) => setState(() => _hovered = false),
            child: QuorumPressable(
              onTap: _toggle,
              scaleDown: 0.98,
              child: AnimatedContainer(
                duration: QuorumMotion.fast,
                curve: QuorumMotion.easeOut,
                height: 29,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                decoration: BoxDecoration(
                  color: _hovered ? c.bgSubtle : c.bgSurface,
                  borderRadius: BorderRadius.circular(QuorumRadius.sm),
                  border: Border.all(
                    color: _portal.isShowing
                        ? c.borderFocus
                        : (_hovered ? c.borderStrong : c.border),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    QuorumStatusDot(
                      color: widget.enabled ? c.brandTeal : c.textMuted,
                      size: 6,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11.8,
                        fontWeight: FontWeight.w500,
                        color: widget.enabled ? c.textPrimary : c.textMuted,
                        fontFeatures: kTabularNums,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(Icons.keyboard_arrow_down_rounded,
                        size: 14, color: c.textMuted),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPopover(BuildContext overlayCtx) {
    final c = context.qc;
    final curve = CurvedAnimation(parent: _anim, curve: QuorumMotion.easeOut);
    final alignment = _openAbove ? Alignment.bottomRight : Alignment.topRight;

    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _close(),
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: _openAbove ? Alignment.topRight : Alignment.bottomRight,
          followerAnchor: alignment,
          offset: Offset(0, _openAbove ? -5 : 5),
          child: FadeTransition(
            opacity: curve,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1.0).animate(curve),
              alignment: alignment,
              child: Material(
                color: Colors.transparent,
                child: Container(
                  width: 300,
                  constraints: const BoxConstraints(maxHeight: 330),
                  decoration: BoxDecoration(
                    color: c.bgSurface,
                    borderRadius: BorderRadius.circular(QuorumRadius.md),
                    border: Border.all(color: c.borderStrong),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: StatefulBuilder(
                    builder: (ctx, setPopState) {
                      final enabled = widget.enabled;
                      final selected = List<String>.from(widget.selectedPlugins);
                      final allSelected = selected.isEmpty;

                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '官方插件与 MCP 作用域',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: c.textPrimary,
                                    ),
                                  ),
                                ),
                                QuorumButton(
                                  label: enabled ? '关闭插件' : '开启插件',
                                  compact: true,
                                  style: enabled
                                      ? QuorumButtonStyle.ghost
                                      : QuorumButtonStyle.primary,
                                  onTap: () {
                                    widget.onChanged(!enabled, selected);
                                    setPopState(() {});
                                  },
                                ),
                              ],
                            ),
                          ),
                          Divider(height: 1, color: c.border),
                          if (!enabled)
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                '已禁用外部插件，本席位仅凭内置推理作答。',
                                style: TextStyle(
                                    fontSize: 11.8, color: c.textMuted),
                              ),
                            )
                          else if (widget.availablePlugins.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                '当前引擎未探测到已启用的本地插件或 MCP（仍保留透传开关）。',
                                style: TextStyle(
                                    fontSize: 11.8, color: c.textMuted),
                              ),
                            )
                          else
                            Flexible(
                              child: ListView(
                                shrinkWrap: true,
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                children: [
                                  _pluginRow(
                                    c,
                                    name: '全部已启用插件 (${widget.availablePlugins.length})',
                                    sub: '不限范围，按需调用全部官方插件与 MCP',
                                    kind: 'ALL',
                                    checked: allSelected,
                                    onTap: () {
                                      widget.onChanged(true, const []);
                                      setPopState(() {});
                                    },
                                  ),
                                  Divider(height: 6, color: c.border),
                                  for (final pl in widget.availablePlugins)
                                    _pluginRow(
                                      c,
                                      name: pl.name,
                                      sub: pl.detail,
                                      kind: pl.kind.toUpperCase(),
                                      checked: allSelected ||
                                          selected.contains(pl.name),
                                      onTap: () {
                                        final next = allSelected
                                            ? widget.availablePlugins
                                                .map((e) => e.name)
                                                .where((n) => n != pl.name)
                                                .toList()
                                            : (selected.contains(pl.name)
                                                ? selected
                                                    .where((n) => n != pl.name)
                                                    .toList()
                                                : [...selected, pl.name]);
                                        if (next.length ==
                                            widget.availablePlugins.length) {
                                          widget.onChanged(true, const []);
                                        } else if (next.isEmpty) {
                                          widget.onChanged(false, const []);
                                        } else {
                                          widget.onChanged(true, next);
                                        }
                                        setPopState(() {});
                                      },
                                    ),
                                ],
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _pluginRow(
    QuorumColors c, {
    required String name,
    required String sub,
    required String kind,
    required bool checked,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            Icon(
              checked
                  ? Icons.check_box_rounded
                  : Icons.check_box_outline_blank_rounded,
              size: 16,
              color: checked ? c.brandTeal : c.textMuted,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: c.textPrimary,
                    ),
                  ),
                  if (sub.isNotEmpty)
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: c.textMuted),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            QuorumPill(label: kind, mono: true),
          ],
        ),
      ),
    );
  }
}

class QuorumPluginToggle extends StatelessWidget {
  const QuorumPluginToggle({
    super.key,
    required this.enabled,
    required this.pluginCount,
    required this.tooltip,
    required this.onToggle,
  });

  final bool enabled;
  final int pluginCount;
  final String tooltip;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final label = enabled
        ? (pluginCount > 0 ? '插件 $pluginCount' : '插件开')
        : '插件关';
    return Tooltip(
      message: tooltip,
      child: QuorumPressable(
        onTap: onToggle,
        child: AnimatedContainer(
          duration: QuorumMotion.fast,
          curve: QuorumMotion.easeOut,
          height: 29,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: c.bgSurface,
            borderRadius: BorderRadius.circular(QuorumRadius.sm),
            border: Border.all(
              color: enabled ? c.borderStrong : c.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              QuorumStatusDot(
                color: enabled ? c.brandTeal : c.textMuted,
                size: 6,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.8,
                  fontWeight: FontWeight.w500,
                  color: enabled ? c.textPrimary : c.textMuted,
                  fontFeatures: kTabularNums,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Centered modal transition following Emil's modal rules:
/// scale(0.96 -> 1.0) + opacity, 190ms easeOut enter, faster 130ms exit, respects reduced-motion.
Future<T?> showQuorumDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭对话框',
    barrierColor: Colors.black.withValues(alpha: 0.42),
    transitionDuration: reduce ? Duration.zero : QuorumMotion.modal,
    pageBuilder: (ctx, _, _) => builder(ctx),
    transitionBuilder: (ctx, anim, secAnim, child) {
      if (reduce) return child;
      final curved = CurvedAnimation(
        parent: anim,
        curve: QuorumMotion.easeOut,
        reverseCurve: Curves.easeOut,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Transparent Prompt & Role-Contract Inspector Dialog:
/// Shows the user EXACTLY how Quorum instructed this AI (role charter, teammate boundaries,
/// active plugins, AGENTS.md, and previous AI turns).
Future<void> showPromptInspectorDialog({
  required BuildContext context,
  required String title,
  required String prompt,
  String? subtitle,
}) {
  return showQuorumDialog<void>(
    context: context,
    builder: (ctx) {
      final c = ctx.qc;
      return Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 720,
            constraints: const BoxConstraints(maxHeight: 600),
            margin: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: c.bgSurface,
              borderRadius: BorderRadius.circular(QuorumRadius.lg),
              border: Border.all(color: c.borderStrong),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 32,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: c.textPrimary,
                              ),
                            ),
                            if (subtitle != null && subtitle.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                style: TextStyle(
                                    fontSize: 11.5, color: c.textSecondary),
                              ),
                            ],
                          ],
                        ),
                      ),
                      QuorumButton(
                        label: '复制完整指令',
                        compact: true,
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: prompt));
                        },
                      ),
                      const SizedBox(width: 6),
                      QuorumButton(
                        label: '',
                        icon: Icons.close_rounded,
                        compact: true,
                        style: QuorumButtonStyle.ghost,
                        onTap: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: c.border),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: c.bgApp,
                        borderRadius: BorderRadius.circular(QuorumRadius.sm),
                        border: Border.all(color: c.border),
                      ),
                      child: SelectableText(
                        prompt.isEmpty ? '（本条消息无底层指令透视记录）' : prompt,
                        style: kMonoStyle.copyWith(
                          fontSize: 11.8,
                          height: 1.55,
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
      );
    },
  );
}

class QuorumMarkdownView extends StatelessWidget {
  const QuorumMarkdownView({super.key, required this.data});

  final String data;

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    return MarkdownBody(
      data: data,
      selectable: true,
      styleSheet: MarkdownStyleSheet(
        p: TextStyle(
            fontSize: QuorumType.body, height: 1.68, color: c.textPrimary),
        h1: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.25,
            color: c.textPrimary),
        h2: TextStyle(
            fontSize: QuorumType.title,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.15,
            color: c.textPrimary),
        h3: TextStyle(
            fontSize: QuorumType.body,
            fontWeight: FontWeight.w600,
            color: c.textPrimary),
        code: kMonoStyle.copyWith(
          fontSize: QuorumType.caption,
          color: c.textPrimary,
          backgroundColor: c.bgSubtle,
        ),
        codeblockPadding: const EdgeInsets.all(12),
        codeblockDecoration: BoxDecoration(
          color: c.terminalBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: c.border),
        ),
        blockquotePadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        blockquoteDecoration: BoxDecoration(
          color: c.bgSubtle,
          border: Border(left: BorderSide(color: c.brandTeal, width: 3)),
        ),
        listBullet: TextStyle(color: c.textSecondary, fontSize: QuorumType.body),
        horizontalRuleDecoration: BoxDecoration(
          border: Border(top: BorderSide(color: c.border)),
        ),
      ),
    );
  }
}

/// Refined GPU-composited Thinking Indicator for live AI turns.
/// Combines a staggered 3-dot harmonic wave (transform + opacity only),
/// a subtle linear text shimmer sweep, and a tabular elapsed timer (zero extra Timers).
/// Automatically degrades to a calm static indicator when reduced motion is active.
class QuorumThinkingIndicator extends StatefulWidget {
  const QuorumThinkingIndicator({
    super.key,
    this.label = '正在深度思考并组织输出...',
    this.compact = false,
  });

  final String label;
  final bool compact;

  @override
  State<QuorumThinkingIndicator> createState() =>
      _QuorumThinkingIndicatorState();
}

class _QuorumThinkingIndicatorState extends State<QuorumThinkingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final DateTime _startedAt;

  @override
  void initState() {
    super.initState();
    _startedAt = DateTime.now();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1650),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      if (_ctrl.isAnimating) _ctrl.stop();
    } else if (!_ctrl.isAnimating) {
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    if (reduce) {
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: widget.compact ? 9 : 12,
          vertical: widget.compact ? 5 : 8,
        ),
        decoration: BoxDecoration(
          color: c.brandTealSoft.withValues(alpha: 0.65),
          borderRadius: BorderRadius.circular(QuorumRadius.sm),
          border: Border.all(color: c.brandTeal.withValues(alpha: 0.25)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: c.brandTeal,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: widget.compact ? 11.6 : 12.2,
                  fontWeight: FontWeight.w500,
                  color: c.textPrimary,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = _ctrl.value;
        final elapsedSec =
            DateTime.now().difference(_startedAt).inMilliseconds / 1000.0;
        final sweepCenter = -0.35 + t * 1.70;

        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 10 : 12,
            vertical: widget.compact ? 6 : 8,
          ),
          decoration: BoxDecoration(
            color: c.brandTealSoft.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(QuorumRadius.sm),
            border: Border.all(
              color: c.brandTeal.withValues(
                alpha: 0.20 + 0.16 * (0.5 + 0.5 * math.sin(t * 2 * math.pi)),
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 3 staggered harmonic dots (GPU Transform + Opacity only)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(3, (i) {
                  final wave = math.sin((t * 2 * math.pi) - (i * 0.95));
                  final dy = -2.2 * wave;
                  final scale = 0.86 + 0.22 * (0.5 + 0.5 * wave);
                  final opacity = 0.36 + 0.64 * (0.5 + 0.5 * wave);
                  return Padding(
                    padding: EdgeInsets.only(right: i < 2 ? 4 : 0),
                    child: Transform.translate(
                      offset: Offset(0, dy),
                      child: Transform.scale(
                        scale: scale,
                        child: Opacity(
                          opacity: opacity,
                          child: Container(
                            width: 5.5,
                            height: 5.5,
                            decoration: BoxDecoration(
                              color: c.brandTeal,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(width: 9),
              // Subtle linear shimmer across thinking label
              Flexible(
                child: ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: (bounds) => LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    stops: [
                      (sweepCenter - 0.28).clamp(0.0, 1.0),
                      sweepCenter.clamp(0.0, 1.0),
                      (sweepCenter + 0.28).clamp(0.0, 1.0),
                    ],
                    colors: [
                      c.textSecondary,
                      c.brandTeal,
                      c.textSecondary,
                    ],
                  ).createShader(bounds),
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: widget.compact ? 11.6 : 12.2,
                      fontWeight: FontWeight.w600,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ),
              if (elapsedSec >= 0.5) ...[
                const SizedBox(width: 8),
                Text(
                  '${elapsedSec.toStringAsFixed(1)}s',
                  style: kMonoStyle.copyWith(
                    fontSize: 10.6,
                    color: c.brandTeal.withValues(alpha: 0.85),
                    fontFeatures: kTabularNums,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Ant Design X Role Avatar: crisp circular role identity badge with optional green-light indicator.
class QuorumRoleAvatar extends StatelessWidget {
  const QuorumRoleAvatar({
    super.key,
    required this.roleTitle,
    this.isLeader = false,
    this.size = 30,
    this.statusColor,
  });

  final String roleTitle;
  final bool isLeader;
  final double size;
  final Color? statusColor;

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    final lower = roleTitle.toLowerCase();
    final Color fg;
    final Color bg;
    final IconData icon;

    if (isLeader || lower.contains('leader') || lower.contains('总控') || lower.contains('架构')) {
      fg = c.accent;
      bg = c.accentSoft;
      icon = Icons.auto_awesome_rounded;
    } else if (lower.contains('界面') || lower.contains('前端') || lower.contains('视觉') || lower.contains('ui')) {
      fg = c.brandTeal;
      bg = c.brandTealSoft;
      icon = Icons.palette_outlined;
    } else if (lower.contains('测试') || lower.contains('验收') || lower.contains('qa') || lower.contains('审')) {
      fg = c.warning;
      bg = c.warningSoft;
      icon = Icons.verified_outlined;
    } else {
      fg = c.purple;
      bg = c.purpleSoft;
      icon = Icons.code_rounded;
    }

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
              border: Border.all(color: fg.withValues(alpha: 0.28)),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: size * 0.52, color: fg),
          ),
          if (statusColor != null)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: statusColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.bgSurface, width: 1.6),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Non-blocking single-controller entrance animation adhering to Emil's choreography rules:
/// uses GPU Transform + Opacity only, zero Timers, and collapses instantly under reduced motion.
class QuorumEntrance extends StatefulWidget {
  const QuorumEntrance({
    super.key,
    required this.child,
    this.delayMs = 0,
    this.offsetY = 8.0,
  });

  final Widget child;
  final int delayMs;
  final double offsetY;

  @override
  State<QuorumEntrance> createState() => _QuorumEntranceState();
}

class _QuorumEntranceState extends State<QuorumEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _opacity;
  late final Animation<double> _dy;

  @override
  void initState() {
    super.initState();
    final totalMs = widget.delayMs + QuorumMotion.medium.inMilliseconds;
    final startFrac = totalMs > 0 ? (widget.delayMs / totalMs).clamp(0.0, 0.8) : 0.0;
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: totalMs),
    );
    final curve = CurvedAnimation(
      parent: _ctrl,
      curve: Interval(startFrac, 1.0, curve: QuorumMotion.easeOut),
    );
    _opacity = Tween<double>(begin: 0.0, end: 1.0).animate(curve);
    _dy = Tween<double>(begin: widget.offsetY, end: 0.0).animate(curve);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _ctrl.value = 1.0;
    } else if (_ctrl.status == AnimationStatus.dismissed) {
      _ctrl.forward();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, child) => Opacity(
        opacity: _opacity.value,
        child: Transform.translate(
          offset: Offset(0, _dy.value),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

/// Ant Design X ThoughtChain Step Item descriptor.
class QuorumThoughtStep {
  const QuorumThoughtStep({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.status, // pending | running | passed | waiting_gate | looping | failed | skipped
    this.elapsedText = '',
    this.badge = '',
    this.selected = false,
  });

  final String id;
  final String title;
  final String subtitle;
  final String status;
  final String elapsedText;
  final String badge;
  final bool selected;
}

/// Ant Design X ThoughtChain vertical reasoning & workflow timeline.
class QuorumThoughtChain extends StatelessWidget {
  const QuorumThoughtChain({
    super.key,
    required this.steps,
    required this.onSelect,
  });

  final List<QuorumThoughtStep> steps;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.qc;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < steps.length; i++)
          _buildStep(context, c, steps[i], isLast: i == steps.length - 1),
      ],
    );
  }

  Widget _buildStep(
    BuildContext context,
    QuorumColors c,
    QuorumThoughtStep step, {
    required bool isLast,
  }) {
    final isRunning = step.status == 'running';
    final isPassed = step.status == 'passed';
    final isFailed = step.status == 'failed';
    final isWaiting = step.status == 'waiting_gate' || step.status == 'looping';

    final Color nodeColor = isPassed
        ? c.success
        : isRunning
            ? c.accent
            : isFailed
                ? c.danger
                : isWaiting
                    ? c.warning
                    : c.textMuted;

    final IconData nodeIcon = isPassed
        ? Icons.check_rounded
        : isRunning
            ? Icons.autorenew_rounded
            : isFailed
                ? Icons.close_rounded
                : isWaiting
                    ? Icons.pause_rounded
                    : Icons.circle_outlined;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 28,
            child: Column(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  margin: const EdgeInsets.only(top: 10),
                  decoration: BoxDecoration(
                    color: nodeColor.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: nodeColor.withValues(alpha: isRunning ? 0.9 : 0.45),
                      width: isRunning ? 1.5 : 1,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: isRunning
                      ? QuorumStatusDot(color: nodeColor, pulse: true, size: 7)
                      : Icon(nodeIcon, size: 12.5, color: nodeColor),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: isPassed
                          ? c.success.withValues(alpha: 0.45)
                          : c.borderStrong,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
              child: QuorumPressable(
                onTap: () => onSelect(step.id),
                scaleDown: 0.992,
                child: AnimatedContainer(
                  duration: QuorumMotion.fast,
                  padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
                  decoration: BoxDecoration(
                    color: c.bgSurface,
                    borderRadius: BorderRadius.circular(QuorumRadius.md),
                    border: Border.all(
                      color: step.selected
                          ? c.accent
                          : (isRunning
                              ? c.accent.withValues(alpha: 0.45)
                              : c.border),
                      width: step.selected ? 1.4 : 1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              step.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                          if (step.badge.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            QuorumPill(
                              label: step.badge,
                              bg: nodeColor.withValues(alpha: 0.12),
                              fg: nodeColor,
                            ),
                          ],
                          if (step.elapsedText.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Text(
                              step.elapsedText,
                              style: kMonoStyle.copyWith(
                                fontSize: 10.6,
                                color: c.textMuted,
                                fontFeatures: kTabularNums,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (step.subtitle.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          step.subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.8,
                            height: 1.45,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Color parseHexColor(String hex, Color fallback) {
  final clean = hex.replaceAll('#', '').trim();
  if (clean.length == 6) {
    final v = int.tryParse('FF$clean', radix: 16);
    if (v != null) return Color(v);
  }
  return fallback;
}

Color statusColorFor(String st, QuorumColors c) => switch (st) {
      'online' || 'consensus' || 'completed' => c.success,
      'running' => c.accent,
      'probing' => c.textMuted,
      'objecting' ||
      'unconfigured' ||
      'auth_required' ||
      'waiting_approval' ||
      'waiting_gate' =>
        c.warning,
      'degraded' || 'offline' || 'failed' => c.danger,
      _ => c.textMuted,
    };

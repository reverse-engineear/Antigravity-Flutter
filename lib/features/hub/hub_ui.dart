import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A hub palette. [dark] is the shipped look sampled from the real
/// Antigravity desktop agent (2.41.1 hub); [light] keeps the same structure
/// with paper surfaces and darker accents.
class HubPalette {
  final Brightness brightness;
  final Color canvas;
  final Color chrome;
  final Color sidebar;
  final Color panel;
  final Color card;
  final Color cardHi;
  final Color menu;
  final Color hover;
  final Color selected;
  final Color border;
  final Color borderHi;
  final Color text;
  final Color textBody;
  final Color textDim;
  final Color textFaint;
  final Color accent;
  final Color accentSoft;
  final Color green;
  final Color red;
  final Color amber;
  final Color bubble;
  final Color bubbleText;
  final Color input;

  const HubPalette({
    required this.brightness,
    required this.canvas,
    required this.chrome,
    required this.sidebar,
    required this.panel,
    required this.card,
    required this.cardHi,
    required this.menu,
    required this.hover,
    required this.selected,
    required this.border,
    required this.borderHi,
    required this.text,
    required this.textBody,
    required this.textDim,
    required this.textFaint,
    required this.accent,
    required this.accentSoft,
    required this.green,
    required this.red,
    required this.amber,
    required this.bubble,
    required this.bubbleText,
    required this.input,
  });

  bool get isDark => brightness == Brightness.dark;

  static const dark = HubPalette(
    brightness: Brightness.dark,
    // Sampled from Antigravity desktop 2.42.0 screenshots.
    canvas: Color(0xFF070708),
    chrome: Color(0xFF111114),
    sidebar: Color(0xFF111114),
    panel: Color(0xFF070708),
    card: Color(0xFF131317),
    cardHi: Color(0xFF1A1A1F),
    menu: Color(0xFF131317),
    hover: Color(0xFF1B1B20),
    selected: Color(0xFF1F1F24),
    border: Color(0xFF1C1C21),
    borderHi: Color(0xFF2C2C33),
    text: Color(0xFFF3F3F5),
    textBody: Color(0xFFE2E2E6),
    textDim: Color(0xFF9A9AA3),
    textFaint: Color(0xFF80808A),
    accent: Color(0xFF2F71E3),
    accentSoft: Color(0x333B82F6),
    green: Color(0xFF34A853),
    red: Color(0xFFE5484D),
    amber: Color(0xFFE8B14C),
    bubble: Color(0xFF131317),
    bubbleText: Color(0xFFE6E6EA),
    input: Color(0xFF15151A),
  );

  static const light = HubPalette(
    brightness: Brightness.light,
    canvas: Color(0xFFFFFFFF),
    chrome: Color(0xFFF5F6F8),
    sidebar: Color(0xFFF5F6F8),
    panel: Color(0xFFFFFFFF),
    card: Color(0xFFFFFFFF),
    cardHi: Color(0xFFF3F5F8),
    menu: Color(0xFFFFFFFF),
    hover: Color(0xFFEDEFF3),
    selected: Color(0xFFE4E8EF),
    border: Color(0xFFE3E5EA),
    borderHi: Color(0xFFCFD4DC),
    text: Color(0xFF17181B),
    textBody: Color(0xFF2A2C31),
    textDim: Color(0xFF5F646D),
    textFaint: Color(0xFF666D7A),
    accent: Color(0xFF2563EB),
    accentSoft: Color(0x1F2563EB),
    green: Color(0xFF16803C),
    red: Color(0xFFD92D20),
    amber: Color(0xFF8A5A00),
    bubble: Color(0xFFEFF1F5),
    bubbleText: Color(0xFF17181B),
    input: Color(0xFFF7F8FA),
  );

  /// Raises text and outline contrast without changing hue.
  HubPalette contrast({bool strong = false}) {
    if (!strong) return this;
    return HubPalette(
      brightness: brightness,
      canvas: canvas,
      chrome: chrome,
      sidebar: sidebar,
      panel: panel,
      card: card,
      cardHi: cardHi,
      menu: menu,
      hover: hover,
      selected: selected,
      border: borderHi,
      borderHi: textFaint,
      text: text,
      textBody: text,
      textDim: text,
      textFaint: textDim,
      accent: accent,
      accentSoft: accentSoft,
      green: green,
      red: red,
      amber: amber,
      bubble: bubble,
      bubbleText: bubbleText,
      input: input,
    );
  }

  static HubPalette of({required bool dark, bool strong = false}) =>
      (dark ? HubPalette.dark : HubPalette.light).contrast(strong: strong);
}

/// Active hub palette. The app selects it once per theme change; isolated
/// widget tests get the shipped dark look.
class HubColors {
  static HubPalette _palette = HubPalette.dark;

  static HubPalette get palette => _palette;

  static void use(HubPalette palette) => _palette = palette;

  static Color get canvas => _palette.canvas;
  static Color get chrome => _palette.chrome;
  static Color get sidebar => _palette.sidebar;
  static Color get panel => _palette.panel;
  static Color get card => _palette.card;
  static Color get cardHi => _palette.cardHi;
  static Color get menu => _palette.menu;
  static Color get hover => _palette.hover;
  static Color get selected => _palette.selected;
  static Color get border => _palette.border;
  static Color get borderHi => _palette.borderHi;
  static Color get text => _palette.text;
  static Color get textBody => _palette.textBody;
  static Color get textDim => _palette.textDim;
  static Color get textFaint => _palette.textFaint;
  static Color get accent => _palette.accent;
  static Color get accentSoft => _palette.accentSoft;
  static Color get green => _palette.green;
  static Color get red => _palette.red;
  static Color get amber => _palette.amber;
  static Color get bubble => _palette.bubble;
  static Color get bubbleText => _palette.bubbleText;
  static Color get input => _palette.input;

  static BorderSide get shapeBorder => BorderSide(color: border, width: 1);
}

/// Motion duration respecting the app/OS reduced-motion preference.
Duration hubMotion(BuildContext context, [int milliseconds = 150]) {
  final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  return reduce ? Duration.zero : Duration(milliseconds: milliseconds);
}

/// The UI font family. `AntigravityApp` sets it from the Appearance setting;
/// an empty value means the platform default.
String hubFontFamily = 'Liberation Sans';

/// Local identity shown in settings. The shipped hub shows the signed-in
/// Google account; this build runs without an account and says so.
({String name, String email, String initials}) hubUser() {
  final user = (Platform.environment['USER'] ?? 'local-user')
      .replaceAll('_', ' ')
      .replaceAll('-', ' ');
  final name = user
      .split(' ')
      .where((part) => part.isNotEmpty)
      .map((part) => part[0].toUpperCase() + part.substring(1))
      .join(' ');
  final initials = name.split(' ').take(2).map((p) => p[0]).join();
  return (name: name, email: '$name@localhost', initials: initials);
}

TextStyle get hubFont => TextStyle(
  fontFamily: hubFontFamily.isEmpty ? null : hubFontFamily,
  fontFamilyFallback: const [
    'Google Sans',
    'Roboto',
    'Liberation Sans',
    'Noto Sans',
    'DejaVu Sans',
  ],
);

TextStyle hubText(
  double size, {
  Color? color,
  FontWeight weight = FontWeight.w400,
  double? height,
  double? letterSpacing,
}) => hubFont.copyWith(
  fontSize: size,
  color: color ?? HubColors.text,
  fontWeight: weight,
  height: height,
  letterSpacing: letterSpacing,
);

/// The Antigravity arch mark: a filled dome with flared feet and a concave
/// underside. Outline traced from the shipped 2.41.1 hub bundle.
class HubMark extends StatelessWidget {
  final double size;
  final Color? color;

  const HubMark({super.key, this.size = 28, this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _MarkPainter(color ?? HubColors.text)),
    );
  }
}

class _MarkPainter extends CustomPainter {
  final Color color;

  _MarkPainter(this.color);

  static const List<(double, double)> _outline = [
    (0.000, 0.987),
    (0.012, 0.960),
    (0.061, 0.905),
    (0.159, 0.689),
    (0.220, 0.419),
    (0.244, 0.365),
    (0.256, 0.284),
    (0.342, 0.095),
    (0.427, 0.013),
    (0.494, -0.013),
    (0.585, 0.027),
    (0.671, 0.135),
    (0.695, 0.189),
    (0.695, 0.216),
    (0.744, 0.351),
    (0.768, 0.486),
    (0.793, 0.540),
    (0.805, 0.622),
    (0.829, 0.676),
    (0.829, 0.703),
    (0.927, 0.919),
    (0.976, 0.973),
    (0.878, 0.987),
    (0.780, 0.878),
    (0.756, 0.824),
    (0.732, 0.797),
    (0.683, 0.689),
    (0.622, 0.608),
    (0.573, 0.581),
    (0.439, 0.568),
    (0.378, 0.595),
    (0.329, 0.649),
    (0.293, 0.703),
    (0.244, 0.811),
    (0.171, 0.919),
    (0.122, 0.973),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    canvas.drawPath(_path(size), paint);
  }

  /// Catmull-Rom through the traced outline, so the small mark and the hero
  /// watermark share one silhouette.
  Path _path(Size size) {
    final pts = [
      for (final o in _outline) Offset(o.$1 * size.width, o.$2 * size.height),
    ];
    final n = pts.length;
    final path = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (var i = 0; i < n; i++) {
      final p0 = pts[(i - 1 + n) % n];
      final p1 = pts[i];
      final p2 = pts[(i + 1) % n];
      final p3 = pts[(i + 2) % n];
      path.cubicTo(
        p1.dx + (p2.dx - p0.dx) / 6,
        p1.dy + (p2.dy - p0.dy) / 6,
        p2.dx - (p3.dx - p1.dx) / 6,
        p2.dy - (p3.dy - p1.dy) / 6,
        p2.dx,
        p2.dy,
      );
    }
    return path..close();
  }

  @override
  bool shouldRepaint(covariant _MarkPainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Faint starfield behind the hero, as in the shipped hub bundle.
class StarField extends StatelessWidget {
  const StarField({super.key});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _StarPainter(), size: Size.infinite);
  }
}

class _StarPainter extends CustomPainter {
  static final List<({double x, double y, double r, double o})> _stars = () {
    final rng = math.Random(2420);
    return List.generate(46, (_) {
      return (
        x: 0.21 + rng.nextDouble() * 0.58,
        y: 0.60 + rng.nextDouble() * 0.22,
        r: 0.4 + rng.nextDouble() * 1.05,
        o: 0.03 + rng.nextDouble() * 0.20,
      );
    });
  }();

  @override
  void paint(Canvas canvas, Size size) {
    for (final star in _stars) {
      final paint = Paint()
        ..color = Colors.white.withValues(alpha: star.o)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(
        Offset(star.x * size.width, star.y * size.height),
        star.r,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Ghost icon button with the hub's 6px hover fill.
class HubIconButton extends StatefulWidget {
  final IconData icon;
  final double size;
  final String? tooltip;
  final VoidCallback? onTap;
  final Color? color;
  final double box;

  /// Mirrors the glyph horizontally (used for right-panel toggles).
  final bool flipIcon;

  const HubIconButton({
    super.key,
    required this.icon,
    this.size = 16,
    this.tooltip,
    this.onTap,
    this.color,
    this.box = 28,
    this.flipIcon = false,
  });

  @override
  State<HubIconButton> createState() => _HubIconButtonState();
}

class _HubIconButtonState extends State<HubIconButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final motion = hubMotion(context, 110);
    final child = MouseRegion(
      cursor: widget.onTap == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: widget.onTap == null
            ? null
            : (_) => setState(() => _pressed = true),
        onTapUp: widget.onTap == null
            ? null
            : (_) => setState(() => _pressed = false),
        onTapCancel: widget.onTap == null
            ? null
            : () => setState(() => _pressed = false),
        child: AnimatedScale(
          scale: _pressed ? 0.86 : 1,
          duration: hubMotion(context, 80),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: motion,
            curve: Curves.easeOut,
            width: widget.box,
            height: widget.box,
            decoration: BoxDecoration(
              color: _pressed
                  ? HubColors.selected
                  : (_hover ? HubColors.hover : Colors.transparent),
              borderRadius: BorderRadius.circular(6),
            ),
            child: AnimatedSwitcher(
              duration: motion,
              child: KeyedSubtree(
                key: ValueKey('${widget.icon.codePoint}-${widget.flipIcon}'),
                child: widget.flipIcon
                    ? Transform.flip(
                        flipX: true,
                        child: Icon(
                          widget.icon,
                          size: widget.size,
                          color: _pressed
                              ? HubColors.text
                              : (widget.color ?? HubColors.textDim),
                        ),
                      )
                    : Icon(
                        widget.icon,
                        size: widget.size,
                        color: _pressed
                            ? HubColors.text
                            : (widget.color ?? HubColors.textDim),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
    final labelled = Semantics(
      button: true,
      label: widget.tooltip,
      enabled: widget.onTap != null,
      child: child,
    );
    if (widget.tooltip == null) return labelled;
    return Tooltip(
      message: widget.tooltip!,
      waitDuration: const Duration(milliseconds: 420),
      decoration: BoxDecoration(
        color: HubColors.menu,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: HubColors.border),
      ),
      textStyle: hubText(11.5),
      child: labelled,
    );
  }
}

/// Text row used across the sidebar and menus.
class HubRow extends StatefulWidget {
  final IconData? icon;
  final Widget? leading;
  final String label;
  final String? trailing;
  final Widget? trailingWidget;
  final bool selected;
  final bool disabled;
  final VoidCallback? onTap;
  final double height;
  final Color? color;

  const HubRow({
    super.key,
    this.icon,
    this.leading,
    required this.label,
    this.trailing,
    this.trailingWidget,
    this.selected = false,
    this.disabled = false,
    this.onTap,
    this.height = 32,
    this.color,
  });

  @override
  State<HubRow> createState() => _HubRowState();
}

class _HubRowState extends State<HubRow> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final motion = hubMotion(context, 120);
    return MouseRegion(
      cursor: widget.onTap == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: widget.onTap == null
            ? null
            : (_) => setState(() => _pressed = true),
        onTapUp: widget.onTap == null
            ? null
            : (_) => setState(() => _pressed = false),
        onTapCancel: widget.onTap == null
            ? null
            : () => setState(() => _pressed = false),
        child: AnimatedScale(
          scale: _pressed ? 0.985 : 1,
          duration: hubMotion(context, 90),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: motion,
            curve: Curves.easeOut,
            height: widget.height,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _pressed
                  ? HubColors.selected
                  : widget.selected
                  ? HubColors.selected
                  : (_hover ? HubColors.hover : Colors.transparent),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                if (widget.leading != null) ...[
                  widget.leading!,
                  const SizedBox(width: 8),
                ] else if (widget.icon != null) ...[
                  Icon(
                    widget.icon,
                    size: 16,
                    color: widget.disabled
                        ? HubColors.textFaint
                        : (widget.color ?? HubColors.textDim),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: hubText(
                      13.5,
                      color: widget.disabled
                          ? HubColors.textFaint
                          : (widget.color ?? HubColors.textBody),
                    ),
                  ),
                ),
                if (widget.trailing != null)
                  Text(
                    widget.trailing!,
                    style: hubText(11.5, color: HubColors.textFaint),
                  ),
                if (widget.trailingWidget != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: widget.trailingWidget,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating menu container matching the hub popovers.
class HubMenu extends StatelessWidget {
  final double? width;
  final Widget child;
  final EdgeInsets padding;

  const HubMenu({
    super.key,
    this.width,
    required this.child,
    this.padding = const EdgeInsets.symmetric(vertical: 6),
  });

  @override
  Widget build(BuildContext context) {
    final motion = hubMotion(context, 140);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motion,
      curve: Curves.easeOutCubic,
      builder: (context, value, menu) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 6 * (1 - value)),
          child: Transform.scale(
            scale: 0.98 + 0.02 * value,
            alignment: Alignment.topLeft,
            child: menu,
          ),
        ),
      ),
      child: Container(
        width: width,
        padding: padding,
        decoration: BoxDecoration(
          color: HubColors.menu,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: HubColors.borderHi),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: child,
      ),
    );
  }
}

class HubMenuHeader extends StatelessWidget {
  final String label;
  final Widget? trailing;

  const HubMenuHeader(this.label, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: hubText(11.5, color: HubColors.textDim)),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class HubMenuDivider extends StatelessWidget {
  const HubMenuDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 5),
      child: Divider(height: 1, thickness: 1, color: HubColors.border),
    );
  }
}

/// Two-state segmented control used in settings.
/// Compact on/off switch used by the MCP server rows. The shipped app draws a
/// 34x20 pill rather than Material's 52px switch, which is too wide for the
/// inline settings rows.
class HubSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;

  const HubSwitch({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Semantics(
      toggled: value,
      child: GestureDetector(
        onTap: enabled ? () => onChanged!(!value) : null,
        child: AnimatedContainer(
          duration: hubMotion(context, 140),
          curve: Curves.easeOut,
          width: 34,
          height: 20,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: value
                ? (enabled
                      ? HubColors.accent
                      : HubColors.accent.withValues(alpha: 0.5))
                : HubColors.cardHi,
            borderRadius: BorderRadius.circular(999),
          ),
          child: AnimatedAlign(
            duration: hubMotion(context, 140),
            curve: Curves.easeOut,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 16,
              height: 16,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small status dot with a label, driven by the live MCP connection state.
class HubStatusDot extends StatelessWidget {
  final Color color;
  final String label;
  final String? tooltip;

  const HubStatusDot({
    super.key,
    required this.color,
    required this.label,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: hubText(11.5, color: HubColors.textDim)),
      ],
    );
    return tooltip == null ? row : Tooltip(message: tooltip!, child: row);
  }
}

class HubSegmented<T> extends StatelessWidget {
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  const HubSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: HubColors.input,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: HubColors.cardHi),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in options)
            GestureDetector(
              onTap: () => onChanged(option.$1),
              child: AnimatedContainer(
                duration: hubMotion(context, 140),
                curve: Curves.easeOut,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: option.$1 == value
                      ? HubColors.hover
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: AnimatedDefaultTextStyle(
                  duration: hubMotion(context, 140),
                  style: hubText(
                    12,
                    color: option.$1 == value
                        ? HubColors.text
                        : HubColors.textDim,
                  ),
                  child: Text(option.$2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Small dropdown-looking value chip.
class HubValueChip extends StatefulWidget {
  final String label;
  final Widget? leading;
  final VoidCallback? onTap;
  final bool chevron;

  const HubValueChip({
    super.key,
    required this.label,
    this.leading,
    this.onTap,
    this.chevron = true,
  });

  @override
  State<HubValueChip> createState() => _HubValueChipState();
}

class _HubValueChipState extends State<HubValueChip> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.onTap == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _pressed = false;
      }),
      child: GestureDetector(
        onTap: widget.onTap,
        onTapDown: widget.onTap == null
            ? null
            : (_) => setState(() => _pressed = true),
        onTapUp: widget.onTap == null
            ? null
            : (_) => setState(() => _pressed = false),
        onTapCancel: widget.onTap == null
            ? null
            : () => setState(() => _pressed = false),
        child: AnimatedScale(
          scale: _pressed ? 0.96 : 1,
          duration: hubMotion(context, 90),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: hubMotion(context, 130),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: _hover ? HubColors.selected : HubColors.cardHi,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color: _pressed ? HubColors.accent : HubColors.borderHi,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.leading != null) ...[
                  widget.leading!,
                  const SizedBox(width: 6),
                ],
                Text(widget.label, style: hubText(12.5)),
                if (widget.chevron) ...[
                  const SizedBox(width: 5),
                  AnimatedRotation(
                    turns: _hover ? 0.5 : 0,
                    duration: hubMotion(context, 150),
                    child: Icon(
                      Icons.expand_more,
                      size: 14,
                      color: HubColors.textDim,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Full-width settings row with a label, description and trailing control.
class HubSettingRow extends StatelessWidget {
  final String label;
  final String? description;

  /// A dimmer line between the label and the description, for rows that group
  /// several settings under one heading (she shipped app does this on the
  /// keyboard-shortcut row).
  final String? eyebrow;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Long command lines are clipped instead of wrapped; the tooltip carries the
  /// full text.
  final int? descriptionMaxLines;

  const HubSettingRow({
    super.key,
    required this.label,
    this.description,
    this.eyebrow,
    this.trailing,
    this.onTap,
    this.descriptionMaxLines,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: hubText(13.5, color: HubColors.text)),
                  if (eyebrow != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      eyebrow!,
                      style: hubText(11.5, color: HubColors.textFaint),
                    ),
                  ],
                  if (description != null) ...[
                    const SizedBox(height: 3),
                    Tooltip(
                      message: description!,
                      waitDuration: const Duration(milliseconds: 600),
                      child: Text(
                        description!,
                        maxLines: descriptionMaxLines,
                        overflow: descriptionMaxLines == null
                            ? TextOverflow.clip
                            : TextOverflow.ellipsis,
                        style: hubText(12.5, color: HubColors.textDim),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 20), trailing!],
          ],
        ),
      ),
    );
  }
}

class HubCard extends StatelessWidget {
  final List<Widget> children;
  final EdgeInsets margin;

  const HubCard({
    super.key,
    required this.children,
    this.margin = const EdgeInsets.only(bottom: 22),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: margin,
      decoration: BoxDecoration(
        color: HubColors.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: HubColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

/// Dialog shell used for create forms and file previews.
class HubDialog extends StatelessWidget {
  final String title;
  final String? subtitle;
  final double width;
  final List<Widget> children;
  final List<Widget> actions;

  /// When set, a close affordance is shown at the top-right of the title row.
  final VoidCallback? onClose;

  const HubDialog({
    super.key,
    required this.title,
    this.subtitle,
    this.width = 520,
    required this.children,
    this.actions = const [],
    this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: HubColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: HubColors.borderHi),
      ),
      child: SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        title,
                        style: hubText(17, weight: FontWeight.w600),
                      ),
                    ),
                  ),
                  if (onClose != null)
                    HubIconButton(
                      icon: Icons.close,
                      size: 15,
                      box: 26,
                      onTap: onClose,
                    ),
                ],
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 6),
                Text(subtitle!, style: hubText(12.5, color: HubColors.textDim)),
              ],
              const SizedBox(height: 16),
              ...children,
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    for (final action in actions) ...[
                      action,
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HubPressScale extends StatefulWidget {
  final Widget child;
  final bool enabled;

  const _HubPressScale({required this.child, required this.enabled});

  @override
  State<_HubPressScale> createState() => _HubPressScaleState();
}

class _HubPressScaleState extends State<_HubPressScale> {
  bool _pressed = false;

  void _set(bool value) {
    if (!mounted || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: widget.enabled ? (_) => _set(true) : null,
      onPointerUp: widget.enabled ? (_) => _set(false) : null,
      onPointerCancel: widget.enabled ? (_) => _set(false) : null,
      child: AnimatedScale(
        scale: _pressed ? 0.95 : 1,
        duration: hubMotion(context, 90),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

class HubPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Widget? trailing;

  const HubPrimaryButton({
    super.key,
    required this.label,
    this.onTap,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return _HubPressScale(
      enabled: onTap != null,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          backgroundColor: HubColors.accent,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          animationDuration: hubMotion(context, 140),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: hubText(12.5, weight: FontWeight.w500),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            if (trailing != null) ...[const SizedBox(width: 6), trailing!],
          ],
        ),
      ),
    );
  }
}

class HubGhostButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;

  const HubGhostButton({super.key, required this.label, this.onTap});

  @override
  Widget build(BuildContext context) {
    return _HubPressScale(
      enabled: onTap != null,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: HubColors.textBody,
          backgroundColor: HubColors.cardHi,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          animationDuration: hubMotion(context, 140),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: hubText(12.5),
        ),
        child: Text(label),
      ),
    );
  }
}

/// Re-paste dialog for a model credential. The token stays masked and can be
/// dropped in from the clipboard, which is the common way to rotate a key.
class HubApiKeyDialog extends StatefulWidget {
  final String title;
  final String subtitle;
  final String current;

  const HubApiKeyDialog({
    super.key,
    required this.title,
    required this.subtitle,
    required this.current,
  });

  /// Returns the new token, or null when the dialog is dismissed.
  static Future<String?> show(
    BuildContext context, {
    required String title,
    required String subtitle,
    required String current,
  }) {
    return showDialog<String>(
      context: context,
      builder: (context) =>
          HubApiKeyDialog(title: title, subtitle: subtitle, current: current),
    );
  }

  @override
  State<HubApiKeyDialog> createState() => _HubApiKeyDialogState();
}

class _HubApiKeyDialogState extends State<HubApiKeyDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.current,
  );
  bool _obscure = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = (data?.text ?? '').trim();
    if (text.isEmpty) return;
    _controller.text = text;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return HubDialog(
      title: widget.title,
      subtitle: widget.subtitle,
      width: 560,
      children: [
        TextField(
          controller: _controller,
          autofocus: true,
          obscureText: _obscure,
          style: hubText(13),
          cursorColor: HubColors.text,
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
          decoration: InputDecoration(
            hintText: 'Paste the token, e.g. sk-…',
            hintStyle: hubText(12.5, color: HubColors.textFaint),
            filled: true,
            fillColor: HubColors.input,
            isDense: true,
            contentPadding: const EdgeInsets.all(12),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                HubIconButton(
                  icon: _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  tooltip: _obscure ? 'Show token' : 'Hide token',
                  onTap: () => setState(() => _obscure = !_obscure),
                ),
                HubIconButton(
                  icon: Icons.content_paste,
                  tooltip: 'Paste from clipboard',
                  onTap: _paste,
                ),
                const SizedBox(width: 6),
              ],
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: HubColors.borderHi),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: HubColors.borderHi),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: HubColors.accent),
            ),
          ),
        ),
      ],
      actions: [
        HubGhostButton(
          label: 'Cancel',
          onTap: () => Navigator.of(context).pop(),
        ),
        HubPrimaryButton(
          label: 'Save',
          onTap: () => Navigator.of(context).pop(_controller.text.trim()),
        ),
      ],
    );
  }
}

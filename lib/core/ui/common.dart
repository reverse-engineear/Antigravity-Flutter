import 'package:flutter/material.dart';

import '../theme.dart';

class HoverBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, bool hovered) builder;

  const HoverBuilder({super.key, required this.builder});

  @override
  State<HoverBuilder> createState() => _HoverBuilderState();
}

class _HoverBuilderState extends State<HoverBuilder> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: widget.builder(context, _hovered),
  );
}

class GradientAvatar extends StatelessWidget {
  final double size;
  final IconData icon;
  final String? text;

  const GradientAvatar({
    super.key,
    this.size = 22,
    this.icon = Icons.auto_awesome,
    this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: AgColors.accentGradient,
        shape: BoxShape.circle,
      ),
      child: text != null
          ? Text(
              text!,
              style: TextStyle(
                fontSize: size * 0.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            )
          : Icon(icon, size: size * 0.55, color: Colors.white),
    );
  }
}

class SectionLabel extends StatelessWidget {
  final String text;
  final EdgeInsets padding;

  const SectionLabel(
    this.text, {
    super.key,
    this.padding = const EdgeInsets.fromLTRB(12, 16, 12, 6),
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        color: AgColors.textFaint,
        fontSize: 10.5,
        letterSpacing: 0.9,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class IconSquareButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;

  const IconSquareButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        enabled: onPressed != null,
        child: HoverBuilder(
          builder: (context, hovered) => InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active
                    ? AgColors.surfaceHi
                    : hovered
                    ? AgColors.surface
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: active ? AgColors.borderHi : Colors.transparent,
                ),
              ),
              child: Icon(
                icon,
                size: 17,
                color: active ? AgColors.text : AgColors.textDim,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  final String label;
  final Color color;

  const StatusPill(this.label, this.color, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class CodeBlock extends StatelessWidget {
  final String text;

  const CodeBlock(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AgColors.surfaceHi,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AgColors.border),
      ),
      child: SelectableText(text, style: kMono),
    );
  }
}

/// Collapses a just-typed `-->` (or `--->`) into `->` at the caret so prompt
/// text gets the arrow form whether one or two dashes were typed. A single
/// `->` is left as it is.
void applyArrowAutocorrect(TextEditingController controller) {
  final value = controller.value;
  final selection = value.selection;
  if (!selection.isValid || !selection.isCollapsed) return;
  final text = value.text;
  final cursor = selection.baseOffset;
  if (cursor < 3 || cursor > text.length) return;
  if (text[cursor - 1] != '>' || text[cursor - 2] != '-') return;
  if (text[cursor - 3] != '-') return;
  var start = cursor - 2;
  while (start > 0 && text[start - 1] == '-') {
    start--;
  }
  final next = text.replaceRange(start, cursor, '->');
  controller.value = value.copyWith(
    text: next,
    selection: TextSelection.collapsed(offset: start + 2),
    composing: TextRange.empty,
  );
}

import 'package:flutter/material.dart';

/// The Antigravity look: near-black canvas, low-contrast borders, a single
/// blue accent and generous radii.
class AgColors {
  static const canvas = Color(0xFF0B0C0E);
  static const sidebar = Color(0xFF0F1013);
  static const surface = Color(0xFF15161A);
  static const surfaceHi = Color(0xFF1B1D22);
  static const border = Color(0xFF24262C);
  static const borderHi = Color(0xFF31343C);
  static const text = Color(0xFFE8E9EC);
  static const textDim = Color(0xFF9A9FA8);
  static const textFaint = Color(0xFF666B74);
  static const accent = Color(0xFF5B8CFF);
  static const accentSoft = Color(0x335B8CFF);
  static const violet = Color(0xFF9D7BFF);
  static const green = Color(0xFF3ECF8E);
  static const red = Color(0xFFF2555A);
  static const amber = Color(0xFFE8B14C);

  static const accentGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF6EA8FF), Color(0xFF9D7BFF)],
  );
}

ThemeData buildTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: AgColors.canvas,
    canvasColor: AgColors.canvas,
    colorScheme: base.colorScheme.copyWith(
      brightness: Brightness.dark,
      primary: AgColors.accent,
      secondary: AgColors.violet,
      surface: AgColors.surface,
      onSurface: AgColors.text,
      error: AgColors.red,
    ),
    dividerColor: AgColors.border,
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(
        color: AgColors.surfaceHi,
        borderRadius: BorderRadius.all(Radius.circular(6)),
        border: Border.fromBorderSide(BorderSide(color: AgColors.border)),
      ),
      textStyle: TextStyle(color: AgColors.text, fontSize: 12),
      waitDuration: Duration(milliseconds: 350),
    ),
    textTheme: base.textTheme.apply(
      bodyColor: AgColors.text,
      displayColor: AgColors.text,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: AgColors.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: AgColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: AgColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: AgColors.accent),
      ),
      hintStyle: TextStyle(color: AgColors.textFaint, fontSize: 13),
      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll<double>(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.hovered)
            ? const Color(0xFF3B3F47)
            : const Color(0xFF2A2D33),
      ),
    ),
  );
}

const kMono = TextStyle(
  fontFamily: 'JetBrains Mono',
  fontFamilyFallback: ['Menlo', 'Consolas', 'monospace'],
  fontSize: 12.5,
  height: 1.55,
  color: AgColors.textDim,
);

TextStyle dim([double size = 12, FontWeight weight = FontWeight.w400]) =>
    TextStyle(color: AgColors.textDim, fontSize: size, fontWeight: weight);

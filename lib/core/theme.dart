import 'package:flutter/material.dart';

/// Semantic colors for one theme. Two palettes ship: [AgPalette.dark] (the
/// original Antigravity look) and [AgPalette.light] (same structure, inverted
/// surfaces). [contrast] returns the high-contrast variant of either.
class AgPalette {
  final Brightness brightness;
  final Color canvas;
  final Color sidebar;
  final Color surface;
  final Color surfaceHi;
  final Color border;
  final Color borderHi;
  final Color text;
  final Color textDim;
  final Color textFaint;
  final Color accent;
  final Color accentSoft;
  final Color violet;
  final Color green;
  final Color red;
  final Color amber;
  final LinearGradient accentGradient;

  const AgPalette({
    required this.brightness,
    required this.canvas,
    required this.sidebar,
    required this.surface,
    required this.surfaceHi,
    required this.border,
    required this.borderHi,
    required this.text,
    required this.textDim,
    required this.textFaint,
    required this.accent,
    required this.accentSoft,
    required this.violet,
    required this.green,
    required this.red,
    required this.amber,
    required this.accentGradient,
  });

  bool get isDark => brightness == Brightness.dark;

  /// The original near-black canvas, low-contrast borders, blue accent.
  static const dark = AgPalette(
    brightness: Brightness.dark,
    canvas: Color(0xFF0B0C0E),
    sidebar: Color(0xFF0F1013),
    surface: Color(0xFF15161A),
    surfaceHi: Color(0xFF1B1D22),
    border: Color(0xFF24262C),
    borderHi: Color(0xFF31343C),
    text: Color(0xFFE8E9EC),
    textDim: Color(0xFF9A9FA8),
    textFaint: Color(0xFF808690),
    accent: Color(0xFF5B8CFF),
    accentSoft: Color(0x335B8CFF),
    violet: Color(0xFF9D7BFF),
    green: Color(0xFF3ECF8E),
    red: Color(0xFFF2555A),
    amber: Color(0xFFE8B14C),
    accentGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF6EA8FF), Color(0xFF9D7BFF)],
    ),
  );

  /// Paper-white surfaces with the same accents darkened for contrast on
  /// white. Text pairs are AA at body sizes: text 16.9:1, dim 6.9:1,
  /// faint 4.6:1 against [surface].
  static const light = AgPalette(
    brightness: Brightness.light,
    canvas: Color(0xFFF6F7F9),
    sidebar: Color(0xFFEFF1F4),
    surface: Color(0xFFFFFFFF),
    surfaceHi: Color(0xFFF1F3F6),
    border: Color(0xFFDBDFE6),
    borderHi: Color(0xFFC3C9D4),
    text: Color(0xFF1B1D22),
    textDim: Color(0xFF4E5561),
    textFaint: Color(0xFF666D7A),
    accent: Color(0xFF2F6BE0),
    accentSoft: Color(0x1F2F6BE0),
    violet: Color(0xFF6D4BD8),
    green: Color(0xFF1B7F4B),
    red: Color(0xFFC62D33),
    amber: Color(0xFF8A5A00),
    accentGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF4C8DF6), Color(0xFF7B5BE0)],
    ),
  );

  /// Raises the contrast of text and outlines without changing the hue.
  AgPalette contrast({bool strong = false}) {
    if (!strong) return this;
    return AgPalette(
      brightness: brightness,
      canvas: canvas,
      sidebar: sidebar,
      surface: surface,
      surfaceHi: surfaceHi,
      border: borderHi,
      borderHi: textFaint,
      text: text,
      textDim: text,
      textFaint: textDim,
      accent: accent,
      accentSoft: accentSoft,
      violet: violet,
      green: green,
      red: red,
      amber: amber,
      accentGradient: accentGradient,
    );
  }

  static AgPalette of({required bool dark, bool strong = false}) =>
      (dark ? AgPalette.dark : AgPalette.light).contrast(strong: strong);
}

/// Global palette used by the widget tree. The app sets it before building
/// [MaterialApp]; a single-window desktop app is the only consumer, which is
/// the same assumption as UX-10's documented single-window decision. Tests
/// that build a widget in isolation get [AgPalette.dark], the shipped look.
class AgColors {
  static AgPalette _palette = AgPalette.dark;

  static AgPalette get palette => _palette;

  /// Selects the palette for the next build. Callers must rebuild the subtree
  /// afterwards; [AntigravityApp] does so when the setting changes.
  static void use(AgPalette palette) => _palette = palette;

  static Color get canvas => _palette.canvas;
  static Color get sidebar => _palette.sidebar;
  static Color get surface => _palette.surface;
  static Color get surfaceHi => _palette.surfaceHi;
  static Color get border => _palette.border;
  static Color get borderHi => _palette.borderHi;
  static Color get text => _palette.text;
  static Color get textDim => _palette.textDim;
  static Color get textFaint => _palette.textFaint;
  static Color get accent => _palette.accent;
  static Color get accentSoft => _palette.accentSoft;
  static Color get violet => _palette.violet;
  static Color get green => _palette.green;
  static Color get red => _palette.red;
  static Color get amber => _palette.amber;
  static LinearGradient get accentGradient => _palette.accentGradient;
}

/// Applies the app's display preferences to the platform MediaQuery: text
/// scale plus reduced motion (either our own setting or the OS preference).
MediaQueryData applyDisplayPreferences(
  MediaQueryData media, {
  required double textScale,
  required bool reduceMotion,
}) {
  return media.copyWith(
    textScaler: TextScaler.linear(textScale.clamp(0.7, 2.0)),
    disableAnimations: reduceMotion || media.disableAnimations,
  );
}

/// Which palette a `system`/`light`/`dark` setting selects for a given
/// desktop brightness. Unknown values behave like `system`.
bool resolveDark(String mode, Brightness platform) {
  final normalized = mode.trim().toLowerCase();
  if (normalized == 'light') return false;
  if (normalized == 'dark') return true;
  return platform == Brightness.dark;
}

ThemeData buildTheme([AgPalette? palette]) {
  final p = palette ?? AgColors.palette;
  final base = p.isDark
      ? ThemeData.dark(useMaterial3: true)
      : ThemeData.light(useMaterial3: true);
  return base.copyWith(
    brightness: p.brightness,
    scaffoldBackgroundColor: p.canvas,
    canvasColor: p.canvas,
    colorScheme: base.colorScheme.copyWith(
      brightness: p.brightness,
      primary: p.accent,
      secondary: p.violet,
      surface: p.surface,
      onSurface: p.text,
      error: p.red,
    ),
    dividerColor: p.border,
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: p.surfaceHi,
        borderRadius: const BorderRadius.all(Radius.circular(6)),
        border: Border.fromBorderSide(BorderSide(color: p.border)),
      ),
      textStyle: TextStyle(color: p.text, fontSize: 12),
      waitDuration: const Duration(milliseconds: 350),
    ),
    textTheme: base.textTheme.apply(bodyColor: p.text, displayColor: p.text),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: p.surface,
      border: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: p.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: p.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        borderSide: BorderSide(color: p.accent),
      ),
      hintStyle: TextStyle(color: p.textFaint, fontSize: 13),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll<double>(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.hovered)
            ? Color.alphaBlend(p.textFaint.withValues(alpha: 0.55), p.canvas)
            : Color.alphaBlend(p.borderHi.withValues(alpha: 0.8), p.canvas),
      ),
    ),
  );
}

TextStyle get kMono => TextStyle(
  fontFamily: 'JetBrains Mono',
  fontFamilyFallback: const ['Menlo', 'Consolas', 'monospace'],
  fontSize: 12.5,
  height: 1.55,
  color: AgColors.textDim,
);

TextStyle dim([double size = 12, FontWeight weight = FontWeight.w400]) =>
    TextStyle(color: AgColors.textDim, fontSize: size, fontWeight: weight);

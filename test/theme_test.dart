import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/core/theme.dart';
import 'package:antigravity_flutter/features/hub/hub_settings.dart';
import 'package:antigravity_flutter/features/hub/hub_ui.dart';
import 'package:antigravity_flutter/features/hub/syntax.dart';

/// WCAG relative luminance and contrast ratio, so the palette audit is a
/// measurement rather than an opinion.
double _luminance(Color c) {
  double channel(double v) => v <= 0.03928
      ? v / 12.92
      : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) +
      0.7152 * channel(c.g) +
      0.0722 * channel(c.b);
}

double _ratio(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  tearDown(() {
    AgColors.use(AgPalette.dark);
    HubColors.use(HubPalette.dark);
    hubFontFamily = 'Liberation Sans';
    SyntaxColors.use(dark: true);
  });

  group('palette contrast', () {
    test('body, dim and faint text reach AA on every surface', () {
      final palettes = [
        AgPalette.dark,
        AgPalette.light,
        AgPalette.dark.contrast(strong: true),
        AgPalette.light.contrast(strong: true),
      ];
      for (final p in palettes) {
        for (final background in [p.canvas, p.surface, p.surfaceHi]) {
          expect(
            _ratio(p.text, background),
            greaterThanOrEqualTo(7),
            reason: 'text on $background in ${p.brightness}',
          );
          expect(
            _ratio(p.textDim, background),
            greaterThanOrEqualTo(4.5),
            reason: 'textDim on $background in ${p.brightness}',
          );
          expect(
            _ratio(p.textFaint, background),
            greaterThanOrEqualTo(4.5),
            reason: 'textFaint on $background in ${p.brightness}',
          );
        }
      }
    });

    test('the hub palette reaches AA on canvas, chrome and card', () {
      for (final p in [
        HubPalette.dark,
        HubPalette.light,
        HubPalette.dark.contrast(strong: true),
        HubPalette.light.contrast(strong: true),
      ]) {
        for (final background in [p.canvas, p.chrome, p.card, p.menu]) {
          expect(
            _ratio(p.text, background),
            greaterThanOrEqualTo(7),
            reason: 'text on $background in ${p.brightness}',
          );
          expect(
            _ratio(p.textBody, background),
            greaterThanOrEqualTo(4.5),
            reason: 'textBody on $background in ${p.brightness}',
          );
          expect(
            _ratio(p.textDim, background),
            greaterThanOrEqualTo(4.5),
            reason: 'textDim on $background in ${p.brightness}',
          );
          expect(
            _ratio(p.textFaint, background),
            greaterThanOrEqualTo(4.5),
            reason: 'textFaint on $background in ${p.brightness}',
          );
        }
        expect(
          _ratio(p.accent, p.canvas),
          greaterThanOrEqualTo(3),
          reason: 'accent is visible in ${p.brightness}',
        );
      }
    });

    test('status colors stay distinguishable from the background', () {
      for (final p in [AgPalette.dark, AgPalette.light]) {
        for (final color in [p.green, p.red, p.amber]) {
          expect(
            _ratio(color, p.surface),
            greaterThanOrEqualTo(4.5),
            reason: '$color on ${p.surface}',
          );
        }
      }
      for (final p in [HubPalette.dark, HubPalette.light]) {
        for (final color in [p.green, p.red, p.amber]) {
          expect(
            _ratio(color, p.canvas),
            greaterThanOrEqualTo(4.5),
            reason: '$color on ${p.canvas}',
          );
        }
      }
    });

    test('strong contrast raises the faint and border tokens', () {
      for (final p in [AgPalette.dark, AgPalette.light]) {
        final strong = p.contrast(strong: true);
        expect(strong.textDim, p.text);
        expect(strong.textFaint, p.textDim);
        expect(strong.border, p.borderHi);
        expect(
          _ratio(strong.textFaint, strong.canvas),
          greaterThan(_ratio(p.textFaint, p.canvas)),
        );
      }
      for (final p in [HubPalette.dark, HubPalette.light]) {
        final strong = p.contrast(strong: true);
        expect(strong.textFaint, p.textDim);
        expect(strong.border, p.borderHi);
      }
      // A non-strong request returns the palette itself.
      expect(AgPalette.light.contrast(), same(AgPalette.light));
    });
  });

  group('theme selection', () {
    test('system follows the platform and explicit modes win', () {
      expect(resolveDark('system', Brightness.dark), isTrue);
      expect(resolveDark('system', Brightness.light), isFalse);
      expect(resolveDark('light', Brightness.dark), isFalse);
      expect(resolveDark('dark', Brightness.light), isTrue);
      expect(resolveDark('nonsense', Brightness.light), isFalse);
      expect(resolveDark('  LIGHT ', Brightness.dark), isFalse);
    });

    test('buildTheme carries the palette into Material', () {
      final light = buildTheme(AgPalette.light);
      expect(light.brightness, Brightness.light);
      expect(light.scaffoldBackgroundColor, AgPalette.light.canvas);
      expect(
        light.inputDecorationTheme.fillColor,
        AgPalette.light.surface,
      );
      expect(light.colorScheme.primary, AgPalette.light.accent);
      final dark = buildTheme(AgPalette.dark);
      expect(dark.brightness, Brightness.dark);
      expect(dark.scaffoldBackgroundColor, AgPalette.dark.canvas);
    });

    test('AgColors and HubColors resolve through the active palette', () {
      AgColors.use(AgPalette.light);
      HubColors.use(HubPalette.light);
      expect(AgColors.canvas, AgPalette.light.canvas);
      expect(HubColors.card, HubPalette.light.card);
      expect(hubText(13).color, HubPalette.light.text);
      expect(kMono.color, AgPalette.light.textDim);
      AgColors.use(AgPalette.dark);
      HubColors.use(HubPalette.dark);
      expect(AgColors.canvas, AgPalette.dark.canvas);
    });
  });

  group('appearance settings', () {
    test('persist and clamp through the app state', () async {
      final dir = Directory.systemTemp.createTempSync('agy-theme-');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final storage = Storage(directory: dir, enforcePermissions: false);
      final state =
          AppState(SettingsStore(storage), ConversationStore(storage));
      addTearDown(state.dispose);
      await state.init();

      expect(state.settings.themeMode, 'dark');
      expect(state.settings.uiContrast, 'default');
      expect(state.settings.uiFont, 'System');
      expect(state.settings.uiFontSize, 13);

      state.setThemeMode('Light');
      state.setUiContrast('Strong');
      state.setUiFont('Inter');
      state.setUiFontSize(99);
      expect(state.settings.themeMode, 'light');
      expect(state.settings.uiContrast, 'strong');
      expect(state.settings.uiFont, 'Inter');
      expect(state.settings.uiFontSize, 20);

      state.setUiFontSize(1);
      state.setThemeMode('sepia');
      expect(state.settings.uiFontSize, 11);
      expect(state.settings.themeMode, 'light',
          reason: 'an unknown mode is ignored, not stored');
      state.setUiFont('  ');
      expect(state.settings.uiFont, 'System');
    });

    test('json keeps the fields and defaults old files to dark', () {
      final settings = AppSettings(
        themeMode: 'light',
        uiContrast: 'strong',
        uiFont: 'Roboto',
        uiFontSize: 15,
      );
      final copy = AppSettings.fromJson(settings.toJson());
      expect(copy.themeMode, 'light');
      expect(copy.uiContrast, 'strong');
      expect(copy.uiFont, 'Roboto');
      expect(copy.uiFontSize, 15);

      final legacy = AppSettings.fromJson(const {});
      expect(legacy.themeMode, 'dark');
      expect(legacy.uiContrast, 'default');
      expect(legacy.uiFont, 'System');
      expect(legacy.uiFontSize, 13);
    });
  });

  testWidgets('the Appearance tab changes the real settings', (tester) async {
    final dir = Directory.systemTemp.createTempSync('agy-theme-ui-');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    addTearDown(state.dispose);
    await tester.runAsync(state.init);

    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HubSettingsModal(state: state, onClose: () {}, initialTab: 2),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Theme'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.light_mode_outlined));
    await tester.pump();
    expect(state.settings.themeMode, 'light');

    await tester.tap(find.byIcon(Icons.brightness_auto_outlined));
    await tester.pump();
    expect(state.settings.themeMode, 'system');

    expect(find.text('Strong'), findsOneWidget);
    await tester.tap(find.text('Strong'));
    await tester.pump();
    expect(state.settings.uiContrast, 'strong');

    // The token card reflects the live palette (`HubColors` is still dark here
    // because no app-level palette switch happened).
    expect(find.text('Theme tokens'), findsOneWidget);
    expect(find.text('#070708'), findsOneWidget);
    expect(find.text('#2F71E3'), findsOneWidget);

    // Debounced settings writes and SnackBars have pending timers.
    await tester.pump(const Duration(seconds: 5));
  });
}

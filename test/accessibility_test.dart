import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/theme.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_settings.dart';
import 'package:antigravity_flutter/features/hub/hub_shell.dart';
import 'package:antigravity_flutter/main.dart';

/// UX-04 accessibility audit: semantics labels exist on the primary controls
/// and keyboard Tab traversal can move focus through a settings surface.
void main() {
  late Directory dir;
  late AppState state;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-a11y-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    state = AppState(SettingsStore(storage), ConversationStore(storage));
  });

  tearDown(() {
    state.dispose();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('primary controls expose semantics labels and button roles', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.runAsync(state.init);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          notifier: state,
          child: HubShell(state: state),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.bySemanticsLabel(RegExp('Message to agent')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('Model: ')), findsWidgets);
    expect(find.bySemanticsLabel('Add context'), findsWidgets);

    final composerField = tester.getSemantics(find.byType(TextField).last);
    expect(composerField.label, contains('Message to agent'));

    final addContext = tester.getSemantics(
      find.bySemanticsLabel('Add context').first,
    );
    expect(addContext.label, contains('Add context'));
    expect(addContext.flagsCollection.isButton, isTrue);
    handle.dispose();

    await tester.pump(const Duration(seconds: 5));
  });

  test('reduce motion setting drives MediaQuery disableAnimations', () {
    const media = MediaQueryData(textScaler: TextScaler.noScaling);
    final reduced = applyDisplayPreferences(
      media,
      textScale: 1.25,
      reduceMotion: true,
    );
    expect(reduced.disableAnimations, isTrue);
    expect(reduced.textScaler.scale(10), closeTo(12.5, 0.01));
    final normal = applyDisplayPreferences(
      media,
      textScale: 1.0,
      reduceMotion: false,
    );
    expect(normal.disableAnimations, isFalse);
    // The OS preference is preserved even when the app toggle is off.
    final os = applyDisplayPreferences(
      const MediaQueryData(disableAnimations: true),
      textScale: 1.0,
      reduceMotion: false,
    );
    expect(os.disableAnimations, isTrue);
    expect(
      AppSettings.fromJson(
        AppSettings(reduceMotion: true).toJson(),
      ).reduceMotion,
      isTrue,
    );
    expect(AppSettings.fromJson(const {}).reduceMotion, isFalse);
  });

  testWidgets('the model chip is keyboard focusable and activates with Enter', (
    tester,
  ) async {
    await tester.runAsync(state.init);
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          notifier: state,
          child: HubShell(state: state),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final chip = find.byKey(const ValueKey('hub-model-chip'));
    expect(chip, findsOneWidget);
    final detector = tester.widget<FocusableActionDetector>(chip);
    detector.focusNode!.requestFocus();
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, detector.focusNode);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(find.text('GPT-4o mini'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('keyboard Tab traversal moves focus through settings', (
    tester,
  ) async {
    await tester.runAsync(state.init);
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HubSettingsModal(state: state, onClose: () {}, initialTab: 0),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byType(TextField).first);
    await tester.pump();

    final seen = <FocusNode?>{};
    seen.add(FocusManager.instance.primaryFocus);
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      seen.add(FocusManager.instance.primaryFocus);
    }
    expect(
      seen.length,
      greaterThan(1),
      reason: 'Tab should move focus between controls',
    );
    expect(FocusManager.instance.primaryFocus, isNotNull);

    // Shift+Tab moves backwards instead of trapping focus on one control.
    final before = FocusManager.instance.primaryFocus;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus, isNot(same(before)));
    await tester.pump(const Duration(seconds: 5));
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/shortcuts.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/core/theme.dart';
import 'package:antigravity_flutter/features/hub/hub_ui.dart';
import 'package:antigravity_flutter/features/hub/hub_settings.dart';
import 'package:antigravity_flutter/features/hub/hub_shell.dart';
import 'package:antigravity_flutter/main.dart';

AppState _state(Directory dir) {
  final storage = Storage(directory: dir, enforcePermissions: false);
  return AppState(SettingsStore(storage), ConversationStore(storage));
}

void main() {
  tearDown(() {
    AgColors.use(AgPalette.dark);
    HubColors.use(HubPalette.dark);
  });

  group('bindings', () {
    test('parse and print a canonical combination', () {
      final binding = ShortcutBinding.parse('Ctrl+Shift+P');
      expect(binding, isNotNull);
      expect(binding!.key, LogicalKeyboardKey.keyP);
      expect(binding.control, isTrue);
      expect(binding.shift, isTrue);
      expect(binding.label, 'Ctrl+Shift+P');
      expect(binding.activator.trigger, LogicalKeyboardKey.keyP);
      expect(binding.activator.control, isTrue);

      // Modifier order does not matter; the identity is the same.
      expect(
        ShortcutBinding.parse('Shift+Ctrl+P')!.canonical,
        binding.canonical,
      );
      expect(ShortcutBinding.parse('Shift+Ctrl+P')!.label, 'Ctrl+Shift+P');
    });

    test('parse punctuation, digits, arrows and function keys', () {
      expect(ShortcutBinding.parse('Ctrl+,')!.key, LogicalKeyboardKey.comma);
      expect(
        ShortcutBinding.parse('Ctrl+Shift+/')!.key,
        LogicalKeyboardKey.slash,
      );
      expect(ShortcutBinding.parse('Ctrl+1')!.key, LogicalKeyboardKey.digit1);
      expect(ShortcutBinding.parse('Alt+Up')!.key, LogicalKeyboardKey.arrowUp);
      expect(ShortcutBinding.parse('Alt+Up')!.label, 'Alt+Up');
      expect(ShortcutBinding.parse('F5')!.key, LogicalKeyboardKey.f5);
      expect(ShortcutBinding.parse('Cmd+K')!.meta, isTrue);
      expect(
        ShortcutBinding.parse('Ctrl+`')!.key,
        LogicalKeyboardKey.backquote,
      );
    });

    test('rejects nonsense instead of guessing', () {
      expect(ShortcutBinding.parse(''), isNull);
      expect(ShortcutBinding.parse('Ctrl+'), isNull);
      expect(ShortcutBinding.parse('Hyper+K'), isNull);
      expect(ShortcutBinding.parse('Ctrl+Banana'), isNull);
    });
  });

  group('registry', () {
    test('ids are unique and every default parses', () {
      final ids = {for (final action in kShortcutActions) action.id};
      expect(ids.length, kShortcutActions.length);
      for (final action in kShortcutActions) {
        final binding = ShortcutBinding.parse(action.defaultBinding);
        expect(binding, isNotNull, reason: action.id);
        expect(
          binding!.label,
          action.defaultBinding,
          reason: '${action.id} default is canonical',
        );
        expect(action.label, isNotEmpty);
        expect(action.section, isNotEmpty);
      }
    });

    test('shipped defaults are conflict free', () {
      expect(const ShortcutMap().conflicts(), isEmpty);
    });

    test('the table covers the keys the hub actually dispatches', () {
      final ids = {for (final action in kShortcutActions) action.id};
      expect(
        ids,
        containsAll([
          'command_palette',
          'file_search',
          'new_conversation',
          'prev_conversation',
          'next_conversation',
          'settings',
          'shortcuts',
          'stop_generation',
          'toggle_sidebar',
          'toggle_panel',
        ]),
      );
    });

    test('assign, reset and count overrides', () {
      const map = ShortcutMap();
      expect(
        map.bindingFor(kShortcutActions.first),
        kShortcutActions.first.defaultBinding,
      );
      expect(map.isCustomized('toggle_sidebar'), isFalse);

      final custom = map.assign('toggle_sidebar', 'Ctrl+Shift+9');
      expect(
        custom.bindingFor(shortcutAction('toggle_sidebar')!),
        'Ctrl+Shift+9',
      );
      expect(custom.isCustomized('toggle_sidebar'), isTrue);
      expect(custom.customizedCount, 1);
      expect(custom.parsedFor(shortcutAction('toggle_sidebar')!), isNotNull);

      // Assigning the default drops the override so future default changes
      // still reach the user.
      final back = custom.assign('toggle_sidebar', 'Ctrl+B');
      expect(back.isCustomized('toggle_sidebar'), isFalse);
      expect(back.customizedCount, 0);

      final reset = const ShortcutMap()
          .assign('settings', 'Ctrl+Alt+S')
          .reset('settings');
      expect(reset.customizedCount, 0);
      expect(custom.resetAll().customizedCount, 0);
      expect(map.assign('nope', 'Ctrl+X'), same(map));
    });
  });

  group('validation', () {
    const map = ShortcutMap();

    test('requires a modifier for printable keys', () {
      final problem = validateShortcut('toggle_sidebar', 'B', map);
      expect(problem, contains('needs Ctrl, Alt or Cmd'));
      expect(validateShortcut('toggle_sidebar', 'F5', map), isNull);
      expect(validateShortcut('toggle_sidebar', 'Ctrl+Alt+Up', map), isNull);
    });

    test('rejects escape, unparsable text and conflicts', () {
      expect(validateShortcut('toggle_sidebar', 'Esc', map), contains('Esc'));
      expect(
        validateShortcut('toggle_sidebar', 'not a key', map),
        contains('not a key combination'),
      );
      final conflict = validateShortcut('toggle_sidebar', 'Ctrl+Alt+B', map);
      expect(conflict, contains('Toggle Side Panel'));
      // A conflict is still detected when the modifiers are reordered.
      expect(
        validateShortcut('toggle_sidebar', 'Alt+Ctrl+B', map),
        contains('Toggle Side Panel'),
      );
    });

    test('conflict detection is order independent across overrides', () {
      final custom = map.assign('settings', 'Ctrl+J');
      expect(custom.conflicts(), isEmpty);
      final holder = custom.holderOf(
        'new_conversation',
        ShortcutBinding.parse('Ctrl+J')!,
      );
      expect(holder?.id, 'settings');
    });
  });

  group('persistence', () {
    test(
      'shortcut overrides survive json and legacy files default to none',
      () {
        final settings = AppSettings(
          shortcutOverrides: {'settings': 'Ctrl+Alt+S'},
        );
        final copy = AppSettings.fromJson(settings.toJson());
        expect(copy.shortcutOverrides, {'settings': 'Ctrl+Alt+S'});
        expect(AppSettings.fromJson(const {}).shortcutOverrides, isEmpty);
      },
    );

    test('ShortcutMap ignores unknown action ids in stored json', () {
      final map = ShortcutMap.fromJson({
        'settings': 'Ctrl+Alt+S',
        'gone': 'Ctrl+9',
      });
      expect(map.overrides, {'settings': 'Ctrl+Alt+S'});
    });

    test('the app state persists a remap and survives a reload', () async {
      final dir = Directory.systemTemp.createTempSync('agy-shortcuts-');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      var state = _state(dir);
      await state.init();
      expect(state.settings.shortcutOverrides, isEmpty);

      expect(
        state.setShortcut('toggle_sidebar', 'Ctrl+Alt+B'),
        contains('Toggle Side Panel'),
      );
      expect(
        state.settings.shortcutOverrides,
        isEmpty,
        reason: 'a refused binding is not stored',
      );

      expect(state.setShortcut('toggle_sidebar', 'Ctrl+Shift+9'), isNull);
      expect(
        state.settings.shortcutOverrides['toggle_sidebar'],
        'Ctrl+Shift+9',
      );
      // The settings write is debounced; let it reach disk before the next
      // state loads the same directory.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      state.dispose();

      state = _state(dir);
      await state.init();
      expect(
        state.settings.shortcutOverrides['toggle_sidebar'],
        'Ctrl+Shift+9',
      );
      state.resetShortcut('toggle_sidebar');
      expect(state.settings.shortcutOverrides, isEmpty);

      state.setShortcut('settings', 'Ctrl+Alt+S');
      state.setShortcut('toggle_panel', 'Ctrl+Alt+P');
      expect(state.settings.shortcutOverrides.length, 2);
      state.resetAllShortcuts();
      expect(state.settings.shortcutOverrides, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      state.dispose();
    });
  });

  group('settings ui', () {
    testWidgets('records a binding, refuses a conflict and resets', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('agy-shortcuts-ui-');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final state = _state(dir);
      addTearDown(state.dispose);
      await tester.runAsync(state.init);
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HubSettingsModal(
              state: state,
              onClose: () {},
              initialTab: HubSettingsModal.tabIndex('Shortcuts'),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Toggle Sidebar'), findsOneWidget);
      expect(find.text('Fixed'), findsOneWidget);
      expect(
        find.byTooltip('Reset to Ctrl+B'),
        findsNothing,
        reason: 'the shipped binding is not customized',
      );

      final recorder = find.byTooltip(
        'Record a new shortcut for Toggle Sidebar',
      );
      await tester.ensureVisible(recorder);
      await tester.pump();
      await tester.tap(recorder);
      await tester.pumpAndSettle();
      expect(find.text('Record shortcut'), findsOneWidget);

      // Ctrl+Alt+B is the side panel toggle, so it is refused.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyB);
      await tester.pump();
      expect(
        find.textContaining('already used by Toggle Side Panel'),
        findsOneWidget,
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyB);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();

      // Ctrl+Shift+9 is free and saves.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.digit9);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.digit9);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(find.text('Ctrl+Shift+9'), findsWidgets);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(
        state.settings.shortcutOverrides['toggle_sidebar'],
        'Ctrl+Shift+9',
      );
      expect(find.text('Reset all (1)'), findsOneWidget);
      expect(find.byTooltip('Reset to Ctrl+B'), findsOneWidget);

      // The recorder's reset returns the action to its shipped key.
      await tester.ensureVisible(recorder);
      await tester.pump();
      await tester.tap(recorder);
      await tester.pumpAndSettle();
      expect(find.text('Record shortcut'), findsOneWidget);
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      expect(state.settings.shortcutOverrides, isEmpty);
      expect(find.byTooltip('Reset to Ctrl+B'), findsNothing);
      expect(find.text('Reset all (1)'), findsNothing);

      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('hub dispatch', () {
    testWidgets('a remapped key toggles the sidebar end to end', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('agy-shortcuts-hub-');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final state = _state(dir);
      addTearDown(state.dispose);
      await tester.runAsync(state.init);
      tester.view.physicalSize = const Size(1400, 900);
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
      expect(find.text('New Conversation'), findsOneWidget);

      // Focus something inside the shell so key events bubble through the
      // CallbackShortcuts ancestor, exactly like typing in the composer.
      await tester.tap(find.byType(TextField).first);
      await tester.pump();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyB);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyB);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(find.text('New Conversation'), findsNothing);
      expect(find.byTooltip('Show sidebar'), findsOneWidget);

      await tester.tap(find.byTooltip('Show sidebar'));
      await tester.pump();
      expect(find.text('New Conversation'), findsOneWidget);

      // Remapping the action is reflected by the dispatcher.
      expect(state.setShortcut('toggle_sidebar', 'Ctrl+Shift+9'), isNull);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyB);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyB);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(
        find.text('New Conversation'),
        findsOneWidget,
        reason: 'Ctrl+B is no longer bound',
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.digit9);
      await tester.pump();
      await tester.sendKeyUpEvent(LogicalKeyboardKey.digit9);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(find.text('New Conversation'), findsNothing);

      await tester.pump(const Duration(seconds: 5));
    });
  });
}

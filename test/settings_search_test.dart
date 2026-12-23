import 'dart:io';

import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_settings.dart';
import 'package:antigravity_flutter/features/hub/hub_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Settings search must find rows on other tabs and jump there; reset must put
/// a section back to shipped defaults without touching unrelated settings.
void main() {
  late Directory dir;
  late AppState state;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-settings-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    state = AppState(SettingsStore(storage), ConversationStore(storage));
  });

  tearDown(() {
    state.dispose();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> mount(WidgetTester tester, {int tab = 0}) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HubSettingsModal(state: state, onClose: () {}, initialTab: tab),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a query lists matching settings from every tab', (tester) async {
    await tester.runAsync(state.init);
    await mount(tester);

    await tester.enterText(find.byType(TextField).first, 'token budget');
    await tester.pump();

    expect(find.text('Session token budget'), findsOneWidget);
    expect(find.text('Session cost budget'), findsOneWidget);
    expect(find.text('Per-turn token budget'), findsOneWidget);
    // The General tab's own rows are replaced by the result list.
    expect(find.text('Security preset'), findsNothing);
  });

  testWidgets('tapping a result opens its tab and clears the query', (
    tester,
  ) async {
    await tester.runAsync(state.init);
    await mount(tester);

    await tester.enterText(find.byType(TextField).first, 'chromium');
    await tester.pump();
    expect(find.text('Chromium executable'), findsOneWidget);

    await tester.tap(find.text('Chromium executable'));
    await tester.pump();

    // Browser page is active and the search pane is gone.
    expect(find.text('Chromium executable'), findsOneWidget);
    expect(find.textContaining('settings in'), findsNothing);
    // The title of the browser tab is now visible.
    expect(find.text('Browser'), findsWidgets);
  });

  testWidgets('the editor format toggle is searchable and settable', (
    tester,
  ) async {
    await tester.runAsync(state.init);
    await mount(tester);

    await tester.enterText(find.byType(TextField).first, 'format on save');
    await tester.pump();
    expect(find.text('Format on save'), findsOneWidget);

    // The result is a jump entry; tapping it opens Application with the real
    // toggle row.
    await tester.tap(find.text('Format on save'));
    await tester.pump();

    final toggle = find.descendant(
      of: find.ancestor(
        of: find.text('Format on save'),
        matching: find.byType(HubSettingRow),
      ),
      matching: find.byType(HubSwitch),
    );
    expect(toggle, findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();
    expect(state.settings.formatOnSave, isFalse);
    // Flush the settings write debounce.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('network egress rules are searchable and editable', (
    tester,
  ) async {
    await tester.runAsync(state.init);
    await mount(tester);

    await tester.enterText(find.byType(TextField).first, 'block network');
    await tester.pump();
    expect(find.text('Block network by default'), findsOneWidget);
    await tester.tap(find.text('Block network by default'));
    await tester.pump();

    final toggle = find.descendant(
      of: find.ancestor(
        of: find.text('Block network by default'),
        matching: find.byType(HubSettingRow),
      ),
      matching: find.byType(HubSwitch),
    );
    expect(toggle, findsOneWidget);
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await tester.pump();
    expect(state.settings.egressBlockByDefault, isTrue);
    // The host and tool rows are on the same page.
    expect(find.text('Allowed hosts'), findsOneWidget);
    expect(find.text('Network-capable tools'), findsOneWidget);
    expect(find.text('Proxy'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('an unmatched query says so instead of showing every row', (
    tester,
  ) async {
    await tester.runAsync(state.init);
    await mount(tester);

    await tester.enterText(find.byType(TextField).first, 'zzzz-no-such');
    await tester.pump();
    expect(find.textContaining('No setting matches'), findsOneWidget);
  });

  testWidgets('reset section restores defaults on the tab only', (
    tester,
  ) async {
    await tester.runAsync(state.init);
    state.setAutoApprove(true);
    state.setNotificationsEnabled(false);

    await mount(tester);
    await tester.tap(find.text('Reset section'));
    await tester.pump();
    // Flush the settings write debounce and the snack-bar timer.
    await tester.pump(const Duration(seconds: 5));

    expect(state.settings.autoApproveTools, isTrue);
    expect(state.settings.checkpointsEnabled, isTrue);
    // Unrelated sections are untouched.
    expect(state.settings.notificationsEnabled, isFalse);
    expect(find.textContaining('reset to defaults'), findsOneWidget);
  });

  test('every search entry names a real label in the settings source', () {
    final source = File(
      'lib/features/hub/hub_settings.dart',
    ).readAsStringSync();
    for (final entry in HubSettingsModal.settingsSearchIndex) {
      expect(
        source.contains("'${entry.$2}'") ||
            source.contains('"${entry.$2}"') ||
            source.contains(entry.$2),
        isTrue,
        reason: 'Search entry "${entry.$2}" no longer appears in the page',
      );
    }
  });

  testWidgets('a tab without resettable state has no reset action', (
    tester,
  ) async {
    await tester.runAsync(state.init);
    await mount(tester, tab: HubSettingsModal.tabIndex('Shortcuts'));
    expect(find.text('Reset section'), findsNothing);
  });
}

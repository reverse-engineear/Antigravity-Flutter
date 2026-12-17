import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/search/search_panel.dart';

void main() {
  late Directory dir;
  late AppState state;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-search-ui-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    state = AppState(SettingsStore(storage), ConversationStore(storage));
  });

  tearDown(() {
    state.dispose();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> mount(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: SizedBox())),
    );
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SearchPanel(state: state))),
    );
    await tester.pump();
  }

  testWidgets('replace is disabled until a search selects results',
      (tester) async {
    await tester.runAsync(state.init);
    await mount(tester);
    expect(find.text('Replace 0'), findsNothing);
    // The replace row is hidden until the R toggle is pressed.
    await tester.tap(find.byTooltip('Show replace'));
    await tester.pump();
    expect(find.text('Replace 0'), findsOneWidget);
  });

  testWidgets('ignore rules are edited in a dialog and persisted',
      (tester) async {
    await tester.runAsync(state.init);
    await mount(tester);

    await tester.tap(find.byTooltip('Ignore rules'));
    await tester.pump();
    expect(find.text('Ignore rules'), findsWidgets);

    await tester.enterText(
      find.byType(TextField).last,
      'generated\n*.g.dart\ndocs/archive/*',
    );
    await tester.tap(find.text('Save rules'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(state.settings.searchIgnoreRules,
        'generated\n*.g.dart\ndocs/archive/*');
    expect(state.searchIgnoreList, hasLength(3));
    // The dialog closed.
    expect(find.text('Save rules'), findsNothing);
  });

  testWidgets('the panel shows the built-in skip hint before searching',
      (tester) async {
    await tester.runAsync(state.init);
    await mount(tester);
    expect(find.textContaining('node_modules'), findsOneWidget);
  });
}

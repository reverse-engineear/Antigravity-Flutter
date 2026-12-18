import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_state.dart';
import 'package:antigravity_flutter/features/search/search_panel.dart';
import 'package:antigravity_flutter/features/terminal/terminal_panel.dart';

/// UX-08: every panel has an empty, loading and failed state. These cover the
/// shared state widget plus the panels whose states used to be a lone sentence:
/// the terminal and workspace search.
void main() {
  int taps = 0;

  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  group('state view', () {
    testWidgets('shows the icon, title, explanation and one action', (
      tester,
    ) async {
      taps = 0;
      await tester.pumpWidget(
        wrap(
          HubStateView(
            icon: Icons.folder_open,
            title: 'This folder is empty',
            message: 'Files the agent creates appear here.',
            actionLabel: 'Try again',
            onAction: () => taps++,
          ),
        ),
      );
      expect(find.text('This folder is empty'), findsOneWidget);
      expect(find.text('Files the agent creates appear here.'), findsOneWidget);
      expect(find.byIcon(Icons.folder_open), findsOneWidget);
      await tester.tap(find.text('Try again'));
      expect(taps, 1);
    });

    testWidgets('loading swaps the icon for a spinner', (tester) async {
      await tester.pumpWidget(
        wrap(
          const HubStateView.loading(
            title: 'Reading the workspace…',
            message: 'Git status is refreshed when this panel opens.',
          ),
        ),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byIcon(Icons.hourglass_empty), findsNothing);
      expect(find.text('Reading the workspace…'), findsOneWidget);
    });

    testWidgets('error tone keeps the same structure', (tester) async {
      await tester.pumpWidget(
        wrap(
          const HubStateView(
            icon: Icons.folder_off_outlined,
            title: 'Cannot read this folder',
            message: 'Check the permissions, then try again.',
            error: true,
          ),
        ),
      );
      expect(find.text('Cannot read this folder'), findsOneWidget);
      expect(find.byIcon(Icons.folder_off_outlined), findsOneWidget);
    });
  });

  group('terminal states', () {
    late Directory dir;
    late AppState state;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('agy-panel-');
      final storage = Storage(directory: dir, enforcePermissions: false);
      state = AppState(SettingsStore(storage), ConversationStore(storage));
    });

    tearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    testWidgets('no session points at opening one', (tester) async {
      await tester.pumpWidget(wrap(TerminalPanel(state: state)));
      expect(find.text('No terminal session'), findsOneWidget);
      expect(find.text('New terminal'), findsOneWidget);
      expect(find.textContaining('bypasses the agent sandbox'), findsOneWidget);
    });

    testWidgets('an open session with no output explains what happens next', (
      tester,
    ) async {
      state.terminalTabs.add(TerminalTab(id: 't1', title: 'shell'));
      await tester.pumpWidget(wrap(TerminalPanel(state: state)));
      expect(find.text('No output yet'), findsOneWidget);
      expect(find.textContaining('never sent to the agent'), findsOneWidget);
      expect(find.text('No terminal session'), findsNothing);
    });
  });

  group('search states', () {
    testWidgets('the initial state names the query contract', (tester) async {
      final dir = Directory.systemTemp.createTempSync('agy-search-');
      final storage = Storage(directory: dir, enforcePermissions: false);
      final state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
      );
      addTearDown(() {
        state.dispose();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      await tester.pumpWidget(wrap(SearchPanel(state: state)));
      expect(find.text('Search this workspace'), findsOneWidget);
      expect(
        find.textContaining('Directories such as .git, build'),
        findsOneWidget,
      );
    });

    testWidgets('a query with no match says so and suggests a next step', (
      tester,
    ) async {
      final dir = Directory.systemTemp.createTempSync('agy-search-');
      File('${dir.path}/a.txt').writeAsStringSync('hello world');
      final storage = Storage(directory: dir, enforcePermissions: false);
      final state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
      );
      addTearDown(() {
        state.dispose();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      // Only the search root matters here; setting the path directly avoids a
      // git refresh (and its process timeout) in a widget test.
      state.settings.workspacePath = dir.path;

      await tester.pumpWidget(wrap(SearchPanel(state: state)));
      await tester.enterText(find.byType(TextField).first, 'absent-query');
      await tester.runAsync(() async {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      // The panel debounces the query and scans on a worker; pump between real
      // waits until the empty state appears instead of assuming one fixed delay
      // is enough under load.
      for (var i = 0; i < 30; i++) {
        await tester.pump();
        if (find.text('No matches').evaluate().isNotEmpty) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      }

      expect(find.text('No matches'), findsOneWidget);
      expect(find.textContaining('Nothing here matches'), findsOneWidget);
      expect(find.textContaining('widen the include filter'), findsOneWidget);
    });
  });
}

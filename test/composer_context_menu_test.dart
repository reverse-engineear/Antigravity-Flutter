import 'dart:io';

import 'package:antigravity_flutter/core/services/native_dialog.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_home.dart';
import 'package:antigravity_flutter/features/hub/hub_ui.dart';
import 'package:antigravity_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('plus menu items open their dialogs and insert mentions', (
      tester,) async {
    final dir = Directory.systemTemp.createTempSync('agy-context-menu-');
    File('${dir.path}/note.txt').writeAsStringSync('hello context');
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await tester.runAsync(state.init);
    state.updateWorkspace(dir.path);
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          notifier: state,
          child: Scaffold(body: HubHome(state: state, conversationMode: true)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byTooltip('Add context'));
    await tester.pumpAndSettle();
    expect(find.text('Files'), findsOneWidget);
    expect(find.text('Folder'), findsOneWidget);
    expect(find.text('Mentions'), findsOneWidget);
    expect(
      DefaultTextStyle
          .of(tester.element(find.text('Files')))
          .style
          .decoration,
      isNot(TextDecoration.underline),
    );

    NativeDialog.pickFileOverride =
        ({
      required String title,
      String? initialDirectory,
      String? confirmLabel,
    }) async => '${dir.path}/note.txt';
    addTearDown(() => NativeDialog.pickFileOverride = null);
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('note'), findsOneWidget);
    expect(find.text('TXT'), findsOneWidget);

    NativeDialog.pickFolderOverride =
        ({
      required String title,
      String? initialDirectory,
      String? confirmLabel,
    }) async => dir.path;
    addTearDown(() => NativeDialog.pickFolderOverride = null);
    final composer = find.descendant(
      of: find.byType(HubComposer),
      matching: find.byType(EditableText),
    );
    await tester.tap(find.byTooltip('Add context'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Folder'));
    await tester.pumpAndSettle();
    final folderName = dir.path
        .replaceAll('\\', '/')
        .split('/')
        .last;
    expect(
      tester
          .widget<EditableText>(composer)
          .controller
          .text,
      '@$folderName ',
    );

    await tester.enterText(composer, '');
    await tester.pump();
    await tester.tap(find.byTooltip('Add context'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mentions'));
    await tester.pumpAndSettle();
    expect(tester
        .widget<EditableText>(composer)
        .controller
        .text, '@');
    expect(find.byType(HubMenu), findsOneWidget);
    expect(tester
        .getSize(find.byType(HubMenu))
        .width, lessThanOrEqualTo(380));
    await tester.tapAt(const Offset(40, 40));
    await tester.pumpAndSettle();
    expect(find.byType(HubMenu), findsNothing);
    expect(tester
        .widget<EditableText>(composer)
        .controller
        .text, '@');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Open folder in the project menu uses the native folder picker', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('agy-open-folder-');
    final picked = Directory('${dir.path}/picked')..createSync();
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await tester.runAsync(state.init);

    String? pickerTitle;
    NativeDialog.pickFolderOverride =
        ({
          required String title,
          String? initialDirectory,
          String? confirmLabel,
        }) async {
          pickerTitle = title;
          return picked.path;
        };
    addTearDown(() => NativeDialog.pickFolderOverride = null);

    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          notifier: state,
          child: Scaffold(body: HubHome(state: state, conversationMode: true)),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('This Computer'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Open folder'));
    await tester.pumpAndSettle();

    expect(pickerTitle, 'Open folder');
    expect(state.projects.any((p) => p.path == picked.path), isTrue);
    await tester.pump(const Duration(seconds: 5));
  });
}

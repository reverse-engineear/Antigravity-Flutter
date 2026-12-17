import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/editor/editor_pane.dart';

/// Smoke coverage for the editor pane: it compiles, builds, and shows the
/// no-workspace state. The recovery service and the stash round trip are
/// covered in `editor_recovery_test.dart`; a full widget-level restore needs
/// real file I/O, which `testWidgets` cannot await without wrapping every step
/// in `runAsync`, so the disk read stays in the service/app-state layer.
void main() {
  testWidgets('the editor renders its empty state without a workspace',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('agy-editor-ui-');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    addTearDown(state.dispose);

    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: EditorPane(state: state))),
    );
    await tester.pump();

    expect(find.byType(EditorPane), findsOneWidget);
    expect(find.textContaining('No workspace'), findsWidgets);
    expect(find.byType(TextField), findsNothing);
  });
}

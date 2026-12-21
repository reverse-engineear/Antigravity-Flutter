import 'dart:io';

import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_home.dart';
import 'package:antigravity_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('tapping outside the composer closes the model menu', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('agy-model-menu-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await tester.runAsync(state.init);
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

    await tester.tap(find.byKey(const ValueKey('hub-model-chip')));
    await tester.pumpAndSettle();
    expect(find.text('GPT-4o mini'), findsOneWidget);

    // Far above the composer, outside its Stack bounds.
    await tester.tapAt(const Offset(600, 80));
    await tester.pumpAndSettle();
    expect(find.text('GPT-4o mini'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });
}

import 'dart:io';

import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late AppState state;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-models-page-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    state = AppState(SettingsStore(storage), ConversationStore(storage));
  });

  tearDown(() {
    state.dispose();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('models page sections expand and collapse', (tester) async {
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
            initialTab: HubSettingsModal.tabIndex('Models'),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Model Quota'), findsOneWidget);
    expect(find.text('Budget'), findsNothing);
    expect(find.text('Session token budget'), findsNothing);
    expect(find.text('Available Models'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('model-section-budgets')));
    await tester.pumpAndSettle();
    expect(find.text('Session token budget'), findsOneWidget);
    expect(find.text('Session cost budget'), findsOneWidget);
    expect(find.text('Per-turn token budget'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('model-section-budgets')));
    await tester.pumpAndSettle();
    expect(find.text('Session token budget'), findsNothing);

    await tester.pump(const Duration(seconds: 5));
  });
}

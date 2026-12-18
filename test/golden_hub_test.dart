import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_shell.dart';
import 'package:antigravity_flutter/main.dart';

AppState _state(Directory dir) {
  final storage = Storage(directory: dir, enforcePermissions: false);
  return AppState(SettingsStore(storage), ConversationStore(storage));
}

/// Golden snapshots of the hub shell at the two documented review sizes.
/// Update with: flutter test --update-goldens test/golden_hub_test.dart
void main() {
  Future<void> snap(WidgetTester tester, Size size, String name) async {
    final dir = Directory.systemTemp.createTempSync('agy-golden-');
    final state = _state(dir);
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await tester.runAsync(state.init);
    tester.view.physicalSize = size;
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
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    await expectLater(
      find.byType(HubShell),
      matchesGoldenFile('goldens/$name'),
    );
    await tester.pump(const Duration(seconds: 5));
  }

  testWidgets('hub golden at 1440x900', (tester) async {
    await snap(tester, const Size(1440, 900), 'hub_1440x900.png');
  });

  testWidgets('hub golden at 1280x800', (tester) async {
    await snap(tester, const Size(1280, 800), 'hub_1280x800.png');
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/main.dart';

void main() {
  testWidgets('AntigravityApp smoke test', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    // The app reads its engine from a Riverpod provider, so the test mounts it
    // under a scope like main() does. Storage falls back to memory when the
    // path_provider plugin is absent in the test binary.
    await tester.pumpWidget(const ProviderScope(child: AntigravityApp()));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(AntigravityApp), findsOneWidget);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/main.dart';

void main() {
  testWidgets('AntigravityApp smoke test', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const AntigravityApp());
    expect(find.byType(AntigravityApp), findsOneWidget);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/state/providers.dart';
import 'package:antigravity_flutter/core/theme.dart';
import 'package:antigravity_flutter/features/hub/hub_ui.dart';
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
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the theme setting repaints the whole tree', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(() {
      AgColors.use(AgPalette.dark);
      HubColors.use(HubPalette.dark);
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AntigravityApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    final state = container.read(appStateProvider);
    expect(AgColors.palette.isDark, isTrue,
        reason: 'dark is the shipped default');

    state.setThemeMode('light');
    await tester.pump();
    expect(AgColors.palette.isDark, isFalse);
    expect(HubColors.palette.isDark, isFalse);
    expect(buildTheme().brightness, Brightness.light);

    state.setThemeMode('dark');
    await tester.pump();
    expect(AgColors.palette.isDark, isTrue);
    expect(HubColors.palette.isDark, isTrue);
    await tester.pump(const Duration(seconds: 1));
  });
}

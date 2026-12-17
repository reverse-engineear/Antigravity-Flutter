import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/commands.dart';
import 'package:antigravity_flutter/features/help/help_dialog.dart';

void main() {
  Future<void> open(WidgetTester tester, {int tab = 0}) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showHelpDialog(context, initialTab: tab),
                child: const Text('open help'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open help'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('commands and their hints come from the real spec list',
      (tester) async {
    await open(tester);
    expect(find.text('Help'), findsWidgets);
    expect(find.text('/new'), findsOneWidget);
    expect(find.text(kSlashCommands.first.hint), findsOneWidget);
    // The list scrolls; the last command must be reachable, not dropped.
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pump();
    expect(find.text('/${kSlashCommands.last.name}'), findsOneWidget);
  });

  testWidgets('the tools tab lists tools and filters them', (tester) async {
    await open(tester, tab: 1);
    expect(find.text('run_command'), findsOneWidget);
    expect(find.textContaining('Run a shell command'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'write');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('write_file'), findsOneWidget);
    expect(find.text('run_command'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzz-no-such-tool');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('No tool matches'), findsOneWidget);
  });

  testWidgets('the permissions tab explains modes, the sandbox and redaction',
      (tester) async {
    await open(tester, tab: 2);
    expect(find.textContaining('Plan mode'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pump();
    expect(find.textContaining('bwrap'), findsOneWidget);
    expect(find.textContaining('redacted'), findsOneWidget);
    expect(find.textContaining('Terminal tabs'), findsOneWidget);
  });

  test('the help content is generated from the same specs the loop sends', () {
    // Guards against a tool being added without the possibility of appearing
    // in Help: the dialog iterates kToolSpecs, and every entry has a name.
    expect(kToolSpecs, isNotEmpty);
    expect(kToolSpecs.every((tool) => tool.name.trim().isNotEmpty), isTrue);
    expect(kSlashCommands.any((command) => command.name == 'help'), isTrue);
  });
}

import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/output_links.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_home.dart';
import 'package:antigravity_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('assistant turn shows OpenCode-style changed files summary', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('agy-changes-');
    Directory('${dir.path}/lib').createSync();
    File('${dir.path}/lib/main.dart').writeAsStringSync('void main() {}\n');
    File('${dir.path}/lib/other.dart').writeAsStringSync('new line\nextra\n');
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

    final now = DateTime.now();
    final conversation = Conversation(
      id: 'c1',
      title: 'Build app',
      createdAt: now,
      updatedAt: now,
      workspace: dir.path,
      modelLabel: state.selectedModel.label,
      messages: [
        ChatMessage(id: 'u1', role: ChatRole.user, text: 'build it'),
        ChatMessage(
          id: 'a1',
          role: ChatRole.assistant,
          durationMs: 1200,
          toolCalls: [
            ToolCallRecord(
              id: 't1',
              name: 'write_file',
              args: {'path': 'lib/main.dart'},
              status: ToolStatus.done,
              diff:
                  '--- a/lib/main.dart\n'
                  '+++ b/lib/main.dart\n'
                  '@@ -1,1 +1,2 @@\n'
                  '- \n'
                  '+void main() {}\n'
                  '+final x = 1;\n',
            ),
            ToolCallRecord(
              id: 't2',
              name: 'edit_file',
              args: {'path': 'lib/other.dart'},
              status: ToolStatus.done,
              diff:
                  '--- a/lib/other.dart\n'
                  '+++ b/lib/other.dart\n'
                  '@@ -1,1 +1,2 @@\n'
                  '-old line\n'
                  '+new line\n'
                  '+extra\n',
            ),
          ],
        ),
        ChatMessage(
          id: 'a2',
          role: ChatRole.assistant,
          text: 'Created the app entry point.',
        ),
      ],
    );
    state.conversations.add(conversation);
    state.current = conversation;

    String? opened;
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          notifier: state,
          child: Scaffold(
            body: HubHome(
              state: state,
              conversationMode: true,
              onOpenFile: (path) => opened = path,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      find.textContaining('2 Changed files', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('+2'), findsNWidgets(2));
    expect(find.text('-1'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('changed-file-lib/main.dart')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('changed-file-lib/other.dart')),
      findsOneWidget,
    );
    expect(find.byTooltip('Show changes'), findsNWidgets(2));

    await tester.tap(find.byKey(const ValueKey('changed-file-lib/main.dart')));
    await tester.pump();
    expect(opened, OutputLinks.resolvePath('lib/main.dart', dir.path));
    await tester.pump(const Duration(seconds: 1));
  });
}

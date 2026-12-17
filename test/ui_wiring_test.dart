import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/run_store.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_home.dart';

/// Widget-level wiring for the two safety surfaces: the approval bar and the
/// crash-recovery bar. The policy itself is tested at the execution layer; this
/// file proves the buttons a user actually clicks are connected to it.
void main() {
  late Directory dir;
  late AppState state;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-ui-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    state = AppState(SettingsStore(storage), ConversationStore(storage));
  });

  tearDown(() {
    state.dispose();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: state,
            builder: (context, _) => HubHome(
              state: state,
              conversationMode: false,
              onOpenSettings: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the approval bar names the tool and Approve resolves true',
      (tester) async {
    state.current = Conversation(
      id: 'c1',
      title: 't',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      workspace: '',
      modelLabel: 'test',
      messages: [
        ChatMessage(
          id: 'm1',
          role: ChatRole.assistant,
          toolCalls: [
            ToolCallRecord(
              id: 'call_1',
              name: 'run_command',
              args: const {'CommandLine': 'rm -rf /'},
            ),
          ],
        ),
      ],
    );
    final decision = Completer<bool>();
    state.pendingApproval = PendingApproval('call_1', decision);
    await pumpHome(tester);

    expect(find.text('run_command is waiting for approval.'), findsOneWidget);

    await tester.tap(find.text('Approve'));
    await tester.pump();

    expect(await decision.future, isTrue);
    expect(state.pendingApproval, isNull);
    expect(find.textContaining('waiting for approval'), findsNothing);
  });

  testWidgets('Deny resolves the pending approval to false', (tester) async {
    final decision = Completer<bool>();
    state.pendingApproval = PendingApproval('call_2', decision);
    await pumpHome(tester);

    await tester.tap(find.text('Deny'));
    await tester.pump();

    expect(await decision.future, isFalse);
    expect(state.pendingApproval, isNull);
  });

  testWidgets('the recovery bar shows the interrupted summary and can discard',
      (tester) async {
    final run = RunSnapshot(
      id: 'run_1',
      conversationId: 'c1',
      workspace: '',
      modelLabel: 'test',
      lastUserText: 'migrate the database',
      messageIndex: 2,
      startedAt: DateTime(2026, 12, 17, 14, 0),
      status: 'interrupted',
      step: 3,
      stage: 'run_command',
      tools: [
        RunToolRecord(id: 'call_1', name: 'run_command', status: 'interrupted'),
      ],
    );
    state.runStore.runs.add(run);
    state.interruptedRun = run;

    await pumpHome(tester);

    expect(find.text('An agent run was interrupted'), findsOneWidget);
    expect(find.textContaining('the app was closed mid-run'), findsOneWidget);

    await tester.tap(find.text('Discard'));
    await tester.pump();

    expect(state.interruptedRun, isNull);
    expect(state.runStore.runs.where((r) => r.id == run.id), isEmpty);
    expect(find.text('An agent run was interrupted'), findsNothing);
  });

  testWidgets('no recovery or approval bar appears when nothing is pending',
      (tester) async {
    await pumpHome(tester);
    expect(find.text('An agent run was interrupted'), findsNothing);
    expect(find.textContaining('waiting for approval'), findsNothing);
  });
}

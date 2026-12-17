import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';

/// A scripted provider drives the real agent loop: approvals, malformed-call
/// repair and journal transitions, with no network and no destructive command
/// actually executed.
class ScriptedClient implements LlmClient {
  final List<List<LlmEvent>> turns;
  int calls = 0;

  ScriptedClient(this.turns);

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    final index = calls < turns.length ? calls : turns.length - 1;
    calls++;
    for (final event in turns[index]) {
      yield event;
    }
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => const [];
}

Future<void> waitFor(bool Function() condition,
    {Duration timeout = const Duration(seconds: 5)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('condition not met within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late Directory dir;
  late Storage storage;
  late AppState state;

  Future<void> setUpState(List<List<LlmEvent>> turns) async {
    dir = Directory.systemTemp.createTempSync('agy-loop-');
    storage = Storage(directory: dir, enforcePermissions: false);
    final scripted = ScriptedClient(turns);
    state = AppState(
      SettingsStore(storage),
      ConversationStore(storage),
      clientOverride: () => scripted,
    );
    await state.init();
    state.settings
      ..workspacePath = dir.path
      ..autoApproveTools = false
      ..requireApprovalForDangerous = true
      ..resumeInterruptedRuns = false;
    state.sandboxMode = SandboxMode.off;
  }

  tearDown(() {
    state.dispose();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('a text reply completes and finishes the journal', () async {
    await setUpState([
      [const LlmText('All done.'), const LlmDone('stop')],
    ]);

    await state.send('say hello');

    final assistant = state.current!.messages.last;
    expect(assistant.role, ChatRole.assistant);
    expect(assistant.text, 'All done.');
    expect(state.runStatus, 'Ready');
    expect(state.runStore.runs.single.status, 'completed');
  });

  test('a denied destructive command is not executed', () async {
    await setUpState([
      [
        const LlmToolCall('call_1', 'run_command', {'CommandLine': 'rm -rf /'}),
        const LlmDone('tool_calls'),
      ],
      [const LlmText('Stopped as requested.'), const LlmDone('stop')],
    ]);

    final running = state.send('delete everything');
    await waitFor(() => state.pendingApproval != null);
    expect(state.pendingApproval!.toolId, 'call_1');
    state.resolveApproval(false);
    await running;

    final toolMessage = state.current!.messages
        .firstWhere((message) => message.role == ChatRole.tool);
    expect(toolMessage.text, contains('denied'));
    final call = state.current!.messages
        .expand((message) => message.toolCalls)
        .firstWhere((call) => call.id == 'call_1');
    expect(call.status, ToolStatus.denied);
    expect(state.current!.messages.last.text, 'Stopped as requested.');
  });

  test('an approved harmless command runs and reports output', () async {
    await setUpState([
      [
        const LlmToolCall('call_1', 'run_command', {'CommandLine': 'echo hi'}),
        const LlmDone('tool_calls'),
      ],
      [const LlmText('Ran it.'), const LlmDone('stop')],
    ]);

    final running = state.send('echo hi');
    await waitFor(() => state.pendingApproval != null);
    state.resolveApproval(true);
    await running;

    final toolMessage = state.current!.messages
        .firstWhere((message) => message.role == ChatRole.tool);
    expect(toolMessage.text, contains('hi'));
    expect(toolMessage.text, isNot(contains('denied')));
  });

  test('a malformed call is refused and the model gets a repair turn',
      () async {
    await setUpState([
      [
        const LlmToolCall('call_1', 'run_command', {}),
        const LlmDone('tool_calls'),
      ],
      [const LlmText('Retried with arguments.'), const LlmDone('stop')],
    ]);

    await state.send('run something');

    final toolMessage = state.current!.messages
        .firstWhere((message) => message.role == ChatRole.tool);
    expect(toolMessage.text, contains('Missing required argument'));
    expect(toolMessage.text, contains('CommandLine'));
    expect(
      state.current!.messages.any((m) => m.text == 'Retried with arguments.'),
      isTrue,
    );
  });

  test('three malformed turns stop the run instead of looping', () async {
    await setUpState([
      [
        const LlmToolCall('call_1', 'run_command', {}),
        const LlmDone('tool_calls'),
      ],
      [
        const LlmToolCall('call_2', 'run_command', {}),
        const LlmDone('tool_calls'),
      ],
      [
        const LlmToolCall('call_3', 'run_command', {}),
        const LlmDone('tool_calls'),
      ],
    ]);

    await state.send('run something');

    expect(state.runStatus, 'Error');
    expect(
      state.current!.messages.where((m) => m.role == ChatRole.tool).length,
      3,
    );
    expect(
      state.current!.messages.any((m) => m.text.contains('three attempts')),
      isTrue,
    );
    expect(state.runStore.runs.single.status, 'failed');
  });

  test('a run left running becomes an interrupted offer, not an auto-resume',
      () async {
    await setUpState([
      [const LlmText('Done.'), const LlmDone('stop')],
    ]);
    final stale = state.runStore.begin(
      conversationId: 'gone',
      workspace: dir.path,
      modelLabel: 'x',
      lastUserText: 'old',
      messageIndex: 0,
    );
    await state.runStore.finish(stale, status: 'running');
    await state.runStore.save();
    state.settings.resumeInterruptedRuns = true;
    await state.settingsStore.save();
    state.dispose();

    state = AppState(
      SettingsStore(storage),
      ConversationStore(storage),
      clientOverride: () => ScriptedClient([
        [const LlmText('unused'), const LlmDone('stop')],
      ]),
    );
    await state.init();

    expect(state.interruptedRun, isNotNull);
    expect(state.interruptedRun!.id, stale.id);
    expect(state.interruptedRun!.status, 'interrupted');
    // No model turn started: recovery is a user action.
    expect(state.streaming, isFalse);
    expect(state.current!.messages, isEmpty);
  });
}

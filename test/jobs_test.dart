import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/jobs.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/run_store.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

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

Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('condition not met within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  test('a run creates a job and reports completion in the inbox', () async {
    final dir = Directory.systemTemp.createTempSync('agy-jobs-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    final scripted = ScriptedClient([
      [
        const LlmToolCall('c1', 'run_command', {'CommandLine': 'echo hi'}),
        const LlmDone('tool_calls'),
      ],
      [const LlmText('All done.'), const LlmDone('stop')],
    ]);
    final state = AppState(
      SettingsStore(storage),
      ConversationStore(storage),
      clientOverride: () => scripted,
    );
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await state.init();
    state.settings
      ..workspacePath = dir.path
      ..autoApproveTools = true
      ..requireApprovalForDangerous = false
      ..resumeInterruptedRuns = false
      ..selfCheckOnFinish = false;
    state.sandboxMode = SandboxMode.off;

    await state.send('run something');

    expect(state.jobs, hasLength(1));
    final job = state.jobs.single;
    expect(job.status, 'completed');
    expect(job.steps, greaterThanOrEqualTo(1));
    expect(job.lastTool, 'run_command');
    expect(job.finishedAt, isNotNull);
    final notes = state.hub.inbox.items.where((i) => i.kind == 'run');
    expect(notes, hasLength(1));
    expect(notes.single.title, contains('Run finished'));
    expect(notes.single.body, contains('last tool run_command'));
  });

  test('a run keeps going while another conversation is open', () async {
    final dir = Directory.systemTemp.createTempSync('agy-jobs-bg-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    final scripted = ScriptedClient([
      [
        const LlmToolCall('c1', 'run_command', {'CommandLine': 'echo hi'}),
        const LlmDone('tool_calls'),
      ],
      [const LlmText('Finished in background.'), const LlmDone('stop')],
    ]);
    final state = AppState(
      SettingsStore(storage),
      ConversationStore(storage),
      clientOverride: () => scripted,
    );
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await state.init();
    state.settings
      ..workspacePath = dir.path
      ..autoApproveTools = false
      ..requireApprovalForDangerous = true
      ..resumeInterruptedRuns = false
      ..selfCheckOnFinish = false;
    state.sandboxMode = SandboxMode.off;

    final first = state.current!;
    state.newConversation();
    final second = state.current!;
    state.selectConversation(first.id);

    final running = state.send('long task');
    await waitFor(() => state.pendingApproval != null);
    state.selectConversation(second.id);
    expect(state.current!.id, second.id);
    state.resolveApproval(true);
    await running;

    expect(state.current!.id, second.id);
    final job = state.jobs.first;
    expect(job.conversationId, first.id);
    expect(job.status, 'completed');
    expect(
      state.hub.inbox.items.where((i) => i.kind == 'run' && i.source == job.id),
      hasLength(1),
    );

    state.selectConversation(first.id);
    expect(state.current!.messages.last.text, 'Finished in background.');
  });

  test(
    'jobs persist and an interrupted journal marks the job interrupted',
    () async {
      final dir = Directory.systemTemp.createTempSync('agy-jobs-persist-');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final storage = Storage(directory: dir, enforcePermissions: false);
      final store = RunStore(storage);
      final run = store.begin(
        conversationId: 'conv-1',
        workspace: dir.path,
        modelLabel: 'Model',
        lastUserText: 'work',
        messageIndex: 1,
      );
      await store.save();
      await storage.writeJson('jobs.json', {
        'jobs': [
          BackgroundJob(
            id: run.id,
            conversationId: 'conv-1',
            title: 'Persisted run',
            startedAt: DateTime.utc(2026, 12, 19),
          ).toJson(),
        ],
      });
      final state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
      );
      addTearDown(state.dispose);
      await state.init();
      expect(state.jobs, hasLength(1));
      expect(state.jobs.single.status, 'interrupted');
      expect(state.jobs.single.title, 'Persisted run');
      final saved =
          jsonDecode(File('${dir.path}/jobs.json').readAsStringSync())
              as Map<String, dynamic>;
      expect((saved['jobs'] as List).single['status'], 'interrupted');
    },
  );
}

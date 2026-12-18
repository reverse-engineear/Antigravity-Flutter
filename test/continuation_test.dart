import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/continuation.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';

class ScriptedClient implements LlmClient {
  final List<List<LlmEvent>> turns;
  int calls = 0;
  final List<List<ChatMessage>> histories = [];

  ScriptedClient(this.turns);

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    histories.add(List<ChatMessage>.from(history));
    final index = calls < turns.length ? calls : turns.length - 1;
    calls++;
    for (final event in turns[index]) {
      yield event;
    }
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => const [];
}

Conversation _convo({
  required String id,
  required String workspace,
  required String title,
  required DateTime updated,
  List<ChatMessage>? messages,
  List<TaskItem>? tasks,
}) {
  return Conversation(
    id: id,
    title: title,
    createdAt: updated,
    updatedAt: updated,
    workspace: workspace,
    modelLabel: 'model',
    messages: messages,
    tasks: tasks,
  );
}

ChatMessage _msg(ChatRole role, String text) =>
    ChatMessage(id: '${role.name}-${text.hashCode}', role: role, text: text);

void main() {
  group('continuation digest', () {
    test('picks the latest workspace conversation with real user work', () {
      final now = DateTime.utc(2026, 12, 18);
      final conversations = [
        _convo(
          id: 'other',
          workspace: '/other',
          title: 'Other project',
          updated: now,
          messages: [_msg(ChatRole.user, 'hi')],
        ),
        _convo(
          id: 'empty',
          workspace: '/work',
          title: 'Empty',
          updated: now.add(const Duration(minutes: 5)),
        ),
        _convo(
          id: 'old',
          workspace: '/work/',
          title: 'Old work',
          updated: now.subtract(const Duration(days: 2)),
          messages: [_msg(ChatRole.user, 'old request')],
        ),
        _convo(
          id: 'latest',
          workspace: '/work',
          title: 'Fix bug',
          updated: now.subtract(const Duration(hours: 1)),
          messages: [_msg(ChatRole.user, 'fix bug')],
        ),
      ];
      final picked = findContinuationSource(conversations, '/work');
      expect(picked?.id, 'latest');
      expect(findContinuationSource(conversations, '/nowhere'), isNull);
    });

    test('prompt contains open tasks and clips long messages', () {
      final now = DateTime.utc(2026, 12, 18);
      final source = _convo(
        id: 'c1',
        workspace: '/work',
        title: 'Ship release',
        updated: now,
        messages: [
          _msg(ChatRole.user, 'Start ${'x' * 900}'),
          _msg(ChatRole.assistant, 'I did the first part.'),
          ChatMessage(
            id: 'tool',
            role: ChatRole.tool,
            text: 'tool output that should not be copied',
          ),
          _msg(ChatRole.user, 'Now update docs'),
        ],
        tasks: [
          TaskItem(
            id: 't1',
            title: 'Write docs',
            status: TaskStatus.inProgress,
          ),
          TaskItem(id: 't2', title: 'Tag release', status: TaskStatus.pending),
          TaskItem(id: 't3', title: 'Done item', status: TaskStatus.completed),
        ],
      );
      final prompt = buildContinuationPrompt(source, maxMessages: 4);
      expect(prompt, contains('Ship release'));
      expect(prompt, contains('[-] Write docs'));
      expect(prompt, contains('[ ] Tag release'));
      expect(prompt, isNot(contains('Done item')));
      expect(prompt, contains('Assistant: I did the first part.'));
      expect(prompt, contains('User: Now update docs'));
      expect(prompt, isNot(contains('tool output')));
      expect(prompt, contains('…'));
    });
  });

  group('AppState continuation', () {
    late Directory dir;
    late Storage storage;
    late ScriptedClient scripted;
    late AppState state;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('agy-continue-');
      storage = Storage(directory: dir, enforcePermissions: false);
      scripted = ScriptedClient([
        [const LlmText('I wrote part one.'), const LlmDone('stop')],
        [const LlmText('Continued and finished.'), const LlmDone('stop')],
      ]);
      state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
        clientOverride: () => scripted,
      );
      await state.init();
      state.settings
        ..workspacePath = dir.path
        ..autoApproveTools = true
        ..requireApprovalForDangerous = false
        ..resumeInterruptedRuns = false
        ..selfCheckOnFinish = false;
      state.sandboxMode = SandboxMode.off;
    });

    tearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('starts a new conversation seeded with the previous work', () async {
      await state.send('Build the parser');
      final previous = state.current!;
      previous.title = 'Parser work';
      previous.tasks.add(
        TaskItem(id: 't1', title: 'Add tests', status: TaskStatus.inProgress),
      );
      state.newConversation();
      expect(state.current!.messages, isEmpty);

      final error = await state.continuePreviousConversation();
      expect(error, isNull);
      final followUp = state.current!;
      expect(followUp.id, isNot(previous.id));
      expect(followUp.title, 'Continue: Parser work');
      expect(followUp.messages.first.role, ChatRole.user);
      expect(followUp.messages.first.text, contains('Parser work'));
      expect(followUp.messages.first.text, contains('Add tests'));
      expect(followUp.messages.first.text, contains('Build the parser'));
      expect(followUp.messages.last.text, 'Continued and finished.');
      expect(scripted.histories.last.first.text, contains('Add tests'));
      // Both conversations remain in the list.
      expect(state.conversations.length, greaterThanOrEqualTo(3));
    });

    test('reports when there is nothing to continue', () async {
      final error = await state.continuePreviousConversation();
      expect(error, isNotNull);
      expect(error, contains('No previous conversation'));
    });
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/gateway.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// A scripted provider: one list of events per model turn.
class ScriptedClient implements LlmClient {
  final List<List<LlmEvent>> turns;
  int calls = 0;
  final List<String> models = [];

  ScriptedClient(this.turns);

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    models.add(model.label);
    final index = calls < turns.length ? calls : turns.length - 1;
    calls++;
    for (final event in turns[index]) {
      yield event;
    }
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => const [];
}

/// AGT-09: per-task model roles and an ordered fallback chain.
void main() {
  group('settings', () {
    test('task models and the fallback chain round-trip through JSON', () {
      final settings = AppSettings(
        taskModels: const {
          'planner': 'GPT-4o mini',
          'summarizer': 'Gemini 3 Flash',
        },
        modelFallbackChain: const ['GPT-4o', 'Gemini 3 Flash'],
      );
      final encoded =
          jsonDecode(jsonEncode(settings.toJson())) as Map<String, dynamic>;
      final loaded = AppSettings.fromJson(encoded);
      expect(loaded.taskModels['planner'], 'GPT-4o mini');
      expect(loaded.taskModels['summarizer'], 'Gemini 3 Flash');
      expect(loaded.modelFallbackChain, ['GPT-4o', 'Gemini 3 Flash']);
    });

    test('an older settings file loads with empty routing', () {
      final loaded = AppSettings.fromJson(const {});
      expect(loaded.taskModels, isEmpty);
      expect(loaded.modelFallbackChain, isEmpty);
    });

    test('malformed routing entries are ignored', () {
      final loaded = AppSettings.fromJson(const {
        'taskModels': {'planner': 7, 'editor': 'GPT-4o mini'},
        'modelFallbackChain': ['GPT-4o', 4, ''],
      });
      expect(loaded.taskModels, {'editor': 'GPT-4o mini'});
      expect(loaded.modelFallbackChain, ['GPT-4o']);
    });
  });

  group('AppState routing', () {
    late Directory dir;
    late Storage storage;
    late AppState state;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('agy-routing-');
      storage = Storage(directory: dir, enforcePermissions: false);
      state = AppState(SettingsStore(storage), ConversationStore(storage));
      await state.init();
      state.settings
        ..workspacePath = dir.path
        ..resumeInterruptedRuns = false;
    });

    tearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('an unset or unknown role falls back to the selected model', () {
      expect(state.modelForRole('editor').label, state.selectedModel.label);
      state.setTaskModel('planner', 'GPT-4o mini');
      expect(state.modelForRole('planner').label, 'GPT-4o mini');
      // A deleted custom model must not break the pipeline.
      state.setTaskModel('planner', 'Model that was deleted');
      expect(state.modelForRole('planner').label, state.selectedModel.label);
      state.setTaskModel('planner', '');
      expect(state.settings.taskModels.containsKey('planner'), isFalse);
      // Unknown roles are not stored.
      state.setTaskModel('nonsense', 'GPT-4o');
      expect(state.settings.taskModels.containsKey('nonsense'), isFalse);
    });

    test('the chain dedupes, drops unknown labels and keeps the head', () {
      state.setModelFallbackChain([
        'GPT-4o mini',
        'not a real model',
        'GPT-4o mini',
        'Gemini 3 Flash',
      ]);
      expect(state.modelFallbackChain, ['GPT-4o mini', 'Gemini 3 Flash']);
      expect(state.settings.modelFallbackLabel, 'GPT-4o mini');
      expect(state.settings.modelFallbackChain, ['Gemini 3 Flash']);

      // A legacy single label is still the head of the chain.
      state.settings
        ..modelFallbackLabel = 'GPT-4o'
        ..modelFallbackChain = ['Gemini 3 Flash'];
      expect(state.modelFallbackChain, ['GPT-4o', 'Gemini 3 Flash']);
    });
  });

  group('agent loop', () {
    late Directory dir;
    late Storage storage;
    late AppState state;
    late ScriptedClient scripted;

    Future<void> start(List<List<LlmEvent>> turns) async {
      dir = Directory.systemTemp.createTempSync('agy-routing-loop-');
      storage = Storage(directory: dir, enforcePermissions: false);
      scripted = ScriptedClient(turns);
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
        ..selfCheckOnFinish = false
        ..allowModelFallback = true;
      // The run holds the policy resolved at init, so set it directly: one
      // attempt per model makes each scripted failure a fallback decision.
      state.gatewayPolicy = const GatewayPolicy(maxAttempts: 1);
      state.sandboxMode = SandboxMode.off;
    }

    tearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test(
      'the editor role selects the model before the first request',
      () async {
        await start([
          [const LlmText('Hello.'), const LlmDone()],
        ]);
        state.setTaskModel('editor', 'GPT-4o mini');
        await state.send('Say hello');
        expect(scripted.models.first, 'GPT-4o mini');
        expect(state.selectedModel.label, 'GPT-4o mini');
      },
    );

    test(
      'a retryable failure walks the whole fallback chain in order',
      () async {
        await start([
          [const LlmFailure('Provider error 503: overloaded')],
          [const LlmFailure('Provider error 503: overloaded')],
          [const LlmText('Recovered.'), const LlmDone()],
        ]);
        state.setModelFallbackChain(['GPT-4o mini', 'Gemini 3 Flash']);
        await state.send('Say hello');

        expect(scripted.models, [
          kFreeAiDefaultModelLabel,
          'GPT-4o mini',
          'Gemini 3 Flash',
        ]);
        expect(state.selectedModel.label, 'Gemini 3 Flash');
        expect(state.streaming, isFalse);
        final notices = state.current!.messages
            .where((m) => m.text.startsWith('[Fallback]'))
            .map((m) => m.text)
            .toList();
        expect(notices.length, 2);
        expect(notices.first, contains('GPT-4o mini'));
        expect(notices.last, contains('Gemini 3 Flash'));
      },
    );

    test('the chain stops when every model has been tried', () async {
      await start([
        [const LlmFailure('Provider error 503: overloaded')],
        [const LlmFailure('Provider error 503: overloaded')],
      ]);
      state.setModelFallbackChain(['GPT-4o mini']);
      await state.send('Say hello');

      expect(scripted.models, [kFreeAiDefaultModelLabel, 'GPT-4o mini']);
      expect(state.streaming, isFalse);
      final last = state.current!.messages.last;
      expect(last.isError, isTrue);
      expect(last.text, isNotEmpty);
    });
  });
}

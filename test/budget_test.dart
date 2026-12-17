import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/cost.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';

/// Budgets are a pre-flight control: the point of the test is that the model
/// request is *not* made, not that the stop message exists.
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

void main() {
  group('evaluateBudget', () {
    test('unlimited budgets never stop', () {
      expect(
        evaluateBudget(
          limits: const BudgetLimits(),
          sessionTokens: 9000000,
          sessionCost: 100,
          estimatedTurnTokens: 500000,
        ),
        isNull,
      );
    });

    test('a spent session token budget stops before the next call', () {
      final stop = evaluateBudget(
        limits: const BudgetLimits(sessionTokens: 1000),
        sessionTokens: 1000,
        sessionCost: 0,
        estimatedTurnTokens: 10,
      );
      expect(stop, isNotNull);
      expect(stop!.reason, contains('Session token budget'));
      expect(stop.hint, contains('Settings'));
    });

    test('a spent cost budget stops', () {
      final stop = evaluateBudget(
        limits: const BudgetLimits(sessionCost: 2.5),
        sessionTokens: 10,
        sessionCost: 2.51,
        estimatedTurnTokens: 10,
      );
      expect(stop, isNotNull);
      expect(stop!.reason, contains('cost budget'));
    });

    test('an oversized turn is refused before it is sent', () {
      final stop = evaluateBudget(
        limits: const BudgetLimits(turnTokens: 64000),
        sessionTokens: 0,
        sessionCost: 0,
        estimatedTurnTokens: 64001,
      );
      expect(stop, isNotNull);
      expect(stop!.reason, contains('per-turn budget'));
      expect(stop.hint, contains('Compact'));
    });

    test('a turn at the limit is allowed', () {
      expect(
        evaluateBudget(
          limits: const BudgetLimits(turnTokens: 64000),
          sessionTokens: 0,
          sessionCost: 0,
          estimatedTurnTokens: 64000,
        ),
        isNull,
      );
    });
  });

  group('costOf', () {
    test('prices input, output and cached tokens separately', () {
      // gpt-5 is 1.25 in / 10 out per million; cached defaults to 25% of input.
      final cost = costOf(
        modelId: 'gpt-5',
        input: 1000000,
        output: 1000000,
        cached: 0,
      );
      expect(cost, closeTo(11.25, 0.0001));
      final cachedCost = costOf(
        modelId: 'gpt-5',
        input: 0,
        output: 0,
        cached: 1000000,
      );
      expect(cachedCost, closeTo(0.3125, 0.0001));
    });

    test('an unknown model falls back to a conservative price', () {
      expect(
        costOf(modelId: 'mystery', input: 1000000, output: 0, cached: 0),
        closeTo(1, 0.0001),
      );
    });
  });

  group('agent loop budget gate', () {
    late Directory dir;
    late Storage storage;
    late AppState state;

    Future<void> setUpState(List<List<LlmEvent>> turns) async {
      dir = Directory.systemTemp.createTempSync('agy-budget-');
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
        ..autoApproveTools = true;
      state.sandboxMode = SandboxMode.off;
    }

    tearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('a per-turn budget stops before the first request', () async {
      await setUpState([
        [const LlmText('should never be sent'), const LlmDone('stop')],
      ]);
      state.settings.turnTokenBudget = 1;

      await state.send('a prompt that is far longer than one token');

      expect(state.runStatus, 'Budget reached');
      expect(
        state.current!.messages.last.text,
        contains('per-turn budget'),
      );
      expect(state.current!.messages.last.isError, isTrue);
      expect(state.sessionTokens, 0);
      expect(state.runStore.runs.single.status, 'failed');
    });

    test('a spent session budget stops immediately', () async {
      await setUpState([
        [const LlmText('unused'), const LlmDone('stop')],
      ]);
      state.settings.sessionTokenBudget = 100;
      state.sessionTokens = 100;

      await state.send('continue');

      expect(state.runStatus, 'Budget reached');
      expect(
        state.current!.messages.last.text,
        contains('Session token budget'),
      );
    });

    test('reported usage accumulates for the next turn', () async {
      await setUpState([
        [
          const LlmUsage(input: 120, output: 30, cached: 0),
          const LlmText('done'),
          const LlmDone('stop'),
        ],
      ]);

      await state.send('count this');

      expect(state.sessionTokens, 150);
      expect(state.sessionCost, greaterThan(0));
      expect(state.hub.usage.total, 150);
      expect(state.runStatus, 'Ready');
    });
  });
}

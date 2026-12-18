import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/cost.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/core/state/automation_hub.dart';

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
  group('daily usage buckets', () {
    test('recordUsage buckets per local day and per model', () {
      final hub = AutomationHub();
      final day1 = DateTime(2026, 12, 17, 10);
      final day2 = DateTime(2026, 12, 18, 9);
      hub.recordUsage('deepseek/a', input: 100, output: 50, at: day1);
      hub.recordUsage('gemini/b', input: 10, output: 5, at: day1);
      hub.recordUsage('deepseek/a', input: 200, output: 100, at: day2);

      expect(AutomationHub.usageDayKey(day1), '2026-12-17');
      expect(AutomationHub.usageDayKey(day2), '2026-12-18');
      expect(
        hub.usageByDay['2026-12-17']!.keys,
        containsAll(['deepseek/a', 'gemini/b']),
      );
      expect(hub.usageByDay['2026-12-17']!['deepseek/a']!.total, 150);
      expect(hub.usageByDay['2026-12-18']!['deepseek/a']!.total, 300);
      expect(hub.tokensOnDay('2026-12-17'), 165);
      expect(hub.tokensOnDay('2026-12-18'), 300);
      expect(hub.usage.total, 465);
    });

    test('daily buckets survive save and load', () async {
      final dir = Directory.systemTemp.createTempSync('agy-usage-');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final storage = Storage(directory: dir, enforcePermissions: false);
      final hub = AutomationHub();
      hub.recordUsage('m1', input: 10, output: 20, at: DateTime(2026, 12, 1));
      hub.recordUsage('m2', input: 5, output: 5, at: DateTime(2026, 12, 2));
      await hub.save(storage);

      final copy = AutomationHub();
      await copy.load(storage);
      expect(copy.usageByDay.keys, containsAll(['2026-12-01', '2026-12-02']));
      expect(copy.usageByDay['2026-12-01']!['m1']!.total, 30);
      expect(copy.usageByDay['2026-12-02']!['m2']!.total, 10);
      expect(copy.usageByModel['m1']!.total, 30);

      copy.resetUsage();
      expect(copy.usageByDay, isEmpty);
      expect(copy.usage.total, 0);
    });

    test('old days are pruned to the history cap', () {
      final hub = AutomationHub();
      for (var i = 0; i < AutomationHub.usageHistoryDays + 5; i++) {
        hub.recordUsage(
          'm',
          input: 1,
          output: 0,
          at: DateTime(2026, 1, 1).add(Duration(days: i)),
        );
      }
      expect(hub.usageByDay.length, AutomationHub.usageHistoryDays);
      expect(
        hub.usageByDay.containsKey(
          AutomationHub.usageDayKey(DateTime(2026, 1, 1)),
        ),
        isFalse,
      );
    });
  });

  group('budget alerts', () {
    test('no alerts below the threshold or when unlimited', () {
      expect(
        evaluateBudgetAlerts(
          limits: const BudgetLimits(sessionTokens: 1000),
          sessionTokens: 799,
          sessionCost: 0,
        ),
        isEmpty,
      );
      expect(
        evaluateBudgetAlerts(
          limits: const BudgetLimits(),
          sessionTokens: 999999,
          sessionCost: 999,
        ),
        isEmpty,
      );
    });

    test('80% warns and 100% reports reached for tokens and cost', () {
      final warn = evaluateBudgetAlerts(
        limits: const BudgetLimits(sessionTokens: 1000, sessionCost: 2.0),
        sessionTokens: 800,
        sessionCost: 1.6,
      );
      expect(warn, hasLength(2));
      expect(warn.every((alert) => alert.tier == 'warn'), isTrue);
      expect(warn.first.message, contains('80%'));
      expect(warn.last.message, contains('\$1.60'));

      final reached = evaluateBudgetAlerts(
        limits: const BudgetLimits(sessionTokens: 1000, sessionCost: 2.0),
        sessionTokens: 1200,
        sessionCost: 2.5,
      );
      expect(reached.every((alert) => alert.reached), isTrue);
      expect(reached.every((alert) => alert.tier == 'reached'), isTrue);
    });

    test('AppState leaves one inbox note per tier and kind', () async {
      final dir = Directory.systemTemp.createTempSync('agy-budget-');
      final storage = Storage(directory: dir, enforcePermissions: false);
      final scripted = ScriptedClient([
        [
          const LlmUsage(input: 400, output: 400),
          const LlmText('one'),
          const LlmDone('stop'),
        ],
        [
          const LlmUsage(input: 50, output: 50),
          const LlmText('two'),
          const LlmDone('stop'),
        ],
        [
          const LlmUsage(input: 100, output: 100),
          const LlmText('three'),
          const LlmDone('stop'),
        ],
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
        ..selfCheckOnFinish = false
        ..sessionTokenBudget = 1000;

      await state.send('first'); // 800 tokens -> 80% warning
      await state.send('second'); // 900 tokens -> still only the one warning
      await state.send('third'); // 1100 tokens -> reached

      final notes = state.hub.inbox.items
          .where((item) => item.kind == 'budget')
          .toList();
      expect(
        notes.map((n) => n.title).toList(),
        containsAll(['Budget warning', 'Budget reached']),
      );
      expect(notes.where((n) => n.title == 'Budget warning'), hasLength(1));
      expect(notes.where((n) => n.title == 'Budget reached'), hasLength(1));
      expect(
        notes.firstWhere((n) => n.title == 'Budget reached').body,
        allOf(contains('110%'), contains('1.0k')),
      );
    });
  });
}

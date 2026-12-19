import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/services/token_speed.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/token_speed_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class DelayedStreamClient implements LlmClient {
  final List<List<LlmEvent>> turns;
  int calls = 0;

  DelayedStreamClient(this.turns);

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
      if (event is LlmText) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      yield event;
    }
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => const [];
}

void main() {
  test(
    'tracker computes live speed, throttled samples and reported output',
    () {
      var now = 1000;
      final tracker = TokenSpeedTracker(
        nowMs: () => now,
        sampleIntervalMs: 150,
        maxSamples: 3,
      );
      tracker.begin();
      expect(tracker.running, isTrue);

      now = 1200;
      tracker.addTokens(10);
      expect(tracker.tokensPerSecond, closeTo(50, 0.01));
      expect(tracker.history, [50]);
      expect(tracker.peakTokensPerSecond, closeTo(50, 0.01));

      now = 1300;
      tracker.addTokens(10);
      expect(tracker.tokensPerSecond, closeTo(66.67, 0.02));
      expect(tracker.history, [50]); // 100 ms since last sample < 150 ms

      now = 1400;
      tracker.addTokens(20);
      expect(tracker.tokensPerSecond, closeTo(100, 0.01));
      expect(tracker.history, [50, 100]);

      now = 1500;
      tracker.setReportedOutput(60);
      expect(tracker.tokensPerSecond, closeTo(120, 0.01));
      tracker.finish();
      expect(tracker.running, isFalse);
      expect(tracker.tokensPerSecond, closeTo(120, 0.01));
      expect(tracker.peakTokensPerSecond, closeTo(120, 0.01));
      expect(tracker.history, [50, 100, 120]);
    },
  );

  test('tracker history is capped and reset clears state', () {
    var now = 0;
    final tracker = TokenSpeedTracker(
      nowMs: () => now,
      sampleIntervalMs: 10,
      maxSamples: 4,
    );
    tracker.begin();
    for (var i = 1; i <= 20; i++) {
      now += 50;
      tracker.addTokens(5);
    }
    tracker.finish();
    expect(tracker.history.length, 4);
    tracker.reset();
    expect(tracker.history, isEmpty);
    expect(tracker.tokensPerSecond, 0);
    expect(tracker.peakTokensPerSecond, 0);
  });

  test('AppState records live token speed during a streamed reply', () async {
    final dir = Directory.systemTemp.createTempSync('agy-speed-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    final client = DelayedStreamClient([
      [
        const LlmText('hello '),
        const LlmText('world '),
        const LlmText('from '),
        const LlmText('the '),
        const LlmText('agent'),
        const LlmDone('stop'),
      ],
    ]);
    final state = AppState(
      SettingsStore(storage),
      ConversationStore(storage),
      clientOverride: () => client,
    );
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await state.init();
    state.settings
      ..autoApproveTools = true
      ..requireApprovalForDangerous = false
      ..resumeInterruptedRuns = false
      ..selfCheckOnFinish = false;
    await state.send('say hello');
    expect(state.current!.messages.last.text, 'hello world from the agent');
    expect(state.tokensPerSecond, greaterThan(0));
    expect(state.tokenSpeedHistory, isNotEmpty);
    expect(state.tokenSpeed.peakTokensPerSecond, greaterThan(0));
  });

  testWidgets('badge renders live speed text and sparkline', (tester) async {
    final dir = Directory.systemTemp.createTempSync('agy-badge-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    state.tokenSpeed.begin();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      state.tokenSpeed.addTokens(25);
      state.tokenSpeed.finish();
    });
    expect(state.tokensPerSecond, greaterThan(0));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TokenSpeedBadge(state: state)),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('token-speed-badge')), findsOneWidget);
    expect(find.textContaining('tok/s'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
  });
}

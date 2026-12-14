import 'dart:async';

import '../models/models.dart';
import 'llm.dart';

class BattleCandidate {
  final ModelInfo model;
  final StringBuffer buffer = StringBuffer();
  final StringBuffer thinkingBuffer = StringBuffer();
  String? error;
  bool done = false;
  Duration elapsed = Duration.zero;
  int tokens = 0;

  BattleCandidate(this.model);

  String get text => buffer.toString();
  String get thinking => thinkingBuffer.toString();
  String get tokenLabel =>
      tokens >= 1000 ? '${(tokens / 1000).toStringAsFixed(1)}k' : '$tokens';
}

/// Side-by-side answer comparison ("battle mode"). Every candidate model gets
/// the same prompt in parallel and the user picks the winner, which the shipped
/// UI then uses to bias model ranking.
class BattleRun {
  final String prompt;
  final List<BattleCandidate> candidates;
  String? winner;
  BattleRun(this.prompt, this.candidates);

  BattleCandidate? get winnerCandidate {
    if (winner == null) return null;
    for (final candidate in candidates) {
      if (candidate.model.label == winner) return candidate;
    }
    return null;
  }
}

class BattleService {
  final LlmService llm;
  BattleService(this.llm);

  Future<BattleRun> run({
    required String prompt,
    required List<ModelInfo> models,
    String systemPrompt = '',
    void Function(BattleRun run)? onUpdate,
  }) async {
    final selected = models.take(4).toList();
    if (selected.length < 2) {
      throw StateError('A battle needs at least two models.');
    }
    final run = BattleRun(prompt, [for (final m in selected) BattleCandidate(m)]);
    onUpdate?.call(run);
    await Future.wait([
      for (final candidate in run.candidates) _stream(run, candidate, systemPrompt, onUpdate),
    ]);
    return run;
  }

  Future<void> _stream(
    BattleRun run,
    BattleCandidate candidate,
    String systemPrompt,
    void Function(BattleRun run)? onUpdate,
  ) async {
    final watch = Stopwatch()..start();
    final client = llm.clientFor(candidate.model);
    final completer = Completer<void>();
    late StreamSubscription<LlmEvent> subscription;
    var lastNotify = DateTime.now();
    subscription = client
        .stream(
          model: candidate.model,
          history: [
            ChatMessage(
              id: 'battle',
              role: ChatRole.user,
              text: run.prompt,
              createdAt: DateTime.now(),
            ),
          ],
          systemPrompt: systemPrompt,
          tools: const [],
        )
        .listen(
      (event) {
        switch (event) {
          case LlmText(:final text):
            candidate.buffer.write(text);
          case LlmThinking(:final text):
            candidate.thinkingBuffer.write(text);
          case LlmDone():
            candidate.done = true;
          case LlmFailure(:final message):
            candidate.error = message;
            candidate.done = true;
          case LlmToolCall():
          case LlmUsage():
            break;
        }
        final now = DateTime.now();
        if (now.difference(lastNotify).inMilliseconds > 120) {
          lastNotify = now;
          onUpdate?.call(run);
        }
      },
      onError: (Object error) {
        candidate.error = '$error';
        candidate.done = true;
        if (!completer.isCompleted) completer.complete();
      },
      onDone: () {
        candidate.done = true;
        if (!completer.isCompleted) completer.complete();
      },
      cancelOnError: true,
    );
    try {
      await completer.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () {
          candidate.error ??= 'Timed out';
          candidate.done = true;
          unawaited(subscription.cancel());
        },
      );
    } finally {
      watch.stop();
      candidate.elapsed = watch.elapsed;
      candidate.tokens = (candidate.text.length / 4).round();
      onUpdate?.call(run);
    }
  }
}

/// A streaming LLM client wrapper that classifies provider failures and
/// retries them with bounded backoff.
///
/// Retry rule: a stream is only replayed when nothing has been emitted yet.
/// Retrying after partial text would duplicate content in the transcript (and
/// double-charge tokens), so a mid-stream break is reported as a partial
/// response instead.
library;

import 'dart:async';

import '../models/models.dart';
import './gateway.dart';
import './llm.dart';

bool isTruncationReason(String? finishReason) {
  final value = (finishReason ?? '').toLowerCase();
  return value == 'length' ||
      value == 'max_tokens' ||
      value == 'max_output_tokens';
}

class ResilientLlmClient implements LlmClient {
  final LlmClient Function() factory;
  final GatewayPolicy policy;
  final bool Function()? isCancelled;
  final void Function(GatewayFailure failure, Duration delay, int attempt)?
      onRetry;

  /// The last classified failure, readable by the agent loop to decide whether
  /// a context compaction or a model fallback is worth trying.
  GatewayFailure? lastFailure;
  int attempts = 0;

  ResilientLlmClient({
    required this.factory,
    this.policy = const GatewayPolicy(),
    this.isCancelled,
    this.onRetry,
  });

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    GatewayFailure? last;
    for (var attempt = 1; attempt <= policy.maxAttempts; attempt++) {
      attempts = attempt;
      var emitted = false;
      var sawDone = false;
      GatewayFailure? failure;

      try {
        final inner = factory().stream(
          model: model,
          history: history,
          systemPrompt: systemPrompt,
          tools: tools,
        );
        await for (final event in inner.timeout(policy.attemptTimeout)) {
          if (isCancelled?.call() ?? false) {
            yield const LlmFailure('The run was stopped.');
            return;
          }
          if (event is LlmFailure) {
            failure = classifyFailureMessage(event.message, attempt: attempt);
            break;
          }
          if (event is LlmText && event.text.isNotEmpty) emitted = true;
          if (event is LlmDone) {
            sawDone = true;
            if (isTruncationReason(event.finishReason)) {
              last = GatewayFailure(
                GatewayFailureKind.truncated,
                'finish reason ${event.finishReason}',
                attempt: attempt,
              );
              lastFailure = last;
              yield LlmFailure(last.userMessage);
              return;
            }
          }
          yield event;
        }
      } on TimeoutException {
        failure = GatewayFailure(
          GatewayFailureKind.timeout,
          'no data for ${policy.attemptTimeout.inSeconds}s',
          attempt: attempt,
        );
      } catch (error) {
        failure = classifyThrown(error, attempt: attempt);
      }

      if (failure == null) {
        if (sawDone) return;
        failure = GatewayFailure(
          GatewayFailureKind.unavailable,
          'the stream ended without a completion event',
          attempt: attempt,
        );
      }
      last = failure;
      lastFailure = failure;

      final canRetry = failure.retryable &&
          !emitted &&
          attempt < policy.maxAttempts &&
          !policy.retryAfterExceedsLimit(failure) &&
          !(isCancelled?.call() ?? false);
      if (!canRetry) {
        yield LlmFailure(failure.userMessage);
        return;
      }
      final delay = policy.delayFor(
        attempt,
        retryAfter: failure.retryAfter,
      );
      onRetry?.call(failure, delay, attempt);
      await Future<void>.delayed(delay);
    }
    yield LlmFailure(
      (last ?? const GatewayFailure(GatewayFailureKind.unknown, '')).userMessage,
    );
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) {
    final retrier = GatewayRetrier(
      policy: policy,
      isCancelled: isCancelled,
    );
    return retrier.run((attempt) => factory().listModels(model));
  }
}

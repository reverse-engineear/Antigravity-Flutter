import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/gateway.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/resilient_llm.dart';

/// A client that plays a scripted list of streams, one per attempt.
class _ScriptedClient implements LlmClient {
  final List<List<LlmEvent> Function()> scripts;
  int calls = 0;

  _ScriptedClient(this.scripts);

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    final index = calls < scripts.length ? calls : scripts.length - 1;
    calls++;
    for (final event in scripts[index]()) {
      yield event;
      await Future<void>.delayed(Duration.zero);
    }
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => const [];
}

void main() {
  group('GatewayPolicy backoff', () {
    test('grows exponentially and is capped', () {
      const policy = GatewayPolicy(
        baseDelay: Duration(milliseconds: 100),
        maxDelay: Duration(seconds: 2),
        jitterRatio: 0,
      );
      expect(policy.delayFor(1).inMilliseconds, 100);
      expect(policy.delayFor(2).inMilliseconds, 200);
      expect(policy.delayFor(3).inMilliseconds, 400);
      expect(policy.delayFor(10).inMilliseconds, 2000);
    });

    test('jitter stays inside the configured ratio', () {
      const policy = GatewayPolicy(
        baseDelay: Duration(milliseconds: 1000),
        jitterRatio: 0.3,
      );
      expect(policy.delayFor(1, random: 0).inMilliseconds, 700);
      expect(policy.delayFor(1, random: 1).inMilliseconds, 1300);
    });

    test('a long Retry-After wins over the computed delay', () {
      const policy = GatewayPolicy(
        baseDelay: Duration(milliseconds: 100),
        maxDelay: Duration(seconds: 30),
      );
      final delay = policy.delayFor(
        1,
        retryAfter: const Duration(seconds: 5),
        random: 0.5,
      );
      expect(delay, const Duration(seconds: 5));
    });
  });

  group('failure classification', () {
    test('Retry-After accepts seconds and HTTP dates', () {
      expect(parseRetryAfter('7'), const Duration(seconds: 7));
      final date = DateTime.now().toUtc().add(const Duration(seconds: 30));
      final formatted = '${_weekday(date)}, ${_two(date.day)} '
          '${_month(date.month)} ${date.year} '
          '${_two(date.hour)}:${_two(date.minute)}:${_two(date.second)} GMT';
      final parsed = parseRetryAfter(formatted);
      expect(parsed, isNotNull);
      expect(parsed!.inSeconds, inInclusiveRange(20, 35));
    });

    test('HTTP statuses map to recoverable and terminal kinds', () {
      expect(
        classifyHttpFailure(status: 429).kind,
        GatewayFailureKind.rateLimit,
      );
      expect(
        classifyHttpFailure(status: 503).kind,
        GatewayFailureKind.unavailable,
      );
      expect(
        classifyHttpFailure(status: 500).kind,
        GatewayFailureKind.serverError,
      );
      expect(
        classifyHttpFailure(status: 401).kind,
        GatewayFailureKind.auth,
      );
      expect(
        classifyHttpFailure(status: 400, body: 'maximum context length')
            .kind,
        GatewayFailureKind.contextOverflow,
      );
      expect(
        classifyHttpFailure(status: 400, body: 'bad tool schema').kind,
        GatewayFailureKind.badRequest,
      );
    });

    test('retryable kinds are exactly the transient ones', () {
      for (final kind in GatewayFailureKind.values) {
        final failure = GatewayFailure(kind, 'x');
        final expected = kind == GatewayFailureKind.rateLimit ||
            kind == GatewayFailureKind.unavailable ||
            kind == GatewayFailureKind.serverError ||
            kind == GatewayFailureKind.network ||
            kind == GatewayFailureKind.timeout;
        expect(failure.retryable, expected, reason: kind.name);
      }
    });

    test('user messages do not echo a response body', () {
      final failure = classifyHttpFailure(
        status: 401,
        body: 'key sk-abcdefghijklmnop is invalid',
      );
      expect(failure.userMessage, isNot(contains('sk-abcdef')));
      expect(failure.userMessage, contains('Settings'));
    });
  });

  group('GatewayRetrier', () {
    test('retries 503 twice then succeeds', () async {
      var calls = 0;
      final retried = <int>[];
      final retrier = GatewayRetrier(
        policy: const GatewayPolicy(
          maxAttempts: 4,
          baseDelay: Duration(milliseconds: 1),
          jitterRatio: 0,
        ),
        onRetry: (failure, delay, attempt) => retried.add(attempt),
      );
      final value = await retrier.run((attempt) async {
        calls++;
        if (calls < 3) {
          throw classifyHttpFailure(status: 503, attempt: attempt);
        }
        return 'ok';
      });
      expect(value, 'ok');
      expect(calls, 3);
      expect(retried, [1, 2]);
    });

    test('gives up after maxAttempts instead of looping forever', () async {
      var calls = 0;
      final retrier = GatewayRetrier(
        policy: const GatewayPolicy(
          maxAttempts: 3,
          baseDelay: Duration(milliseconds: 1),
          jitterRatio: 0,
        ),
      );
      await expectLater(
        retrier.run((attempt) async {
          calls++;
          throw classifyHttpFailure(status: 503, attempt: attempt);
        }),
        throwsA(isA<GatewayFailure>()
            .having((f) => f.kind, 'kind', GatewayFailureKind.unavailable)),
      );
      expect(calls, 3);
    });

    test('does not retry an auth failure', () async {
      var calls = 0;
      final retrier = GatewayRetrier(
        policy: const GatewayPolicy(baseDelay: Duration(milliseconds: 1)),
      );
      await expectLater(
        retrier.run((attempt) async {
          calls++;
          throw classifyHttpFailure(status: 401, attempt: attempt);
        }),
        throwsA(isA<GatewayFailure>()),
      );
      expect(calls, 1);
    });

    test('a Retry-After longer than the wait limit is not retried', () async {
      var calls = 0;
      final retrier = GatewayRetrier(
        policy: const GatewayPolicy(
          maxAttempts: 4,
          baseDelay: Duration(milliseconds: 1),
        ),
      );
      await expectLater(
        retrier.run((attempt) async {
          calls++;
          throw GatewayFailure(
            GatewayFailureKind.rateLimit,
            'rate limited',
            retryAfter: const Duration(minutes: 10),
            attempt: attempt,
          );
        }),
        throwsA(isA<GatewayFailure>()),
      );
      expect(calls, 1);
    });

    test('cancellation stops the loop', () async {
      var calls = 0;
      var cancelled = false;
      final retrier = GatewayRetrier(
        policy: const GatewayPolicy(
          maxAttempts: 5,
          baseDelay: Duration(milliseconds: 1),
        ),
        isCancelled: () => cancelled,
        onRetry: (failure, delay, attempt) => cancelled = true,
      );
      await expectLater(
        retrier.run((attempt) async {
          calls++;
          throw classifyHttpFailure(status: 503, attempt: attempt);
        }),
        throwsA(isA<GatewayFailure>().having(
          (f) => f.kind,
          'kind',
          GatewayFailureKind.cancelled,
        )),
      );
      expect(calls, 1);
    });
  });

  group('ResilientLlmClient', () {
    final model = kBuiltinModels.first;

    Stream<LlmEvent> streamOf(ResilientLlmClient client) => client.stream(
          model: model,
          history: const [],
          systemPrompt: 'system',
          tools: const [],
        );

    test('replays a stream that failed before emitting text', () async {
      final scripted = _ScriptedClient([
        () => [const LlmFailure('Provider error 503: unavailable')],
        () => [const LlmText('hello'), const LlmDone('stop')],
      ]);
      final client = ResilientLlmClient(
        factory: () => scripted,
        policy: const GatewayPolicy(
          maxAttempts: 3,
          baseDelay: Duration(milliseconds: 1),
          jitterRatio: 0,
        ),
      );
      final events = await streamOf(client).toList();
      expect(scripted.calls, 2);
      expect(events.whereType<LlmText>().map((e) => e.text).join(), 'hello');
      expect(events.whereType<LlmFailure>(), isEmpty);
    });

    test('does not replay after partial text', () async {
      final scripted = _ScriptedClient([
        () => [
          const LlmText('partial ans'),
          const LlmFailure('Provider stream error: connection reset'),
        ],
        () => [const LlmText('duplicate'), const LlmDone('stop')],
      ]);
      final client = ResilientLlmClient(
        factory: () => scripted,
        policy: const GatewayPolicy(
          maxAttempts: 3,
          baseDelay: Duration(milliseconds: 1),
          jitterRatio: 0,
        ),
      );
      final events = await streamOf(client).toList();
      expect(scripted.calls, 1);
      expect(events.whereType<LlmText>().map((e) => e.text).join(),
          'partial ans');
      expect(events.whereType<LlmFailure>(), hasLength(1));
      expect(
        events.whereType<LlmFailure>().single.message,
        contains('Could not reach the model provider'),
      );
    });

    test('reports a truncated response instead of treating it as complete',
        () async {
      final scripted = _ScriptedClient([
        () => [
          const LlmText('half'),
          const LlmDone('length'),
        ],
      ]);
      final client = ResilientLlmClient(factory: () => scripted);
      final events = await streamOf(client).toList();
      expect(events.whereType<LlmFailure>(), hasLength(1));
      expect(
        events.whereType<LlmFailure>().single.message,
        contains('ended before it was complete'),
      );
    });

    test('never exceeds maxAttempts', () async {
      final scripted = _ScriptedClient([
        () => [const LlmFailure('Provider error 503: down')],
      ]);
      final client = ResilientLlmClient(
        factory: () => scripted,
        policy: const GatewayPolicy(
          maxAttempts: 2,
          baseDelay: Duration(milliseconds: 1),
          jitterRatio: 0,
        ),
      );
      await streamOf(client).toList();
      expect(scripted.calls, 2);
    });
  });

  group('loopback integration', () {
    test('retries a 503 and streams the real reply over a socket', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var requests = 0;
      final bodies = <String>[];
      server.listen((request) async {
        requests++;
        bodies.add(await utf8.decoder.bind(request).join());
        if (requests <= 2) {
          request.response.statusCode = 503;
          request.response.headers.set('retry-after', '0');
          request.response.write('{"error":{"message":"overloaded"}}');
          await request.response.close();
          return;
        }
        request.response.headers.contentType =
            ContentType('text', 'event-stream');
        request.response.write(
          'data: {"choices":[{"delta":{"content":"recovered"}}]}\n\n'
          'data: {"choices":[{"delta":{},"finish_reason":"stop"}]}\n\n'
          'data: [DONE]\n\n',
        );
        await request.response.close();
      });
      addTearDown(() => server.close(force: true));

      final client = ResilientLlmClient(
        factory: () => OpenAiClient(
          apiKey: 'loopback',
          baseUrl: 'http://127.0.0.1:${server.port}/v1',
        ),
        policy: const GatewayPolicy(
          maxAttempts: 4,
          baseDelay: Duration(milliseconds: 10),
          jitterRatio: 0,
          attemptTimeout: Duration(seconds: 10),
        ),
      );
      final events = await client
          .stream(
            model: const ModelInfo(
              label: 'Loopback',
              modelId: 'loopback-test',
              provider: 'openai',
              group: 'OpenAI-compatible',
            ),
            history: [
              ChatMessage(id: 'u1', role: ChatRole.user, text: 'ping'),
            ],
            systemPrompt: 'be brief',
            tools: const [],
          )
          .toList();

      expect(requests, 3);
      expect(client.attempts, 3);
      expect(events.whereType<LlmText>().map((e) => e.text).join(), 'recovered');
      expect(events.whereType<LlmFailure>(), isEmpty);
      expect(bodies.first, contains('"stream":true'));
    });
  });
}

String _two(int value) => value.toString().padLeft(2, '0');

String _month(int month) => const [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ][month - 1];

String _weekday(DateTime date) => const [
      'Mon',
      'Tue',
      'Wed',
      'Thu',
      'Fri',
      'Sat',
      'Sun',
    ][date.weekday - 1];

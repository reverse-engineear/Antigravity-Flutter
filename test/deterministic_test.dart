import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/gateway.dart';
import 'package:antigravity_flutter/core/services/schedules.dart';

/// These tests use an injected clock and an injected sleep. Neither the
/// wall-clock date nor real backoff waits may influence the result, so the
/// same assertions hold on a slow CI runner at any time of day.
void main() {
  final epoch = DateTime.utc(2026, 12, 17, 12, 0, 0);

  group('gateway clock', () {
    test('Retry-After HTTP dates are relative to the supplied clock', () {
      final retryAfter = parseRetryAfter(
        'Thu, 17 Dec 2026 12:00:30 GMT',
        now: epoch,
      );
      expect(retryAfter, const Duration(seconds: 30));

      // A date in the past never produces a negative wait.
      expect(
        parseRetryAfter('Thu, 17 Dec 2026 11:59:00 GMT', now: epoch),
        Duration.zero,
      );
    });

    test('a relative Retry-After ignores the clock entirely', () {
      expect(parseRetryAfter(' 45 ', now: epoch), const Duration(seconds: 45));
      expect(parseRetryAfter('-1', now: epoch), isNull);
      expect(parseRetryAfter('soon', now: epoch), isNull);
    });

    test('status classification carries the injected clock', () {
      final failure = classifyHttpFailure(
        status: 503,
        headers: {'Retry-After': 'Thu, 17 Dec 2026 12:01:00 GMT'},
        now: epoch,
      );
      expect(failure.kind, GatewayFailureKind.unavailable);
      expect(failure.retryAfter, const Duration(minutes: 1));
    });
  });

  group('gateway retrier with a fake sleep', () {
    test('backoff is recorded, not spent', () async {
      final delays = <Duration>[];
      var calls = 0;
      final retrier = GatewayRetrier(
        policy: const GatewayPolicy(
          maxAttempts: 4,
          baseDelay: Duration(milliseconds: 800),
          jitterRatio: 0,
        ),
        sleep: (delay) async => delays.add(delay),
      );

      final result = await retrier.run((attempt) async {
        calls++;
        if (attempt < 3) {
          throw const GatewayFailure(
            GatewayFailureKind.unavailable,
            'overloaded',
            statusCode: 503,
          );
        }
        return 'ok';
      });

      expect(result, 'ok');
      expect(calls, 3);
      expect(delays, const [
        Duration(milliseconds: 800),
        Duration(milliseconds: 1600),
      ]);
    });

    test('the loop is bounded even when every attempt fails', () async {
      final delays = <Duration>[];
      final retrier = GatewayRetrier(
        policy: const GatewayPolicy(
          maxAttempts: 3,
          baseDelay: Duration(milliseconds: 1),
          jitterRatio: 0,
        ),
        sleep: (delay) async => delays.add(delay),
      );

      await expectLater(
        retrier.run((attempt) async {
          throw const GatewayFailure(
            GatewayFailureKind.network,
            'reset',
          );
        }),
        throwsA(isA<GatewayFailure>()),
      );
      // Three attempts means two waits, never a third.
      expect(delays.length, 2);
    });

    test('a terminal failure sleeps zero times', () async {
      final delays = <Duration>[];
      final retrier = GatewayRetrier(
        sleep: (delay) async => delays.add(delay),
      );
      await expectLater(
        retrier.run((attempt) async {
          throw const GatewayFailure(
            GatewayFailureKind.auth,
            'bad key',
            statusCode: 401,
          );
        }),
        throwsA(
          isA<GatewayFailure>()
              .having((f) => f.kind, 'kind', GatewayFailureKind.auth),
        ),
      );
      expect(delays, isEmpty);
    });
  });

  group('scheduler clock', () {
    test('relative delays resolve against the supplied clock', () {
      expect(parseWhen('10m', now: epoch), epoch.add(const Duration(minutes: 10)));
      expect(parseWhen('2h', now: epoch), epoch.add(const Duration(hours: 2)));
      expect(parseWhen('3d', now: epoch), epoch.add(const Duration(days: 3)));
      expect(parseWhen('1w', now: epoch), epoch.add(const Duration(days: 7)));
      expect(parseWhen(' 1.5h ', now: epoch), epoch.add(const Duration(hours: 2)));
    });

    test('ids and timestamps come from the supplied clock', () {
      final store = ScheduleStore();
      final first = store.add(
        prompt: 'a',
        when: epoch.add(const Duration(minutes: 5)),
        now: epoch,
      );
      final second = store.add(
        prompt: 'b',
        when: epoch.add(const Duration(minutes: 1)),
        now: epoch,
      );
      expect(first.id, isNot(second.id));
      expect(first.createdAt, epoch);
      // Sorted by next run, so `b` comes first.
      expect(store.items.first.prompt, 'b');
    });

    test('due() fires one-offs once and removes them', () {
      final store = ScheduleStore();
      store.add(
        prompt: 'once',
        when: epoch.subtract(const Duration(seconds: 1)),
        now: epoch,
      );
      final fired = store.due(now: epoch);
      expect(fired.map((i) => i.prompt), ['once']);
      expect(store.items, isEmpty);
      expect(store.due(now: epoch.add(const Duration(hours: 1))), isEmpty);
    });

    test('a recurring item is advanced past the current time', () {
      final store = ScheduleStore();
      final item = store.add(
        prompt: 'daily',
        when: epoch.subtract(const Duration(days: 3)),
        recurrence: 'daily',
        now: epoch,
      );
      // Fire it a week late: the next run must still be in the future, not
      // seven past-due runs that the timer would immediately drain.
      final fired = store.due(now: epoch.add(const Duration(days: 7)));
      expect(fired.map((i) => i.id), [item.id]);
      expect(store.items, hasLength(1));
      expect(
        store.items.single.nextRun.isBefore(
          epoch.add(const Duration(days: 7)),
        ),
        isFalse,
      );
      expect(store.items.single.runs, 1);
    });

    test('disabled items do not fire', () {
      final store = ScheduleStore();
      final item = store.add(
        prompt: 'paused',
        when: epoch,
        now: epoch,
      );
      store.setEnabled(item.id, false);
      expect(store.due(now: epoch.add(const Duration(hours: 1))), isEmpty);
      expect(store.items, hasLength(1));
    });
  });
}

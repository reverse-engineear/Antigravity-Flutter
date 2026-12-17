/// Gateway reliability: failure classification, bounded exponential backoff
/// with jitter, Retry-After handling, timeout budgets and user-facing messages.
///
/// The loop is deliberately bounded. Every retry path has a maximum attempt
/// count from [GatewayPolicy], so a provider that is down cannot keep the agent
/// spinning forever.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import './redact.dart';

enum GatewayFailureKind {
  /// 429 or a provider "rate limit" message.
  rateLimit,

  /// 502/503/504 or "overloaded".
  unavailable,

  /// Other 5xx.
  serverError,

  /// 401/403.
  auth,

  /// 400/404/422 that is not a context-length error.
  badRequest,

  /// The prompt exceeded the model's context window.
  contextOverflow,

  /// DNS, TLS, socket reset.
  network,

  /// The request or stream exceeded its time budget.
  timeout,

  /// The user stopped the run.
  cancelled,

  /// The stream ended before a reasoning stop reason.
  truncated,

  unknown,
}

class GatewayFailure implements Exception {
  final GatewayFailureKind kind;
  final int? statusCode;
  final String message;
  final int attempt;
  final Duration? retryAfter;

  const GatewayFailure(
    this.kind,
    this.message, {
    this.statusCode,
    this.attempt = 0,
    this.retryAfter,
  });

  bool get retryable => switch (kind) {
        GatewayFailureKind.rateLimit ||
        GatewayFailureKind.unavailable ||
        GatewayFailureKind.serverError ||
        GatewayFailureKind.network ||
        GatewayFailureKind.timeout =>
          true,
        _ => false,
      };

  /// A provider body is echoed only after redaction and truncation. A 400 can
  /// quote a request fragment, and a proxy error page can be arbitrarily large.
  String get _safeMessage {
    final scrubbed = Redactor().redact(message).trim();
    if (scrubbed.length <= 400) return scrubbed;
    return '${scrubbed.substring(0, 400)}…';
  }

  /// Message shown in the transcript. Says what happened and what the app did,
  /// without leaking a response body that may contain a key.
  String get userMessage => switch (kind) {
        GatewayFailureKind.rateLimit =>
          'The model provider is rate limiting requests. '
              'Tried $attempt time(s); wait a moment and retry.',
        GatewayFailureKind.unavailable =>
          'The model provider is temporarily unavailable (${statusCode ?? 'no status'}). '
              'Tried $attempt time(s) with backoff.',
        GatewayFailureKind.serverError =>
          'The model provider returned a server error (${statusCode ?? 'unknown'}). '
              'Tried $attempt time(s) with backoff.',
        GatewayFailureKind.auth =>
          'The provider rejected the credential (${statusCode ?? 'no status'}). '
              'Check the API key in Settings → Models.',
        GatewayFailureKind.contextOverflow =>
          'The conversation is larger than the model context window. '
              'Compact the conversation or start a new one.',
        GatewayFailureKind.badRequest =>
          'The provider rejected the request (${statusCode ?? 'no status'})'
              '${message.isEmpty ? '.' : ': $_safeMessage'}',
        GatewayFailureKind.network =>
          'Could not reach the model provider after $attempt attempt(s). '
              'Check the connection and endpoint URL.',
        GatewayFailureKind.timeout =>
          'The model request timed out after $attempt attempt(s).',
        GatewayFailureKind.cancelled => 'The run was stopped.',
        GatewayFailureKind.truncated =>
          'The response ended before it was complete. The partial reply is '
              'kept; send "continue" to resume.',
        GatewayFailureKind.unknown =>
          'The model request failed: '
              '${message.isEmpty ? 'unknown error' : _safeMessage}',
      };

  @override
  String toString() => 'GatewayFailure(${kind.name}, '
      'status: $statusCode, attempt: $attempt): $message';
}

class GatewayPolicy {
  final int maxAttempts;
  final Duration baseDelay;
  final Duration maxDelay;
  final double jitterRatio;
  final Duration attemptTimeout;

  /// A server-provided Retry-After longer than this is not honoured by
  /// sleeping; the request is surfaced instead of retrying early and hammering
  /// a provider that asked for a long pause.
  final Duration maxRetryAfter;

  const GatewayPolicy({
    this.maxAttempts = 4,
    this.baseDelay = const Duration(milliseconds: 800),
    this.maxDelay = const Duration(seconds: 20),
    this.jitterRatio = 0.3,
    this.attemptTimeout = const Duration(minutes: 3),
    this.maxRetryAfter = const Duration(minutes: 5),
  });

  /// Exponential backoff with bounded jitter:
  /// `min(max, base * 2^(attempt-1)) * (1 + jitter * (random-0.5)*2)`.
  /// A server-provided Retry-After wins when it is longer.
  Duration delayFor(
    int attempt, {
    Duration? retryAfter,
    double random = 0.5,
  }) {
    final exponent = (attempt - 1).clamp(0, 16);
    var millis = baseDelay.inMilliseconds * (1 << exponent);
    if (millis > maxDelay.inMilliseconds) millis = maxDelay.inMilliseconds;
    final jitter = 1 + jitterRatio * (random * 2 - 1);
    var delay = Duration(milliseconds: (millis * jitter).round());
    // A floor keeps a transient failure from becoming a hot loop, but never
    // inflates a deliberately small base delay chosen by the caller/tests.
    final floor = baseDelay < const Duration(milliseconds: 200)
        ? baseDelay
        : const Duration(milliseconds: 200);
    if (delay < floor) delay = floor;
    if (retryAfter != null) {
      final capped =
          retryAfter > maxRetryAfter ? maxRetryAfter : retryAfter;
      if (capped > delay) delay = capped;
    }
    return delay;
  }

  bool retryAfterExceedsLimit(GatewayFailure failure) =>
      failure.retryAfter != null && failure.retryAfter! > maxRetryAfter;
}

bool looksLikeContextOverflow(String text) {
  final value = text.toLowerCase();
  return value.contains('context length') ||
      value.contains('context_length') ||
      value.contains('maximum context') ||
      value.contains('context window') ||
      value.contains('too many tokens') ||
      value.contains('prompt is too long') ||
      value.contains('reduce the length of the messages');
}

bool looksLikeRateLimit(String text) {
  final value = text.toLowerCase();
  return value.contains('rate limit') ||
      value.contains('rate_limit') ||
      value.contains('too many requests') ||
      value.contains('quota exceeded');
}

bool looksLikeUnavailable(String text) {
  final value = text.toLowerCase();
  return value.contains('overloaded') ||
      value.contains('temporarily unavailable') ||
      value.contains('service unavailable') ||
      value.contains('bad gateway') ||
      value.contains('gateway timeout');
}

Duration? parseRetryAfter(String? raw, {DateTime? now}) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty) return null;
  final seconds = int.tryParse(value);
  if (seconds != null) {
    if (seconds < 0) return null;
    return Duration(seconds: seconds.clamp(0, 3600));
  }
  try {
    final at = parseHttpDate(value);
    final delta = at.difference((now ?? DateTime.now()).toUtc());
    if (delta.isNegative) return Duration.zero;
    return delta > const Duration(hours: 1)
        ? const Duration(hours: 1)
        : delta;
  } catch (_) {
    return null;
  }
}

/// Parses IMF-fixdate / RFC 850 / asctime without pulling in `http_parser`.
DateTime parseHttpDate(String value) {
  const months = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };
  final cleaned = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  // IMF-fixdate: Sun, 06 Nov 1994 08:49:37 GMT
  final imf = RegExp(
    r'^[A-Za-z]{3}, (\d{1,2}) ([A-Za-z]{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2}) GMT$',
  ).firstMatch(cleaned);
  if (imf != null) {
    final month = months[imf.group(2)!.toLowerCase()];
    if (month == null) throw const FormatException('bad month');
    return DateTime.utc(
      int.parse(imf.group(3)!),
      month,
      int.parse(imf.group(1)!),
      int.parse(imf.group(4)!),
      int.parse(imf.group(5)!),
      int.parse(imf.group(6)!),
    );
  }
  // asctime: Sun Nov  6 08:49:37 1994
  final asctime = RegExp(
    r'^[A-Za-z]{3} ([A-Za-z]{3}) +(\d{1,2}) (\d{2}):(\d{2}):(\d{2}) (\d{4})$',
  ).firstMatch(cleaned);
  if (asctime != null) {
    final month = months[asctime.group(1)!.toLowerCase()];
    if (month == null) throw const FormatException('bad month');
    return DateTime.utc(
      int.parse(asctime.group(6)!),
      month,
      int.parse(asctime.group(2)!),
      int.parse(asctime.group(3)!),
      int.parse(asctime.group(4)!),
      int.parse(asctime.group(5)!),
    );
  }
  throw const FormatException('Unsupported HTTP date');
}

GatewayFailure classifyHttpFailure({
  required int status,
  String? body,
  Map<String, String>? headers,
  int attempt = 0,
  DateTime? now,
}) {
  final text = body ?? '';
  final retryAfter = parseRetryAfter(
    headers?['retry-after'] ?? headers?['Retry-After'],
    now: now,
  );
  if (status == 429 || looksLikeRateLimit(text)) {
    return GatewayFailure(
      GatewayFailureKind.rateLimit,
      text,
      statusCode: status,
      attempt: attempt,
      retryAfter: retryAfter,
    );
  }
  if (status == 401 || status == 403) {
    return GatewayFailure(
      GatewayFailureKind.auth,
      text,
      statusCode: status,
      attempt: attempt,
    );
  }
  if (status == 400 || status == 413 || status == 422) {
    return GatewayFailure(
      looksLikeContextOverflow(text)
          ? GatewayFailureKind.contextOverflow
          : GatewayFailureKind.badRequest,
      text,
      statusCode: status,
      attempt: attempt,
    );
  }
  if (status == 502 || status == 503 || status == 504 || status == 529) {
    return GatewayFailure(
      GatewayFailureKind.unavailable,
      text,
      statusCode: status,
      attempt: attempt,
      retryAfter: retryAfter,
    );
  }
  if (status >= 500) {
    return GatewayFailure(
      GatewayFailureKind.serverError,
      text,
      statusCode: status,
      attempt: attempt,
      retryAfter: retryAfter,
    );
  }
  return GatewayFailure(
    GatewayFailureKind.badRequest,
    text,
    statusCode: status,
    attempt: attempt,
  );
}

/// Classifies a message the streaming client already turned into text. The
/// clients prefix their failures with stable wording ("Provider error 503",
/// "Network error contacting", "Provider stream error"), so this recovers the
/// kind without changing their event contract.
GatewayFailure classifyFailureMessage(String message, {int attempt = 0}) {
  final value = message;
  final lower = value.toLowerCase();
  final statusMatch = RegExp(r'\b(4\d\d|5\d\d)\b').firstMatch(value);
  final status = statusMatch == null ? null : int.tryParse(statusMatch.group(1)!);
  if (lower.contains('network error') ||
      lower.contains('socket') ||
      lower.contains('connection') ||
      lower.contains('handshake') ||
      lower.contains('failed host lookup')) {
    return GatewayFailure(
      GatewayFailureKind.network,
      value,
      attempt: attempt,
      statusCode: status,
    );
  }
  if (lower.contains('timed out') || lower.contains('timeout')) {
    return GatewayFailure(
      GatewayFailureKind.timeout,
      value,
      attempt: attempt,
      statusCode: status,
    );
  }
  if (looksLikeContextOverflow(value)) {
    return GatewayFailure(
      GatewayFailureKind.contextOverflow,
      value,
      attempt: attempt,
      statusCode: status,
    );
  }
  if (looksLikeRateLimit(value)) {
    return GatewayFailure(
      GatewayFailureKind.rateLimit,
      value,
      attempt: attempt,
      statusCode: status,
    );
  }
  if (status != null) {
    return classifyHttpFailure(status: status, body: value, attempt: attempt);
  }
  if (lower.contains('stream error') || lower.contains('unexpected end')) {
    return GatewayFailure(
      GatewayFailureKind.unavailable,
      value,
      attempt: attempt,
    );
  }
  if (lower.contains('cancelled') || lower.contains('aborted')) {
    return GatewayFailure(
      GatewayFailureKind.cancelled,
      value,
      attempt: attempt,
    );
  }
  return GatewayFailure(
    GatewayFailureKind.unknown,
    value,
    attempt: attempt,
  );
}

GatewayFailure classifyThrown(Object error, {int attempt = 0}) {
  if (error is GatewayFailure) return error;
  if (error is TimeoutException) {
    return GatewayFailure(
      GatewayFailureKind.timeout,
      error.message ?? 'timeout',
      attempt: attempt,
    );
  }
  if (error is SocketException || error is HandshakeException) {
    return GatewayFailure(
      GatewayFailureKind.network,
      '$error',
      attempt: attempt,
    );
  }
  if (error is HttpException) {
    return GatewayFailure(
      GatewayFailureKind.network,
      '$error',
      attempt: attempt,
    );
  }
  return classifyFailureMessage('$error', attempt: attempt);
}

/// Runs an operation with the policy's bounded retry loop.
class GatewayRetrier {
  final GatewayPolicy policy;
  final bool Function()? isCancelled;
  final void Function(GatewayFailure failure, Duration delay, int attempt)?
      onRetry;
  final Random _random;

  /// Test seam: replace the real wait. Production uses `Future.delayed`; a
  /// test records the delays instead of spending them, so backoff behaviour is
  /// asserted without wall-clock time.
  final Future<void> Function(Duration)? sleep;

  GatewayRetrier({
    this.policy = const GatewayPolicy(),
    this.isCancelled,
    this.onRetry,
    Random? random,
    this.sleep,
  }) : _random = random ?? Random();

  Future<T> run<T>(Future<T> Function(int attempt) operation) async {
    GatewayFailure? last;
    for (var attempt = 1; attempt <= policy.maxAttempts; attempt++) {
      if (isCancelled?.call() ?? false) {
        throw const GatewayFailure(
          GatewayFailureKind.cancelled,
          'The run was stopped.',
        );
      }
      try {
        return await operation(attempt).timeout(policy.attemptTimeout);
      } on GatewayFailure catch (failure) {
        last = GatewayFailure(
          failure.kind,
          failure.message,
          statusCode: failure.statusCode,
          attempt: attempt,
          retryAfter: failure.retryAfter,
        );
        if (!failure.retryable ||
            attempt == policy.maxAttempts ||
            policy.retryAfterExceedsLimit(failure)) {
          throw last;
        }
      } on TimeoutException {
        last = GatewayFailure(
          GatewayFailureKind.timeout,
          'attempt timed out',
          attempt: attempt,
        );
        if (attempt == policy.maxAttempts) throw last;
      }
      final delay = policy.delayFor(
        attempt,
        retryAfter: last.retryAfter,
        random: _random.nextDouble(),
      );
      onRetry?.call(last, delay, attempt);
      final wait = sleep;
      if (wait != null) {
        await wait(delay);
      } else {
        await Future<void>.delayed(delay);
      }
    }
    throw last ??
        const GatewayFailure(
          GatewayFailureKind.unknown,
          'The request failed.',
        );
  }
}

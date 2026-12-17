import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/gateway.dart';

/// Real provider error bodies drift: a new `status` string, a wrapped SSE
/// frame, a longer sentence around the same meaning. The contract is the
/// *classification*, so these cases are checked by outcome, never by exact
/// wording. Bodies are kept verbatim (with credentials replaced).
class _Case {
  final String name;
  final int status;
  final String body;
  final Map<String, String> headers;
  final GatewayFailureKind expected;

  const _Case(
    this.name, {
    required this.status,
    required this.body,
    required this.expected,
    this.headers = const {},
  });
}

const _cases = [
  _Case(
    'Gemini 429 RESOURCE_EXHAUSTED',
    status: 429,
    body: '{"error":{"code":429,"message":"Resource has been exhausted '
        '(e.g. check quota).","status":"RESOURCE_EXHAUSTED"}}',
    expected: GatewayFailureKind.rateLimit,
  ),
  _Case(
    'OpenAI 429 rate_limit_exceeded',
    status: 429,
    body: '{"error":{"message":"Rate limit reached for gpt-5 in organization '
        'org-abc on tokens per min (TPM): Limit 30000, Used 29500, Requested '
        '900. Please try again in 1.6s.","type":"tokens","code":'
        '"rate_limit_exceeded"}}',
    expected: GatewayFailureKind.rateLimit,
  ),
  _Case(
    'OpenAI 400 context_length_exceeded',
    status: 400,
    body: '{"error":{"message":"This model\'s maximum context length is '
        '128000 tokens. However, you requested 130412 tokens (110412 in the '
        'messages, 20000 in the completion).","type":"invalid_request_error",'
        '"code":"context_length_exceeded"}}',
    expected: GatewayFailureKind.contextOverflow,
  ),
  _Case(
    'Anthropic 400 invalid_request_error',
    status: 400,
    body: '{"type":"error","error":{"type":"invalid_request_error","message":'
        '"messages.0.content: Input tag \'foo\' found using \'antml:foo\' '
        'without a closing tag"}}',
    expected: GatewayFailureKind.badRequest,
  ),
  _Case(
    'Anthropic 529 overloaded_error',
    status: 529,
    body: '{"type":"error","error":{"type":"overloaded_error","message":'
        '"Overloaded"}}',
    expected: GatewayFailureKind.unavailable,
  ),
  _Case(
    'Gemini 503 UNAVAILABLE',
    status: 503,
    body: '{"error":{"code":503,"message":"The model is overloaded. Please '
        'try again later.","status":"UNAVAILABLE"}}',
    expected: GatewayFailureKind.unavailable,
  ),
  _Case(
    'Anthropic 401 authentication_error',
    status: 401,
    body: '{"type":"error","error":{"type":"authentication_error",'
        '"message":"invalid x-api-key"}}',
    expected: GatewayFailureKind.auth,
  ),
  _Case(
    'OpenAI 403 country/region',
    status: 403,
    body: '{"error":{"message":"Country, region, or territory not supported",'
        '"type":"invalid_request_error"}}',
    expected: GatewayFailureKind.auth,
  ),
  _Case(
    'Google 500 internal',
    status: 500,
    body: '{"error":{"code":500,"message":"Internal error encountered.",'
        '"status":"INTERNAL"}}',
    expected: GatewayFailureKind.serverError,
  ),
  _Case(
    'Cloudflare 502 HTML page',
    status: 502,
    body: '<!DOCTYPE html><html><body><h1>502 Bad Gateway</h1></body></html>',
    expected: GatewayFailureKind.unavailable,
  ),
  _Case(
    'OpenRouter 429 with Retry-After',
    status: 429,
    body: '{"error":{"message":"Rate limit exceeded: free-models-per-day",'
        '"code":429}}',
    headers: {'Retry-After': '30'},
    expected: GatewayFailureKind.rateLimit,
  ),
];

void main() {
  group('provider failure corpus', () {
    for (final item in _cases) {
      test(item.name, () {
        final failure = classifyHttpFailure(
          status: item.status,
          body: item.body,
          headers: item.headers,
          attempt: 2,
        );
        expect(failure.kind, item.expected);
        expect(failure.statusCode, item.status);

        // A 400 may quote the rejected request, so the body is not banned
        // wholesale; credential shapes in it are.
        final message = failure.userMessage;
        expect(message, isNot(contains('sk-')));
        expect(message, isNot(contains('x-api-key')));
        expect(message.length, lessThanOrEqualTo(520));

        final kind = item.expected;
        final retryable = kind == GatewayFailureKind.rateLimit ||
            kind == GatewayFailureKind.unavailable ||
            kind == GatewayFailureKind.serverError;
        expect(failure.retryable, retryable, reason: item.name);
      });
    }

    test('a credential echoed in a 400 body is scrubbed', () {
      final failure = classifyHttpFailure(
        status: 400,
        body: '{"error":{"message":"invalid header Authorization: Bearer '
            'sk-abcdefghijklmnopqrstuvwx"}}',
      );
      expect(failure.userMessage, contains('invalid header'));
      expect(failure.userMessage, isNot(contains('sk-abcdefghijklmnop')));
      expect(failure.userMessage, contains('[REDACTED]'));
    });

    test('Retry-After from a real 429 is parsed', () {
      final failure = classifyHttpFailure(
        status: 429,
        headers: {'retry-after': '30'},
        body: '{}',
      );
      expect(failure.retryAfter, const Duration(seconds: 30));
    });
  });

  group('client-prefixed stream failures', () {
    test('the stable client wording recovers the kind', () {
      // `llm.dart` prefixes a provider body with a fixed phrase when it turns
      // an HTTP error into an LlmFailure event. Classification must survive
      // the prefix and the JSON that follows it.
      final cases = {
        'Provider error 503: {"error":{"status":"UNAVAILABLE"}}':
            GatewayFailureKind.unavailable,
        'Provider error 401: invalid key': GatewayFailureKind.auth,
        'Network error contacting https://example.test: '
                'SocketException: Connection reset by peer':
            GatewayFailureKind.network,
        'Provider stream error: maximum context length exceeded':
            GatewayFailureKind.contextOverflow,
        'The request timed out after 180s': GatewayFailureKind.timeout,
      };
      cases.forEach((message, expected) {
        expect(
          classifyFailureMessage(message, attempt: 1).kind,
          expected,
          reason: message,
        );
      });
    });

    test('an SSE-wrapped error frame still maps to a kind', () {
      const frame = 'data: {"error":{"message":"Service Unavailable",'
          '"type":"server_error"}}';
      final decoded = jsonDecode(frame.substring(6)) as Map<String, dynamic>;
      final failure = classifyFailureMessage(
        'Provider error 503: ${jsonEncode(decoded)}',
      );
      expect(failure.kind, GatewayFailureKind.unavailable);
    });
  });
}

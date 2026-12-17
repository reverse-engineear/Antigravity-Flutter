# Gateway Reliability Report

- Version: 0.10.0
- Scope: how the app behaves when the model provider is slow, rate limiting,
  down, returning garbage, asking the client to wait, or when the stream breaks
  mid-answer.
- Method: source review of `gateway.dart` and `resilient_llm.dart`, 17 tests in
  `test/gateway_test.dart` (one of which drives a real loopback HTTP server), a
  full-suite run, and a launch of the packaged binary.

## Model

Every provider call goes through `ResilientLlmClient`
(`lib/core/services/resilient_llm.dart`), which wraps the concrete client and
classifies failures with `lib/core/services/gateway.dart`:

| Kind | Trigger | Retried |
| --- | --- | --- |
| `rateLimit` | HTTP 429, or body matching "rate limit"/"too many requests"/"quota" | yes |
| `unavailable` | 502/503/504/529, "overloaded", "temporarily unavailable" | yes |
| `serverError` | any other 5xx | yes |
| `network` | `SocketException`, `HandshakeException`, DNS failure, "connection reset" | yes |
| `timeout` | no data for `attemptTimeout` | yes |
| `auth` | 401/403 | no |
| `badRequest` | 400/404/422 without context wording | no |
| `contextOverflow` | 400/413/422 body matching context-length wording | no (compaction is the user's move) |
| `cancelled` | the user pressed Stop | no |
| `truncated` | finish reason `length`/`max_tokens`/`max_output_tokens` | no |
| `unknown` | anything else | no |

The classification works from three inputs: the HTTP status and body
(`classifyHttpFailure`), an error message the concrete client already produced
(`classifyFailureMessage`, which recovers a status code from text), and a thrown
`Object` (`classifyThrown`). Status text is evidence, not control flow: the
`Error 503` wording is parsed only because the concrete clients use stable
prefixes.

## Implemented

**Bounded attempts.** `GatewayPolicy.maxAttempts` defaults to 4. Both the
one-shot `GatewayRetrier` and the streaming wrapper stop at that count; there is
no unbounded `while` loop anywhere in either path.

**Backoff.** `delayFor` computes `min(maxDelay, baseDelay * 2^(attempt-1))`,
multiplies by a jitter factor in `1 ± jitterRatio` (default ±30 %), applies a
200 ms floor for normal delays, and lets a server `Retry-After` win when it is
longer. The floor is `min(baseDelay, 200ms)` so a deliberately small base delay
(used by tests and by an operator who sets a short retry) is not inflated.

**Retry-After.** `parseRetryAfter` accepts delta-seconds and IMF-fixdate /
RFC 850 / asctime HTTP dates, clamps seconds to `0..3600`, clamps a date delta at
one hour, and returns `null` for garbage. A `Retry-After` longer than
`maxRetryAfter` (default 5 minutes) is **not** slept on: the request fails with
the provider's message instead of the app blocking for ten minutes or retrying
early against a provider that asked it to wait. This is enforced in both the
retrier and the streaming wrapper.

**Per-attempt timeout.** Every attempt is wrapped in
`operation.timeout(policy.attemptTimeout)` (default 3 minutes), so a socket that
opens and then goes silent still fails and becomes retryable.

**No replay after partial output.** The streaming wrapper tracks whether any
non-empty `LlmText` was emitted. A stream that failed after emitting text is
*not* replayed — replaying would duplicate the answer in the transcript and
double-bill tokens. The partial answer is kept and the failure is appended. A
retry is only possible when nothing was emitted and the failure is retryable.

**Truncated streams are not "success".** A `LlmDone` with a length-style finish
reason is surfaced as "The response ended before it was complete… send
'continue'", rather than silently accepting a cut-off answer.

**User-visible messages.** `GatewayFailure.userMessage` states what happened, how
many attempts were made, and what to do, and never includes a provider response
body (bodies can echo request material). `body` is kept for diagnostic logs but
is not put into the transcript.

**Model fallback is opt-in and narrow.** `AppState._runAgent` switches to
`settings.modelFallbackLabel` only when *all* of these hold: the turn failed, the
fallback has not already been used this turn, "allow model fallback" is enabled,
a fallback label is configured, the failure kind is retryable, and the fallback
model is different from the selected one. The user message `[Fallback] …` is
inserted so the transcript shows the switch. A fallback is never attempted for
an auth failure, a bad request or a context overflow.

**Retry events are visible.** `onRetry(failure, delay, attempt)` is wired in
`AppState`, so a retry shows in the run status instead of a silent stall.

## Automated-test verified

`test/gateway_test.dart` — 17 tests, all passing:

| Test | What it proves |
| --- | --- |
| grows exponentially and is capped | attempt 1..7 doubles and saturates at `maxDelay` |
| jitter stays inside the configured ratio | randomised delay stays within ±ratio |
| a long Retry-After wins over the computed delay | server value replaces the computed delay when larger |
| Retry-After accepts seconds and HTTP dates | both forms parse; garbage returns null |
| HTTP statuses map to recoverable and terminal kinds | 429/401/400/503/500 table |
| retryable kinds are exactly the transient ones | no accidental retry of auth/badRequest |
| user messages do not echo a response body | transcript message excludes the body |
| retries 503 twice then succeeds | 3 calls, success on the third |
| gives up after maxAttempts instead of looping forever | call count equals `maxAttempts` |
| does not retry an auth failure | 1 call |
| a Retry-After longer than the wait limit is not retried | 1 call, no long sleep |
| cancellation stops the loop | 1 call, `cancelled` kind |
| replays a stream that failed before emitting text | 2 attempts, one clean answer |
| does not replay after partial text | 1 attempt, partial answer preserved |
| reports a truncated response instead of treating it as complete | `truncated` failure + partial text |
| never exceeds maxAttempts | streaming wrapper respects the bound |
| **retries a 503 and streams the real reply over a socket** | real loopback `HttpServer`: two 503s with `Retry-After: 0`, then a real SSE stream; asserts 3 requests, `attempts == 3`, text `recovered`, no failure event |

The last test is a network integration test: a genuine socket, a genuine
`OpenAiClient`, a genuine SSE parse. It is the closest thing to a provider that
this environment can run.

The full suite (253 tests) passes with these paths in place, including
`test/streaming_test.dart` (12 tests) which exercises the concrete Gemini and
OpenAI clients against scripted HTTP servers.

## Runtime verified

- The packaged 0.10.0 binary starts and runs with the retrying client wired in:
  the release build launched under Xvfb mapped its window and produced no
  exception or unhandled error.
- A live provider call could **not** be made: this environment has no API key for
  a reachable endpoint and no outbound provider access. End-to-end verification
  against Gemini/OpenAI/DeepSeek servers is therefore not claimed.

**What was measured instead.** The retry machinery was run over a real loopback
socket (the test above) and the failure/status table was exercised directly.
That covers the code path the packaged app uses, minus the provider itself.

## Remaining limitations

- **No live-provider runtime evidence.** Classification tables are derived from
  provider documentation and stable error strings; a provider that changes its
  wording without changing its status code could land in `unknown` and not be
  retried (it would be surfaced immediately rather than silently retried).
- **Retry budget is per call, not per turn.** A turn with many tool steps can
  spend `maxAttempts` on each step; there is no global turn budget.
- **A long `Retry-After` ends the turn.** The app surfaces the provider's
  request rather than sleeping for minutes and blocking the UI; the user has to
  press retry later. That is deliberate but is a retry the user must perform.
- **Jitter uses `dart:math` `Random`**, not a cryptographic source. It only needs
  to desynchronise clients.
- **Fallback is one hop.** If the fallback model also fails, the turn fails; there
  is no chain of fallbacks.
- **No circuit breaker.** A provider that is down is retried on every user turn;
  nothing remembers "this provider failed twice a minute ago".
- **`attemptTimeout` bounds silence, not total wall time.** A provider that
  trickles one token every 2 minutes keeps each attempt alive up to 3 minutes of
  silence, and the total response can take long. The Stop button still works.
- **Streaming truncation detection depends on the finish reason.** A provider
  that ends the stream cleanly without a finish reason is treated as
  `unavailable` ("stream ended without a completion event"), which is retried
  only if nothing was emitted.

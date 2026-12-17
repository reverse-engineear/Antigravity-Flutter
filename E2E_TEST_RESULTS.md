# End-to-end test results

Five scenarios were driven through the real `DevPipeline` (the same engine the
app exposes as the development pipeline) against a real OpenAI-compatible model
gateway and real local commands. Nothing in this document is simulated: every
command below ran in this container, and the JSON reports quoted here are the
files the pipeline wrote.

| # | Scenario | Stack | Status | Wall clock | Repairs | Report |
| - | -------- | ----- | ------ | ---------- | ------- | ------ |
| 1 | Counter Android app | Java + Android Gradle | **Blocked** (no Android SDK/gradle in image) | 61 s to the blocked report | 0 | `/tmp/opencode/e2e_android/report.json` |
| 2 | Todo web app | React 18 + Vite + Express | **Verified** | 164.6 s | 0 | `/tmp/opencode/e2e/node_todo/report.json` |
| 3 | Counter desktop app | Flutter (Linux) | **Verified** | 190.4 s | 1 | `/tmp/opencode/e2e_flutter/report.json` |
| 4 | Word-count CLI | Python 3 (stdlib) | **Verified** | 129.5 s | 0 | `/tmp/opencode/e2e_python/report.json` |
| 5 | Calculator (4 agents) | Python 3 + unittest | **Verified** | 154.0 s | 0 | `/tmp/opencode/e2e_agents/runs.json` |

Driver commands:

```sh
dart run tool/pipeline_cli.dart --root /tmp/opencode/e2e/node_todo \
  --title "Todo web app" --platform node --brief "…" --out …/report.json

dart run tool/pipeline_cli.dart --root /tmp/opencode/e2e_flutter \
  --title Counter --platform flutter --brief "…" --out …/report.json

dart run tool/pipeline_cli.dart --root /tmp/opencode/e2e_python \
  --title "Wordcount CLI" --platform python --brief "…" --out …/report.json

dart run tool/agents_cli.dart --root /tmp/opencode/e2e_agents \
  --tasks /tmp/opencode/ma_tasks.json --out …/runs.json
```

## 1. Android (Java) — blocked by the environment, not by the pipeline

The pipeline planned and generated the project — manifest, layout, activity,
pure-Java `Counter` model, JUnit test, root and app gradle files — 8 files
across 3 tasks in 38 s, with no generation errors. It then failed at the first
command it could not run:

```text
dependencies  fail  0.1s   Install failed (exit 127)
build         fail  0.1s   /bin/sh: 1: gradle: not found
tests         fail  0.1s   /bin/sh: 1: gradle: not found
verification  fail  0.0s   Build failed (exit 127).
status failed · "Build or tests still fail after 1 repair attempt(s)."
```

This image has JDK 17 and an `adb` binary from a Termux tree, but no `gradle`,
no `sdkmanager`, no `aapt2`/`d8`, no `ANDROID_HOME`/`ANDROID_SDK_ROOT`, no
`android.jar` and no device:

```text
$ command -v gradle sdkmanager aapt2 d8   → (none)
$ echo $ANDROID_HOME $ANDROID_SDK_ROOT    → (empty) (empty)
$ javac -version                          → javac 17.0.21.0.3
$ adb devices                             → daemon error, no device
```

Gradle cannot be fetched: the network policy allows only the model gateway.

What could still be verified is the generated source itself:

```text
$ javac -d out app/src/main/java/com/example/counter/Counter.java   → exit 0
$ java -cp out Harness                                             → count=3
$ grep -c @Test app/src/test/java/com/example/counter/CounterTest.java → 2
```

So generation and pure-Java correctness are verified; the Android build,
instrumentation and emulator run are not. Report classification: **Blocked** —
the correct outcome. The pipeline does not claim success without a build.

## 2. React + Node — verified

Brief: React 18 + Vite frontend with add/list/delete, Express API backed by an
in-memory array, `npm run build`, Vitest + Supertest API tests.

```text
requirements     ok    3.4s
architecture     ok   39.2s   4 tasks · React 18, Vite, Express, Vitest, Supertest, ESM
decomposition    ok    0.0s   scaffold (4 files) → frontend (1) → backend (1) → tests (1)
delegation       ok   29.4s   7 files across 4 tasks
dependencies     ok   82.4s   npm install --no-audit --no-fund → exit 0
build            ok    3.3s   npm run build → exit 0
tests            ok    6.8s   npm test -- --run → exit 0
verification     ok    0.1s   Build, tests and 2 artifacts verified
delivery         ok    0.0s   report.md + report.json
status verified · 164.6 s · 0 repairs
```

Artifacts: `dist/index.html`, `dist/assets/index-ClJ_D-_7.js`.
Runtime probes against the built server (GET/POST/DELETE `/api/todos`) were
recorded in `/tmp/opencode/e2e/node_runtime.log`.

## 3. Flutter (Linux desktop) — verified after one autonomous repair

Brief: Material 3 counter screen with increment/decrement/reset, only the
Flutter SDK as a dependency, and a widget test that taps increment twice and
expects `2`.

The first test run failed for a real reason, and the pipeline diagnosed and
repaired it without intervention:

```text
build        ok   42.9s   flutter build linux --debug → exit 0
tests        fail 19.4s   Error: Couldn't resolve the package 'counter_app'
                          in 'package:counter_app/main.dart'
diagnosis    ok    0.1s   4 diagnostics, 2 files
fix          ok    4.1s   pubspec.yaml — "The test imports package:counter_app/main.dart,
                          but pubspec.yaml declares the package name as counter.
                          Renaming the package to counter_app resolves the package URI
                          and the CounterApp symbol lookup without touching the test
                          or app code."
build        ok   35.3s   flutter build linux --debug → exit 0
tests        ok   24.3s   flutter test → exit 0
verification ok    0.2s   33 artifacts verified
status verified · 190.4 s · 1 repair
```

Artifact proof: `build/linux/arm64/debug/bundle/counter` exists and the bundle
contains `lib/libapp.so`, `lib/libflutter_linux_gtk.so` and `data/icudtl.dat`.

## 4. Python — verified

Brief: `wordcount.py` with `count_words(text)` plus an argparse file reader,
`tests/test_wordcount.py` (unittest), README, stdlib-only requirements.

```text
requirements     ok    3.6s
architecture     ok   60.8s   3 tasks · Python 3.11+ stdlib
delegation       ok   58.7s   5 files across 3 tasks
dependencies     ok    3.7s   pip install -r requirements.txt → exit 0
build            ok    0.6s   python -m py_compile wordcount.py → exit 0
tests            ok    1.0s   python -m unittest -v → exit 0
verification     ok    0.7s   python wordcount.py /tmp/agy_smoke_input.txt → exit 0
status verified · 129.5 s · 0 repairs
```

The run command in the plan was `python wordcount.py path/to/file.txt`; the
pipeline substituted a generated fixture so the smoke check exercised the real
entry point. Sample of the generated function:

```python
WORD_RE = re.compile(r"[^\W_]+(?:['\u2019\-][^\W_]+)*", re.UNICODE)
```

## 5. Multi-agent calculator — verified

Four `SubagentRunner` children ran in parallel against one workspace, each told
to write exactly one file. The shared write registry recorded exclusive
ownership of all four paths:

```text
Core math module   done   4 steps   21.3s   calc/core.py
CLI front end      done  12 steps   51.9s   calc/cli.py
Unit tests         done   6 steps   29.5s   tests/test_core.py
Package docs       done  16 steps  154.0s   README.md
claimed: calc/core.py ← Core math module, calc/cli.py ← CLI front end,
         tests/test_core.py ← Unit tests, README.md ← Package docs
```

Independent verification of the produced code:

```text
$ python3 -m unittest discover -s tests -v   → Ran 22 tests … OK
$ python3 -m calc.cli add 2 3                → 5.0
$ python3 -m calc.cli divide 6 3             → 2.0
$ python3 -m calc.cli divide 1 0             → Error: cannot divide by zero (exit 2)
```

Details and the cancellation check are in `MULTI_AGENT_VALIDATION.md`.

## 6. MCP stdio server — verified

A stdio MCP server was added through **Settings → Plugins → Add MCP**, the agent
used it in a live turn, and the connection state was driven from the same page.

Handshake with the repo fixture (`test/fixtures/mcp_stdio_server.dart`, run by
the app as `dart …/mcp_stdio_server.dart`):

```text
initialize  → {"protocolVersion":"2025-06-18","serverInfo":{"name":"test-mcp"}}
tools/list  → echo, add, fail
```

The Plugins page reported `demo-mcp · Connected · 3 tools`; toggling the switch
showed `Connecting` (amber) and then `Disabled` (grey), and reconnecting the
slow fixture (`initialize` delayed 4 s) rendered `Connecting` for the duration
of the handshake:

```text
hello-mcp  /tmp/opencode/mcp-hello          ● Connected · 1 tools   [on]
demo-mcp   dart …/mcp_stdio_server.dart      ● Connected · 3 tools   [on]
slow-mcp   /tmp/opencode/mcp-slow           ● Connecting → Connected [on]
```

Live model turn (`deepseek/deepseek-v4.1-flash`), two MCP tools in parallel:

```text
mcp__demo-mcp__add   a: 2     → 5.5
mcp__demo-mcp__echo  text: parity → echo: parity
```

Both chips rendered with their arguments, green status dots and expandable
cards; the reply summarised the results in a table. No exceptions or layout
overflows were logged during the run. Turning the switch off removed the
server's tools from the tool list on the next reconcile; turning it back on
restored them. Rapidly toggling off→on exposed a race where the second sync
request was dropped (the row stayed `Disabled`); `McpManager.sync` now coalesces
requests that arrive mid-reconcile and `test/mcp_test.dart` covers it.

`flutter test` — 189 tests pass.

## Notes on the model gateway

The only reachable endpoint is a free-tier OpenAI-compatible gateway. During
these runs it intermittently returned 503s, empty streams and truncated
replies. That shaped three pipeline improvements that are now covered by tests:

- an explicit output budget (`max_tokens: 8192`) so multi-file JSON fits;
- plain-JSON error envelopes surfaced as provider errors instead of "empty
  reply";
- whole-reply JSON extraction, because generated READMEs contain code fences
  that previously hijacked fence-based extraction;
- empty files (`tests/__init__.py`) accepted as legitimate output.

Failed attempts before those fixes are not hidden: the Python scenario failed
three times (503 during requirements, missing README, missing
`tests/test_store.py`) and the Flutter scenario once (invalid JSON), and each
failure produced an accurate report with no success claim.

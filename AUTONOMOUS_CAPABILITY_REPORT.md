# Autonomous capability report

This report describes what the application can do unattended, how that was
proven, and where the line is. Capability levels used throughout:

| Level | Meaning |
| ----- | ------- |
| **Implemented** | Code path exists and is wired into the app; no independent proof yet. |
| **Automated-test verified** | A unit/widget test asserts the behaviour in `flutter test`. |
| **Runtime verified** | Executed for real in this environment: real model gateway, real commands, real files. |
| **Production ready** | Runtime verified *and* repeatable, with failure modes handled and no known environment gaps for that capability. |

## The autonomous loop

`DevPipeline` (`lib/core/services/pipeline.dart`) runs eleven stages:

```text
requirements → architecture → decomposition → delegation → dependencies
            → build → tests → diagnosis → fix → (rebuild → retest)*
            → verification → delivery
```

- **Requirements** turns a title + brief into goals and acceptance criteria.
- **Architecture** produces a stack, summary, dependency-ordered tasks and the
  install/build/test/run commands. Architecture and decomposition share one
  model round trip.
- **Delegation** asks for complete file bodies as JSON. A batch that comes back
  truncated or malformed is retried file-by-file, so one long file cannot sink
  a task. Empty files are accepted (package markers).
- **Dependencies/Build/Tests** are real shell commands in the workspace, with
  timeouts and captured output.
- **Diagnosis** parses compiler/test diagnostics into `file:line` records.
- **Fix** asks for complete replacement files for only the diagnosed files, then
  rebuilds and retests. The loop stops after `maxFixIterations` or when two
  consecutive rounds produce identical diagnostics (stagnation guard), so a
  bad plan cannot spin forever.
- **Verification** requires a passing build, passing tests, an artifact and a
  smoke command. A plan that says "No build step required" is treated as prose,
  not a command; a run command with a placeholder path gets a generated input
  fixture instead of failing.
- **Delivery** writes `.antigravity/pipeline/<id>/report.md` and `report.json`
  with per-stage durations, commands, exit codes, diagnostics, fixes and
  artifacts.

`report.status` is one of `verified`, `failed`, `blocked`, `cancelled`. The
CLI exits 0 only for `verified`.

## Evidence per capability

| Capability | Level | Evidence |
| ---------- | ----- | -------- |
| Requirement analysis | Runtime verified | 5 scenarios, each with goals + acceptance recorded in `report.json` |
| Architecture planning | Runtime verified | Node (4 tasks), Flutter (2), Python (3), Android (3) |
| Task decomposition + topological order | Runtime verified + unit tested | `test/pipeline_test.dart` ordering tests |
| Parallel delegation | Runtime verified | Node 7 files / 4 tasks in 29.4 s; Python 5 files / 3 tasks in 58.7 s |
| JSON repair and per-file fallback | Runtime verified + unit tested | Truncated batch test; Python run recovered `README.md` and `wordcount.py` individually |
| Empty-file generation | Runtime verified + unit tested | `tests/__init__.py` accepted after the fix (was a hard failure before) |
| Dependency installation | Runtime verified | `npm install` 82.4 s, `pip install -r requirements.txt` 3.7 s, `flutter pub get` 4.0 s |
| Build execution | Runtime verified (3 of 4 stacks) | `npm run build` 3.3 s; `flutter build linux --debug` 42.9 s; `python -m py_compile` 0.6 s; Android **blocked** (no gradle) |
| Automated testing | Runtime verified | `npm test -- --run` 6.8 s; `flutter test` 24.3 s after repair; `python -m unittest` 1.0 s; 22 unittest tests on the multi-agent output |
| Diagnosis | Runtime verified | Flutter run produced 4 diagnostics across 2 files |
| Autonomous repair | Runtime verified | Package-name mismatch fixed through `pubspec.yaml`, rebuild + retest green |
| Stagnation guard | Automated-test verified | `pipeline_test.dart` covers max-iterations and repeated diagnostics |
| Verification + artifacts | Runtime verified | 2 (Node), 33 (Flutter), 1 (Python) artifacts; failure when none exist |
| Delivery reports | Runtime verified | `.antigravity/pipeline/<id>/report.{md,json}` in every run |
| Cancellation | Runtime verified + unit tested | Pipeline cancels between stages; subagent CLI cancelled a live run at 3 s |
| Multi-agent delegation | Runtime verified | 4 concurrent agents, exclusive file ownership, 22 passing tests |
| Model transport resilience | Runtime verified | 4 attempts with backoff; plain-JSON error envelopes surfaced; `max_tokens` set so multi-file replies fit |
| Hub desktop UI | Runtime verified (visual) | Linux bundle launched under Xvfb, compared with the real 2.41.1 desktop agent captures |

## What the runs actually produced

- **React + Node**: a todo app whose `dist/` serves a React UI and an Express
  API; build and tests green in 164.6 s, zero repairs.
- **Flutter**: a counter desktop app; the first test run failed on a package
  name mismatch, the pipeline rewrote `pubspec.yaml`, rebuilt and passed in
  190.4 s.
- **Python**: a stdlib word-count CLI with unittest coverage; build, tests and
  a smoke run against a generated fixture all green in 129.5 s.
- **Android**: 8 generated files, pure-Java model compiles and runs (`count=3`),
  but no gradle/SDK in the image — reported as failed/blocked, not as success.
- **Multi-agent**: four agents produced a calculator package; independent
  `unittest` run: 22 tests OK.

Full transcripts: `E2E_TEST_RESULTS.md`, `MULTI_AGENT_VALIDATION.md`.

## Limits that are real

1. **Model gateway.** Only a free-tier OpenAI-compatible endpoint is reachable.
   It intermittently returns 503, empty streams and truncated replies. The
   retry/repair policy absorbs most of it; a run can still fail, and when it
   does the report says so.
2. **Android toolchain.** No gradle, SDK, `aapt2`, `d8`, emulator or device in
   this image, and the gateway is the only allowed network destination.
3. **Diagnosis scope.** The parser understands compiler-style output (Dart,
   Node, Python). A shell error such as `gradle: not found` yields
   "No actionable diagnostics", which is accurate but not useful for repair.
4. **No sandbox.** Commands run with the user's permissions; child agents share
   the workspace and file ownership is advisory.
5. **Artifact heuristics.** Artifacts are discovered from `dist/`, `build/`,
   `out/`, `coverage/`, known binary extensions and source entrypoints. A
   project with an unusual output directory can be reported as
   "no deliverable artifact" even though it built.

Each of these is a known gap, not a hidden one.

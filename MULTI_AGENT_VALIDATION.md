# Multi-agent validation

The app's multi-agent surface is `SubagentRunner`: a parent produces a task
list, each child gets its own conversation, a shared workspace and the same
tool registry the main agent uses (24 tool specs). Children can run in
parallel, report progress, and write through a shared `path -> agent` registry
so two agents cannot silently overwrite each other.

This document records what was exercised for real, what the tests assert, and
what remains unproven.

## 1. Four-agent build (runtime verified)

Driver: `dart run tool/agents_cli.dart --root /tmp/opencode/e2e_agents
--tasks /tmp/opencode/ma_tasks.json --out runs.json`.

Brief: a Python calculator split into four owned files, each child told to
write exactly one file, then read it back.

| Agent | File | Status | Steps | Time | Tools used |
| ----- | ---- | ------ | ----- | ---- | ---------- |
| Core math module | `calc/core.py` | done | 4 | 21.3 s | run_command, write_file, read_file, run_command |
| CLI front end | `calc/cli.py` | done | 12 | 51.9 s | list_dir, find, run_command, write_file, read_file, run_command |
| Unit tests | `tests/test_core.py` | done | 6 | 29.5 s | run_command, list_dir, write_file, read_file, run_command, read_file |
| Package docs | `README.md` | done | 16 | 154.0 s | run_command, list_dir, find, write_file, read_file |

Orchestration wall clock: **154.0 s** for four concurrent children
(`runs.json → elapsed_ms = 154006`). Every run ended in `done`; no child
exceeded the 16-step budget.

Ownership registry (from `runs.json`):

```json
{"calc/core.py":"Core math module",
 "calc/cli.py":"CLI front end",
 "tests/test_core.py":"Unit tests",
 "README.md":"Package docs"}
```

There are no duplicate claims, so the advisory collision warning never had to
fire. This is the intended outcome when a parent gives each child explicit
file ownership.

### Verification of the produced code (outside the agent loop)

```text
$ python3 -m unittest discover -s tests -v
Ran 22 tests in 0.005s
OK

$ python3 -m calc.cli add 2 3       → 5.0
$ python3 -m calc.cli divide 6 3    → 2.0
$ python3 -m calc.cli divide 1 0    → Error: cannot divide by zero   (exit 2)
```

The children also self-checked: each ran the test suite or the CLI through
`run_command` before finishing, which is why the CLI agent needed 12 steps.

## 2. Cancellation (runtime verified)

A single slow task was cancelled 3 s into its first model turn:

```text
$ dart run tool/agents_cli.dart --tasks cancel_tasks.json --cancel-after-ms 3000
Cancellation requested after 3000ms
[cancelled] Slow writer · 1 steps · 24s
```

The run stops at the next safe boundary (the in-flight request completes or
times out), the child is reported as `cancelled`, and the CLI exits non-zero so
a caller does not mistake it for success.

## 3. Automated coverage

`test/subagent_test.dart` covers the orchestration contract without a network:

- step budget enforcement (`maxSteps`) and depth limits;
- the cancellation predicate stopping the loop between steps;
- the write registry recording `path -> title` and warning a child that writes
  a path another agent already claimed;
- usage accounting forwarded to the parent;
- failure surfaced as a run error instead of an unhandled exception.

`flutter test` result: part of the 172-test suite (see
`BUILD_VERIFICATION_REPORT.md`).

## 4. What is not proven

- No scenario ran two agents against the *same* file on purpose; collision
  handling is unit-tested but not exercised by a live contradiction.
- Parallel children share one model gateway; under gateway flakiness a child
  can lose generation attempts. The retry policy absorbs most of it, but one
  Android scenario still exhausted its attempts (see `E2E_TEST_RESULTS.md`).
- There is no hard sandbox: children run commands with the user's permissions.
  File ownership is advisory, not enforced by the filesystem.

Classification: multi-agent delegation, progress reporting, cancellation and
ownership tracking are **Runtime verified**; enforced isolation is **Not
implemented**.

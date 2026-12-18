# Performance

This page records the benchmark harness and the numbers measured on the build
host, plus what is *not* measured yet.

## Benchmark harness (PERF-07)

`tool/benchmark.dart` runs eight pure-Dart core workloads on every CI analyze
job (`dart run tool/benchmark.dart --check`). Thresholds live in
`tool/benchmark_thresholds.json`; `--check` exits 1 when a case exceeds its
`maxMs` (a regression ratchet — lower a threshold when code gets faster; raise
it only with a note here). `--json PATH` writes the raw measurements.

The workloads cover per-turn hot paths: token estimation, redaction patterns +
literals, content secret scanning, unified diff for tool cards, tool-call
ordering/dedup, permission scoping, audit-trail recording with its 500-entry
cap, and cost/budget math.

## Measured numbers (PERF-08)

Host used for these numbers: Linux `6.17.0-6-PRoot-Distro`, 6 CPUs, arm64
container, Dart `3.15.0-253.0.dev`, `flutter test` release package build
`0.10.0` (2026-12-18). These are PRoot container numbers, not a mid-range
laptop or GPU desktop.

| Case | Workload | Measured | Threshold (`maxMs`) |
| --- | --- | ---: | ---: |
| `estimate_tokens` | `estimateTokens` over 2000 × 2 KB strings | 2 ms | 208 ms |
| `redact_text` | `Redactor` patterns + literals over 150 × 8 KB log text | 261 ms | 1244 ms |
| `secret_scan` | `SecretScan.scan` over 100 × 4 KB files with 4 secrets | 255 ms | 1220 ms |
| `unified_diff` | `unifiedDiff` over 120 × 1200-line files, 19 changed lines | 150 ms | 800 ms |
| `order_tool_calls` | `orderToolCalls` over 1200 batches of 24 calls with duplicates | 49 ms | 396 ms |
| `scope_for_tool` | `scopeForTool` over 60 000 calls | 154 ms | 816 ms |
| `audit_trail` | `PermissionStore.record` over 8000 events (500-entry cap) | 365 ms | 1660 ms |
| `cost_math` | `costOf` + `evaluateBudgetAlerts` over 25 000 turns | 87 ms | 548 ms |

Total harness runtime is about 1.5 s. Throughput implied by the results (for
example `estimate_tokens` ≈ 2 000 calls in 2 ms) is comfortably inside a single
frame budget for the per-turn use of these helpers; the audit trail at ~45 µs
per event is dominated by `Redactor` on the reason string, which is the
intended safety cost.

To re-measure:

```bash
dart run tool/benchmark.dart --json /tmp/bench.json
dart run tool/benchmark.dart --check
```

## Other budgets

- Build artifacts: Linux release tarball 11.8 MB, `.deb` 11.5 MB, SBOM ~36 KB
  (see `RELEASE_READINESS.md`).
- Test suite: 706 tests; `flutter test` completes on the host in a few minutes
  (most time is widget-test warm-up, not assertions).

## Not measured yet

PERF-01 (cold start < 2 s to first frame on a mid-range laptop), PERF-02 (idle
CPU/memory, no background polling when unfocused), PERF-03 (100k-file repo
index/UI), PERF-04 (60 fps streaming under token flood with virtualized
transcript), PERF-05 (long-session memory ceiling), and PERF-06 (battery/thermal
on laptops) need a real desktop session and hardware instrumentation. They stay
open in `task.md` rather than being inferred from these microbenchmarks.

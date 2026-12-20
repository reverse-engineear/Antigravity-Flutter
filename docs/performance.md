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

## Startup and idle probes (PERF-01/02)

`tool/perf_probe.dart` launches the release bundle on a dedicated Xvfb display
with a temporary data directory and `ANTIGRAVITY_STARTUP_MARKER` set, measures
wall-clock time from process launch to the first-frame marker written by
`StartupTrace.recordFirstFrame()`, then samples `/proc/<pid>/stat` and
`/proc/<pid>/status` over a 5 s idle window after a 10 s engine/shader warm-up.

Host used: Windows 11 Pro 22H2 (x64), Flutter 3.47.6, Dart 3.13.5, release
Windows executable, 2026-12-20. Measured with the same
`ANTIGRAVITY_STARTUP_MARKER` mechanism, timing process launch (`Start-Process`)
to `firstFrameEpochMs` in the marker file over three launches.

| Metric                                    |       Run 1 |       Run 2 |       Run 3 |  Budget |
|-------------------------------------------|------------:|------------:|------------:|--------:|
| Cold start (process launch → first frame) | **1837 ms** | **1683 ms** | **1679 ms** | 2000 ms |
| In-Dart `main()` → first frame            |   **14 ms** |    **8 ms** |    **8 ms** |       — |

All three runs are inside the `< 2 s` target; the Windows CI launch smoke job
in `.github/workflows/ci.yml` writes the marker and fails if `startupMs > 2000`.
PERF-01 is closed on this host.

## Container startup probe (Linux, earlier)

Host used: Linux `6.17.0-6-PRoot-Distro`, 6 CPUs, arm64 container, no GPU
(llvmpipe software rendering), 2026-12-19. These are PRoot container numbers,
not a mid-range laptop.

| Metric | Measured | Container budget |
| --- | ---: | ---: |
| Cold start (process launch → first frame) | **2135 ms** | 2000 ms (target `< 2 s` on a mid-range machine) |
| In-Dart `main()` → first frame | **260 ms** | — |
| Idle CPU over 5 s (after warm-up) | **0.0 %** | ≤ 5 % |
| Idle RSS (app process) | **259 268 KB (~253 MiB)** | ≤ 600 MB |

The PRoot container's Flutter/GTK start-up alone takes ~1.9 s under emulation,
which is why that host missed the budget; the Windows host above meets it.

Idle polling is suppressed when the window is not active: `AppActivity` is
updated from the app lifecycle observer and guards the 30 s schedule timer,
browser/computer panel refresh timers and the working-dot animation; the idle
probe measured 0 CPU ticks in its 5 s settled window.

## Large-repository probe (PERF-03)

`tool/large_repo_probe.dart --files 100000 --check` creates a synthetic
100 000-file, 1000-directory repository and measures the bounded UI tree,
workspace search and repository map. On the same PRoot container:

| Operation | Measured | Budget |
| --- | ---: | ---: |
| Bounded tree open (`maxEntries: 1200`) | **765 ms** | 2000 ms |
| Bounded search (scans 4000 files, truncates) | **7126 ms** | 10000 ms |
| Repo-map full refresh (400-file cap) | **2526 ms** | 6000 ms |
| Repo-map incremental refresh (400 reused, 0 re-parsed) | **2087 ms** | 5000 ms |

`buildWorkspaceTree` now uses bounded synchronous directory listing and
`searchWorkspace` uses an iterative bounded walk with synchronous file reads so
the 100k-file tree is never fully traversed; `RepoMap` keeps its 400-file cap
and content-hash reuse. On this container file I/O is slow (a plain
`readAsStringSync` of 400 tiny files takes ~0.5 s), which explains the search
and map numbers; the budgets are loose container ratchets, not laptop claims.

## Streaming and long-session caps (PERF-04/05)

- **PERF-04:** both transcripts (`HubHome._Thread` and `ChatView`) use
  `ListView.builder`, so only visible assistant/tool cards are built.
  Streaming token/thinking updates go through `_notifyThrottled()` (55 ms
  coalescing). `test/performance_budget_test.dart` floods 400 text chunks and
  asserts the full text arrives with fewer than 100 notifications, and mounts a
  1000-message conversation with 1000 tool calls while asserting fewer than 30
  `MarkdownBody` widgets are built. GPU frame pacing under a 60 fps display is
  not measured on this software-rendered container.
- **PERF-05:** persistence caps are enforced and covered by the same test:
  `RunStore.maxRuns = 20` (tool output clipped to 800 chars), artifacts capped
  at 200 with pinned entries preserved, checkpoints pruned to 30 / 4 MB, tool
  output clipped to 24 KB, plus existing subagent/job/browser-console caps and
  context compaction. Idle app RSS measured 259 268 KB; a long-session desktop
  soak is not available on this host.

## Other budgets

- Build artifacts: Linux release tarball 11.8 MB, `.deb` 11.5 MB, SBOM ~36 KB
  (see `RELEASE_READINESS.md`).
- Test suite: 767 tests; `flutter test` completes on the host in a few minutes
  (most time is widget-test warm-up, not assertions).

## Not measured yet

PERF-01's `< 2 s` cold-start target on a mid-range machine/CI, and PERF-06
(battery/thermal on laptops) need a real desktop/CI runner and hardware
instrumentation; they remain open or partial in `task.md`.

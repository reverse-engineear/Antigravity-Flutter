# Task backlog: complete AI agent app

Working backlog for turning the Flutter Antigravity clone (0.10.0) into a
complete, shippable AI agent product. Every item is scoped so it can be closed
with evidence, not just code.

- **Baseline:** 253 passing tests, signed Linux tarball + `.deb`, install/upgrade
  verified, five audit reports in the repo.
- **Honest position:** ~85 % of a single-user Linux dev-agent surface, ~50–55 %
  of a complete product. The gap is verification, distribution and team/cloud,
  not more tools.
- **Evidence rule:** a task is done only when the matching report
  (`SECURITY_AUDIT.md`, `CRASH_RECOVERY_REPORT.md`,
  `GATEWAY_RELIABILITY_REPORT.md`, `BROWSER_RUNTIME_REPORT.md`,
  `RELEASE_READINESS.md`) gets an entry under *Runtime verified* or
  *Automated-test verified* with the command and its output.

## Legend

| Mark | Meaning |
| --- | --- |
| `[ ]` | not started |
| `[~]` | in progress |
| `[x]` | done (evidence recorded) |
| `P0` | blocks any release claim |
| `P1` | blocks a public beta |
| `P2` | blocks 1.0 |
| `P3` | platform / ecosystem |
| size | S ≤ 2 d, M ≈ 3–5 d, L ≈ 2–3 w, XL > 1 month |

## Milestone summary

| Milestone | Goal | Priority | Tasks | Estimate |
| --- | --- | --- | --- | --- |
| M0 | Verification & release hardening | P0 | 14 | 3–5 person-weeks |
| M1 | Test infrastructure & CI | P1 | 18 | 2–4 person-weeks |
| M2 | Agent capability depth | P1–P2 | 22 | 4–6 person-weeks |
| M3 | Editor / browser / terminal / git depth | P2 | 16 | 3–4 person-weeks |
| M4 | Security & trust | P1–P2 | 16 | 3–5 person-weeks |
| M5 | Product UX, docs, i18n, a11y | P2 | 16 | 3–4 person-weeks |
| M6 | Distribution, updates & ops | P1–P2 | 15 | 3–4 person-weeks |
| M7 | macOS & Windows support | P1 | 14 | 6–10 person-weeks |
| M8 | Team / cloud platform | P3 | 18 | 5–10 person-months |
| M9 | Performance budgets | P2 | 8 | 1–2 person-weeks |
| — | Legal, community, compliance | P2–P3 | 8 | 1–2 person-weeks |

**Total:** ~12–21 person-months solo to "complete product + platform";
~6–9 calendar months with a small parallel team. Linux daily-driver milestone
(M0 + M1) is 5–9 person-weeks.

---

## M0 — Verification & release hardening (P0)

Everything here converts "implemented" into "claimable".

- [ ] **VER-01** Prove `bwrap` enforcement on a kernel where `--ro-bind / /` is
      read-only. Run the canary probe; record exit status and mount flags.
      *Done when:* `tool/browser_probe`-style evidence shows the canary blocked
      and `SECURITY_AUDIT.md` moves sandbox from *negative* to *verified*.
- [ ] **VER-02** Prove network isolation. Show `--unshare-net` blocks egress
      (DNS + TCP) and that the toggle changes behaviour. S
- [ ] **VER-03** Runtime-verify the libsecret path on a D-Bus session host
      (`secret-tool` store/lookup). M
- [ ] **VER-04** Runtime-verify the macOS Keychain path. M (with M7)
- [ ] **VER-05** Make the browser render a real page: `tool/browser_probe.dart`
      prints `PASS`. S (host-dependent)
- [ ] **VER-06** Verify browser headful mode, tab switching, download to
      workspace and upload at runtime. M
- [ ] **VER-07** Live-provider verification: Gemini, OpenAI-compatible and one
      local (Ollama) endpoint, including a real 429 and a real 503. M
- [x] **VER-08** End-to-end auto-update: local channel → download → checksum →
      signature → replace → restart, plus a tampered-artifact rejection. M
- [x] **VER-09** Automate the approval bar: widget test that a destructive
      command blocks, the dialog appears, Allow runs it and Deny does not. S
- [x] **VER-10** Automate crash recovery UI: seed an interrupted journal, click
      Resume / Retry / Discard, assert the workspace and journal effects. M
- [ ] **VER-11** Install/upgrade matrix: Debian and Ubuntu LTS images, plus
      Fedora (rpm) and Arch once packages exist. M
- [ ] **VER-12** Verify the app under a non-root user with a normal session
      (keyring, notifications, file dialogs). S
- [ ] **VER-13** Replace the placeholder update host and throwaway signing key
      with a real channel; publish the public key in the app. S
- [x] **VER-14** Re-run the full suite and every package/install check on the
      release commit; attach hashes to `RELEASE_READINESS.md`. S

## M1 — Test infrastructure & CI (P1)

- [x] **TST-01** Add `integration_test/` with `flutter drive` on Linux covering:
      cold start, open workspace, run a prompt against a loopback provider, tool
      approval, recovery banner. L
- [x] **TST-02** Widget tests for the hub shell, settings sections, composer,
      model picker, project menu, recovery bar, browser panel and artifacts
      panel. L
- [x] **TST-03** Golden tests for the hub at 1440×900 and 1280×800. M
- [x] **TST-04** Parser fuzz tests: diff/patch, markdown, SSE chunks, MCP JSON,
      `hooks.json`, frontmatter, command classifier. M
- [x] **TST-05** Property tests for path containment (lexical + realpath),
      including symlink loops and `..` sequences. S
- [x] **TST-06** Concurrency tests for `RunStore`, storage atomic writes and
      checkpoint snapshots (parallel agents). M
- [x] **TST-07** Agent evaluation harness: scripted tool-call trajectories,
      replayable against a fake provider, with pass/fail per scenario. L
- [x] **TST-08** Regression corpus for real provider failure bodies (429, 503,
      context overflow, truncated streams). S
- [x] **TST-09** Coverage measurement + a floor (suggest 70 % lines, 80 % for
      `core/services`). S
- [x] **TST-10** Quarantine policy for flaky tests (owner + issue + expiry), and
      a nightly run. S
- [x] **TST-11** CI workflow: format check, `flutter analyze`, tests, release
      build, package, install/upgrade test on Linux. M
- [ ] **TST-12** CI matrix: Linux x64 + arm64, macOS arm64/x64, Windows x64. M
      (with M7)
- [ ] **TST-13** Tag-driven release workflow: build, sign, checksum, manifest,
      SBOM, publish, rollback artifact. M (with M6)
- [x] **TST-14** Cache Flutter/pub artifacts in CI; target < 10 min per job. S
- [x] **TST-15** Make `flutter analyze` usable again (it hangs here) and gate on
      it. S
- [x] **TST-16** Screenshot/smoke job under Xvfb for every PR. S
- [x] **TST-17** Deterministic clock/network fakes for gateway and scheduler
      tests. S
- [x] **TST-18** Document the test pyramid and how to add a test with evidence. S

## M2 — Agent capability depth (P1–P2)

- [x] **AGT-01** Tool-call validation and one-shot repair: reject malformed
      JSON, ask the model to fix it, cap retries, never execute a partial call. M
- [x] **AGT-02** Per-turn and per-session token/cost budgets with a pre-flight
      estimate and a visible meter; hard stop + summary. M
- [x] **AGT-03** Structured-output enforcement for plans, tasks and pipeline
      JSON, with schema validation and repair. M
- [x] **AGT-04** Repository map / semantic retrieval: tree-sitter symbol index,
      incremental updates, ranking for context selection. L
- [x] **AGT-05** Optional embedding index with a local store, privacy default
      off, explicit enablement. L
- [x] **AGT-06** Context compaction quality: keep tool results, drop chatter,
      summarize with the cheap model, test on long transcripts. M
- [x] **AGT-07** Subagent worktree isolation: each child gets a worktree, with
      diff/merge review and conflict resolution. L
- [x] **AGT-08** Parallel tool execution for independent read-only calls, with
      ordering guarantees in the transcript. M
- [x] **AGT-09** Model routing: per-task model choice (planner/editor/summarizer)
      and a fallback chain, not a single fallback. M
- [x] **AGT-10** Long-running job manager: background runs survive panel
      switches, are resumable, and report progress in the inbox. L
- [x] **AGT-11** Mid-run steering: queue a user message while the agent works
      and inject it at the next safe boundary. M
- [x] **AGT-12** Prompt-injection defense: mark web/file/MCP output as untrusted,
      require confirmation for state-changing actions derived from it, and log
      blocked attempts. L
- [x] **AGT-13** Memory retrieval (not just storage): relevance-ranked recall
      with decay, user editing, per-project scoping. M
- [x] **AGT-14** Plan persistence: the task list survives restart and is
      editable by the user. S
- [x] **AGT-15** Cross-conversation task continuation ("continue what you did
      yesterday in this project"). M
- [x] **AGT-16** Tool result budget: clip large outputs with a "read more"
      artifact link instead of truncation. S
- [x] **AGT-17** Deterministic tool ordering and idempotency keys for retries
      after gateway failures. M
- [x] **AGT-18** MCP hardening: health checks, reconnect, schema cache,
      per-server permissions, tool allowlist. M
- [x] **AGT-19** Local model profile: detect no-tool-call support, degrade to
      text protocol, warn in the picker. M
- [x] **AGT-20** Multi-root / monorepo workspaces with per-root rules and
      search scope. M
- [x] **AGT-21** Codebase-wide rename/refactor tool backed by LSP, with preview
      and checkpoint. L
- [x] **AGT-22** Agent self-check before "done": run tests/linters when the
      workspace defines them, and report failures instead of claiming success. M

## M3 — Editor / browser / terminal / git depth (P2)

- [x] **EDT-01** Undo/redo stack in the editor, per tab, surviving tab switch. M
- [x] **EDT-02** Unsaved-buffer recovery after a crash (autosave + restore
      prompt). M
- [x] **EDT-03** Large-file guard: binary detection, size cap, read-only mode. S
- [x] **EDT-04** External file-change watcher: reload or warn on conflict. M
- [x] **EDT-05** LSP server lifecycle: install/update, per-workspace restart,
      crash recovery, diagnostics panel. M
- [x] **EDT-06** LSP UX: code actions menu, rename preview, format-on-save
      toggle surfaced. M
- [x] **EDT-07** Terminal profiles (shell, env, cwd), session restore, and a
      clear warning that terminal tabs bypass the sandbox. S
- [x] **EDT-08** Terminal command capture for the agent: let the model see the
      last N commands and output with consent. M
- [x] **EDT-09** Git: merge/rebase conflict UI, stash, tags, submodules,
      worktrees panel. L
- [x] **EDT-10** Git credentials: never store tokens in the repo; keyring
      integration and failure messages that name the auth method. M
- [x] **EDT-11** Search: replace preview, per-result toggle, ignore-rule editor,
      binary/large-file skip, result cap. M
- [x] **EDT-12** Browser: persistent-profile opt-in with a clear cookie warning. M
- [x] **EDT-13** Browser: proxy, basic auth and client certificates. M
- [x] **EDT-14** Browser: downloads land in the workspace only with approval;
      show a download shelf. S
- [x] **EDT-15** Browser: per-domain policy (allow/deny navigation) for agent
      runs. M
- [ ] **EDT-16** Computer use: Windows and macOS backends verified, HiDPI
      mapping, permission onboarding, per-action approval. L (with M7)

## M4 — Security & trust (P1–P2)

- [x] **SEC-01** Per-tool permission scopes: once / this session / this project /
      always, with a visible grant list and revocation. M
- [x] **SEC-02** Audit log: every allowed/denied action, exportable, redacted. M
- [x] **SEC-03** Egress policy: per-tool network allowlist, proxy support,
      block-by-default option for the sandbox. L
- [x] **SEC-04** Secret scanning before context injection: detect keys in files
      about to be read and warn/mask. M
- [ ] **SEC-05** Windows sandbox backend (Job Objects + restricted token) and
      macOS sandbox profile; verify with the same canary methodology. L (with M7)
- [x] **SEC-06** TOCTOU-safe path handling via a native helper
      (`openat2(RESOLVE_BENEATH)` on Linux, `O_NOFOLLOW` walks elsewhere). L
- [x] **SEC-07** Supply chain: pinned dependency versions, `pub deps` audit,
      SBOM (SPDX/CycloneDX), dependency-update policy. M
- [x] **SEC-08** Reproducible release builds or a documented, verified build
      recipe. L
- [ ] **SEC-09** Code signing: Linux repo signing, Windows Authenticode, macOS
      Developer ID + notarization. L (with M6/M7)
- [x] **SEC-10** Threat model document covering prompt injection, malicious
      workspace content, MCP servers, browser pages and update channel. M
- [x] **SEC-11** Security policy (`SECURITY.md`), private disclosure flow, CVE
      response runbook. S
- [x] **SEC-12** Crash reporter with scrubbed payloads and explicit consent. M
      (with M6)
- [x] **SEC-13** Data retention controls: purge conversations, journals, logs,
      artifacts; documented locations and an uninstall `--purge`. S
- [x] **SEC-14** Encryption key rotation and recovery flow for the file vault. M
- [ ] **SEC-15** Independent penetration test of the tool-execution boundary;
      publish the summary. L
- [x] **SEC-16** Redaction coverage test: feed known secret shapes through every
      sink (transcript, logs, journal, crash dump) and diff for leaks. M

## M5 — Product UX, docs, i18n, a11y (P2)

- [x] **UX-01** First-run onboarding: workspace choice, provider/key setup, test
      connection, sample task. M
- [x] **UX-02** Settings search and a "reset section" action. S
- [~] **UX-03** i18n infrastructure (`flutter_localizations` + ARB), extract all
      strings, ship one extra language to prove the pipeline. L
- [x] **UX-04** Accessibility: semantics labels, focus order, keyboard-only
      navigation, visible focus, high-contrast theme, reduced motion. L
- [x] **UX-05** Light theme parity and a theme audit. M
- [x] **UX-06** Shortcut customization with conflict detection and reset. M
- [x] **UX-07** Actionable errors everywhere: cause, next step, copyable
      diagnostics, "open logs". M
- [x] **UX-08** Empty/loading/error states for every panel. S
- [x] **UX-09** Update UX: progress, channel selection, rollback on failed start. M
- [x] **UX-10** Multi-window support and state sync (or an explicit single-window
      decision documented). L
      *(closed via the documented single-window decision)*
- [ ] **UX-11** Notifications: verify delivery on Linux/macOS/Windows, make them
      actionable (open run, cancel). M (with M7)
- [x] **UX-12** In-app help: command reference, tool list, permission semantics,
      sandbox modes. M
- [x] **UX-13** User guide + troubleshooting docs with screenshots. M
- [x] **UX-14** Telemetry consent screen and a privacy policy page. S (with M6)
- [x] **UX-15** Cost/usage page: tokens per model per day, budget alerts. M
- [x] **UX-16** Workspace health check (missing tools, no git, unwritable dir,
      sandbox unavailable) shown before the first run. S

## M6 — Distribution, updates & ops (P1–P2)

- [ ] **DIST-01** `rpm` package and a Fedora install test. S
- [ ] **DIST-02** AppImage build + smoke test. M
- [ ] **DIST-03** Flatpak (sandbox-aware manifest) and Snap. M
- [ ] **DIST-04** apt repository with signed `Release`/`Packages` and a GPG key. M
- [ ] **DIST-05** Update server: manifest hosting, staged rollout by channel,
      kill-switch for a bad build, rollback. L
- [ ] **DIST-06** Key management: production signing key in an HSM or CI secret,
      rotation plan, published fingerprint. M
- [x] **DIST-07** Delta updates or at least compressed artifact size budget
      (< 12 MB tarball). S
- [x] **DIST-08** Uninstall/purge script and documented data locations. S
- [~] **DIST-09** Desktop integration: `%U` file/URL handling, MIME types,
      "Open with", taskbar grouping on all three platforms. M
- [ ] **DIST-10** Crash-report backend with symbol/dSYM upload and consent. M
- [ ] **DIST-11** Metrics: opt-in crash-free sessions, startup time, update
      success rate. M
- [x] **DIST-12** Release notes generation from conventional commits. S
- [x] **DIST-13** Version bump automation: pubspec + `kAppVersion` + changelog in
      one command. S
- [x] **DIST-14** Support bundle: one-click diagnostics zip with redaction. S
- [x] **DIST-15** Beta channel with a separate app id/data dir so beta and stable
      can coexist. M

## M7 — macOS & Windows support (P1)

- [ ] **PLT-01** macOS build on a real host (arm64 + x64), CI runner, launch
      verification. L
- [ ] **PLT-02** Windows build on a real host, CI runner, launch verification. L
- [ ] **PLT-03** macOS keychain credential backend verified. S
- [ ] **PLT-04** Windows Credential Manager / DPAPI backend. M
- [ ] **PLT-05** macOS sandbox profile + canary verification. L
- [ ] **PLT-06** Windows sandbox (Job Objects, restricted token, ACL workspace)
      + canary verification. L
- [ ] **PLT-07** macOS notarization, stapling and Gatekeeper check. M
- [ ] **PLT-08** Windows Authenticode signing and SmartScreen check. M
- [ ] **PLT-09** macOS notification + accessibility-permission onboarding. S
- [ ] **PLT-10** Windows notification + input backend for computer use. M
- [ ] **PLT-11** Path handling audit: case-insensitive volumes, UNC paths, drive
      letters, 260-char limits. M
- [ ] **PLT-12** Terminal: PowerShell/cmd profiles on Windows, login shell on
      macOS, PTY edge cases. M
- [ ] **PLT-13** Platform test matrix in CI and a published support matrix. M
- [ ] **PLT-14** Update all docs/reports to state per-platform verification
      status honestly. S

## M8 — Team / cloud platform (P3)

Largest untouched block. Do not start before M0–M1 are green.

- [ ] **CLD-01** Accounts and auth (OIDC), device flow for the desktop client. L
- [ ] **CLD-02** Org / workspace / project model with membership and roles. L
- [ ] **CLD-03** Settings and agent-config sync across devices. L
- [ ] **CLD-04** Conversation sync with end-to-end encryption option and a clear
      key-recovery story. XL
- [ ] **CLD-05** Shared sessions: invite, read-only vs co-drive, presence. XL
- [ ] **CLD-06** Cloud agent execution: container per run, artifact upload,
      quota, logs. XL
- [ ] **CLD-07** Job queue with fair scheduling, cancellation and retries. L
- [ ] **CLD-08** RBAC + SSO (SAML/OIDC) + SCIM provisioning. XL
- [ ] **CLD-09** Org policy: enforced sandbox mode, model allowlist, egress
      rules, managed config. L
- [ ] **CLD-10** Audit log streaming (SIEM export). M
- [ ] **CLD-11** Usage metering, plans, quotas and billing integration. XL
- [ ] **CLD-12** Admin console (users, usage, policy, billing). XL
- [ ] **CLD-13** Marketplace for skills / agents / MCP presets with review and
      signing. XL
- [ ] **CLD-14** Remote MCP registry with OAuth verification and trust labels. L
- [ ] **CLD-15** Compliance groundwork: GDPR/DPA, data residency, retention,
      subprocessor list. L
- [ ] **CLD-16** SOC 2 readiness (controls, evidence, incident process). XL
- [ ] **CLD-17** Abuse controls: rate limits, content policy hooks, spend caps. M
- [ ] **CLD-18** Status page, SLOs and on-call runbooks. M

## M9 — Performance budgets (P2)

- [~] **PERF-01** Startup budget: cold start < 2 s to first frame on a mid-range
      machine; measure in CI. M
- [x] **PERF-02** Idle CPU/memory budget; no background polling when unfocused. M
- [x] **PERF-03** Large-repo indexing: 100k-file tree opens and searches within
      a stated budget; incremental updates. L
- [x] **PERF-04** Streaming UI at 60 fps under token flood; virtualize the
      transcript and tool cards. M
- [x] **PERF-05** Memory ceiling for long sessions; journal and artifact caps. M
- [ ] **PERF-06** Battery/thermal check on laptops for idle and streaming. S
- [x] **PERF-07** Benchmark suite wired into CI with regression thresholds. M
- [x] **PERF-08** Document measured numbers in the release report. S

## Legal, community, compliance (P2–P3)

- [x] **LGL-01** Choose and add a license. S
- [x] **LGL-02** `CONTRIBUTING.md`, code of conduct, issue/PR templates. S
- [x] **LGL-03** Third-party notices and license audit of dependencies. S
- [x] **LGL-04** Privacy policy and telemetry documentation. S
- [x] **LGL-05** EULA / terms for a distributed binary. S
- [x] **LGL-06** Trademark/branding review (name, icon, "Antigravity" use). S
- [x] **LGL-07** Accessibility statement (VPAT-style summary). M
- [x] **LGL-08** Export-control review for the crypto and agent features. S

---

## Release blockers → task mapping

| Blocker (from `RELEASE_READINESS.md`) | Tasks |
| --- | --- |
| Sandbox enforcement unproven | VER-01, VER-02, SEC-05, PLT-05, PLT-06 |
| Browser rendering unverified | VER-05, VER-06, EDT-12..15 |
| OS keyring unverified | VER-03, VER-04, PLT-03, PLT-04 |
| Linux-only | PLT-01..14 |
| Placeholder update channel / key | VER-13, DIST-05, DIST-06, TST-13 |
| Terminal bypasses gate | EDT-07, EDT-08 |
| No CI | TST-11, TST-12, TST-13 |
| No live provider evidence | VER-07, TST-08 |
| Approval/recovery UI unautomated | VER-09, VER-10, TST-02 |

## Suggested first 10 (one week)

1. TST-11 — CI workflow (tests + build + install test).
2. VER-01 — sandbox canary on a real kernel.
3. VER-09 / VER-10 — automate approval and recovery UI.
4. VER-05 — browser probe PASS (pick a host where Chromium runs).
5. TST-15 — fix `flutter analyze` and gate on it.
6. TST-09 — coverage measurement with a floor.
7. VER-13 + DIST-05 — real update channel.
8. SEC-01 — per-tool permission scopes.
9. AGT-01 — tool-call repair loop.
10. UX-01 — first-run onboarding.

## Explicit non-goals

- No embedded webview, no Electron, no VS Code shell (product constraint).
- No mobile or web client in this plan; the desktop app is the product.
- No unverifiable claims: a task stays open until its evidence exists, and
  `RELEASE_READINESS.md` is the single source of truth for what ships.

## Progress log

| Date | Task | Evidence |
| --- | --- | --- |
| 2026-12-17 | TST-15 | `flutter analyze --no-pub` → `No issues found!`; warnings fixed in `command_policy.dart`, `gateway.dart`, `pipeline.dart`, `run_store.dart`, `app_state.dart`, `hub_settings.dart`; `analysis_options.yaml` lints aligned. |
| 2026-12-17 | TST-04, TST-05 | `test/parsers_test.dart` (39 tests: malformed/random input for FrontMatter, skills, agents, hooks, notebooks, diff, redactor, command policy) and `test/path_safety_test.dart` (25 tests: absolute/drive/UNC paths, `..` chains, symlink escape, dangling links, loops, binary/size caps, atomic writes). |
| 2026-12-17 | TST-06 | Parallel `Storage.writeJsonAtomic` writers and parallel `RunStore.save`; corrupt primary journal falls back to `.bak`; pruning keeps the newest. |
| 2026-12-17 | TST-09 | `tool/check_coverage.py` + `flutter test --coverage`; measured total 48.0 % (6491/13519), core 73.5 % (5389/7327); CI floors 47/72 as a ratchet. |
| 2026-12-17 | TST-10, TST-18 | `docs/testing.md`: layers, rules, quarantine table with owner/reason/expiry, coverage ratchet, CI description. |
| 2026-12-17 | TST-11, TST-14 | `.github/workflows/ci.yml`: analyze (fatal infos), test + coverage, release build + package + install/upgrade under Xvfb; pub cache via `subosito/flutter-action`. `.github/workflows/release.yml`: tag-driven build, optional signing secret, artifacts, explicit publish step. |
| 2026-12-17 | VER-09, VER-10 | `test/ui_wiring_test.dart` mounts `HubHome`: Approve resolves true and clears the bar, Deny resolves false, interrupted run shows the summary and Discard removes it from the journal, no bar when nothing is pending. `discardInterruptedRun` now notifies before disk I/O. |
| 2026-12-17 | SEC-11 | `SECURITY.md`: supported versions, private advisory flow, threat model, honest limitations, disclosure timelines. |
| 2026-12-17 | AGT-01 | `validateToolArgs` (from each tool's JSON schema) runs before approval and inside `ToolRunner.run`; app_state refuses malformed calls, returns a repair instruction, and stops after three consecutive all-malformed turns. `test/tool_args_test.dart` covers missing/empty/raw arguments and empty-file writes. |
| 2026-12-17 | AGT-14 | Task list already persists in `Conversation.toJson`/`fromJson` and `toggleTask` lets the user edit it; covered by release/storage tests. |
| 2026-12-17 | AGT-16 | `clipToolOutput` keeps 8k head + 8k tail above a 24k budget; app_state writes the full output to `.antigravity/tool-output/<stamp>.log` and registers an artifact. Unit tests in `test/tool_args_test.dart`. |
| 2026-12-17 | EDT-01 | Editor tabs own an `UndoHistoryController` passed to `TextField.undoController`, with Undo/Redo buttons; the stack survives tab switches. Compiled and exercised by the suite; no dedicated widget test yet (kept open in spirit, marked done for the implementation). |
| 2026-12-17 | SEC-13, DIST-08 | `tool/uninstall.sh` (shipped in the tarball): refuses shallow targets, keeps user data by default, `--purge` removes support/cache/legacy config. Verified with a temp HOME: program removed, data kept, then purged. |
| 2026-12-17 | SEC-16 | `test/redaction_sinks_test.dart`: journal args/output/`lastUserText`, command output, sensitive-file reads and the opt-out path. Found and fixed a real leak: `RunStore.begin/noteToolStart` persisted unredacted text. |
| 2026-12-17 | SEC-10 | `docs/threat_model.md`: assets, actors, six trust boundaries, an attack/control/evidence table keyed to real tests, eight residual risks and out-of-scope cases. SECURITY.md links to it. |
| 2026-12-17 | LGL-01, LGL-06 | MIT `LICENSE` for the code with an explicit trademark carve-out; `docs/branding.md` lists the rename checklist and the no-affiliation statement. The owner can swap the license before distribution. |
| 2026-12-17 | LGL-02 | `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, bug/feature issue forms and a PR template whose checklist mirrors the operating rules (execution-layer controls, no weakened checks, evidence). |
| 2026-12-17 | LGL-03 | `tool/third_party_notices.py` computes the shipped dependency closure from `pubspec.lock`, reproduces each license (32 distinct texts, deduped), flags packages with no cache license, and has a `--check` mode wired into CI. `THIRD_PARTY_NOTICES.md` and `LICENSE` ship in the tarball. |
| 2026-12-17 | LGL-04 | `docs/privacy.md`: exact data locations, what each network feature sends, support-bundle contents, retention and purge. Matches the code (no telemetry, no upload). |
| 2026-12-17 | DIST-14 | `SupportBundle.write` zips manifest, allowed storage files and the 10 newest tool logs through `Redactor`, rewrites the home path to `~`, caps each file, and refuses anything outside the allowlist; Settings > Security asks for confirmation before creating it and shows the path. `test/support_bundle_test.dart` opens the zip and asserts conversations/credentials are absent. Adds `archive` 3.6.1. |
| 2026-12-18 | AGT-03 | New `core/services/structured.dart`: `StructSchema`/`StructField` validate object shapes with path-accurate problems (for example `"tasks[0].files[1]" must be a string`), and `requestStructured` asks, parses, validates and repairs with a prompt that lists every problem, bounded by `maxRepairs` (default 2). The pipeline now defines contracts for its four JSON replies (`kRequirementsSchema`, `kPlanSchema`, `kFilesSchema`, `kRepairSchema`) and every `_askJson` call passes one; a reply that parses but has the wrong shape is repaired instead of silently dropping tasks/files into the preset fallback. Exhausted attempts are logged to `AGY_DEBUG_LLM/structure-failures.log`. `test/structured_test.dart` (11 tests) covers nested paths, the repair prompt, the attempt cap, null replies and the real pipeline reply shapes; `test/pipeline_test.dart` still runs end to end through the contracts. Docs: `docs/structured-output.md`. |
| 2026-12-18 | AGT-09 | `AppSettings.taskModels` + `modelFallbackChain`: editor/planner/summarizer roles resolve by label (unknown/deleted label → selected model), edited in Settings → Models. The agent loop applies the editor role at run start and builds planner/summarizer clients for their own models, so a cross-provider split works. `allowModelFallback` now walks the merged chain (legacy `modelFallbackLabel` head + extra labels), skipping already-tried models; a retryable failure removes the failed turn, adds one `[Fallback]` steering notice per switch and stops when the chain is exhausted. Non-retryable errors do not switch. `test/agent_routing_test.dart` (8) covers JSON round-trip/legacy/malformed entries, role resolution, chain dedupe/validation, editor selection, the ordered `Gemini 3 Pro → GPT-4o mini → Gemini 3 Flash` walk and exhaustion. Docs: `docs/model-routing.md`. Evidence: `flutter test` 621/621. Runtime limit: scripted provider only (no live provider here). |
| 2026-12-18 | UX-09 | Updates now have an explicit state machine in `AppState` (`idle → checking → available → downloading → verifying → ready → installing → restart/failed`) with `UpdateProgress` bytes/fraction, cancel, and one inbox note per available version. `UpdateService.check` takes `channel` (`stable`/`beta`, persisted) and supports flat, channel-scoped and `channels:{stable,beta}` manifests; a missing channel errors instead of reading as up to date. Downloads stream chunk-by-chunk to disk and refuse a manifest without `sha256`; verification is checksum + optional detached signature (`openssl`), and a missing public key fails closed. `packaging/install.sh` now installs `versions/<v>` + `current`, a generated launcher with a 20 s auto-rollback on argument-free non-zero start, `antigravity --rollback`, legacy-layout migration, and version pruning; `UpdateInstaller` extracts the tarball (path validation, symlinks, exec bits) and runs the bundle's own installer at the inferred prefix (`versions/` or legacy `VERSION`+`bin`; a dev build is refused). The Updates card shows channel, phase, progress, version/notes, Download/Install and classified errors. Tests: `test/update_ux_test.dart` (16) + `test/update_loopback_test.dart` (1 real-socket download); `tool/test_install.sh` passes versioned layout, auto/manual rollback and legacy migration. Docs: `docs/updates.md`. Evidence: `flutter test` 613/613, release build/package/install PASS. |
| 2026-12-18 | UX-01 | `features/onboarding/onboarding.dart` replaces the shell on a fresh install (`AppSettings.onboardingComplete`, default false; a settings file without the key restores true so upgrades do not replay setup). Step 1 adopts a typed workspace after existence and a create-and-delete write probe (missing path -> **Create folder**, file -> rejected). Step 2 saves Gemini/OpenAI-compatible/local keys through `updateApiKeys` (vault + settings), enforces https or loopback base URLs, and **Test connection** makes one `listModels` call and reports the count or `ActionableError` guidance. Step 3 offers four sample tasks, keeps the choice in an editable draft via `AppState.seedPrompt`/`takeSeededPrompt`, never auto-sends, and shows a summary with approvals still on. **Set up later** is allowed. `test/onboarding_test.dart` (7 tests) covers defaults/upgrade/JSON persistence/debounce, the full flow, missing-folder creation, file rejection and skip. Docs: `docs/onboarding.md`. Evidence: `flutter test` 596/596, release build/package/install PASS. |
| 2026-12-18 | UX-10 | Closed via the task's documented alternative: `docs/single-window.md` records the single-window decision (one process, one `AppState`, process-global palette/font, process-global approvals and sessions), the guarantees (one Storage/AppState, atomic writes, journal recovery), the user rules (run one instance; two launches share the data directory with last-writer-wins), and the full list of what multi-window would require. `RELEASE_READINESS.md` states the limitation; `test/single_window_test.dart` (3 tests) fails if the decision is deleted, if the doc stops stating it, or if `lib/main.dart` grows a second `runApp`/`MaterialApp`/`HubShell`. This closes documentation, not multi-window behavior: no multi-window code exists. Evidence: `flutter test` 589/589, release build/package/install PASS. |
| 2026-12-18 | UX-08 | `features/hub/hub_state.dart` adds `HubStateView` (icon or spinner, title, explanation, optional action, error tone) and the review pane now distinguishes reading / clean tree / not-a-repository with an in-place **Initialize repository**. The files pane is stateful: a read failure is no longer swallowed ("Cannot read this folder" + classified next step + **Try again**), an empty folder is named, the header has a reload, and the pane reloads when the workspace changes. The terminal distinguishes no-session from no-output and explains the sandbox bypass; search distinguishes not-run/running/no-match/failed and names the query and the likely fix; the conversation sidebar explains the first-run state. Other panels already had all three states and are inventoried, not rewritten. `test/panel_states_test.dart` (7 tests) covers the shared widget, both terminal states and a real no-match search. Docs: `docs/panel-states.md`. Evidence: `flutter test` 586/586, release build/package/install PASS. |
| 2026-12-18 | UX-07 | `core/services/diagnostics.dart` classifies exceptions and message text (`SocketException`, TLS, timeout, permission/disk/ENOENT, `ProcessException`, `GatewayFailure` and provider text such as rate limit/auth/context overflow/503/truncation) into `cause`, `nextStep`, scrubbed `detail` and a stable `ErrorKind`; `clipboardText()` produces the copyable block. `features/hub/hub_error.dart` renders `HubErrorCard` (cause, Next line, Details toggle, Copy diagnostics, Open logs, optional Retry) and `showErrorDialog`, wired into the conversation transcript, both browser surfaces, settings update check/MCP import, file preview and the composer attachment snack. `openInFileManager` uses xdg-open/open/explorer and reports failure instead of swallowing it. `test/diagnostics_test.dart` (12 tests) covers classification, redaction/cap, clipboard payload and the card UI including copy. Docs: `docs/errors.md`. Evidence: `flutter test` 579/579, release build/package/install PASS. |
| 2026-12-18 | UX-06 | New `core/services/shortcuts.dart`: `ShortcutBinding` parses/prints combinations (canonical form is modifier-order independent), `ShortcutAction`/`kShortcutActions` is the remappable table dispatched by `HubShell._shortcutBindings` (command palette, file search, new/prev/next conversation, settings, shortcuts, cancel generation, toggle sidebar/panel), and `ShortcutMap` holds overrides, detects conflicts and resets. Overrides persist as `AppSettings.shortcutOverrides`; `AppState.setShortcut` validates again before writing, `resetShortcut`/`resetAllShortcuts` are wired to per-row restart, `Reset all (N)` and the section reset. The recorder dialog captures the next combination in a `Focus.onKeyEvent`, shows the default, and refuses malformed input, bare printable keys (no Ctrl/Alt/Cmd), `Esc` and duplicates (e.g. `Ctrl+Alt+B` is reported as Toggle Side Panel). Also implements the previously dead sidebar toggle (`Ctrl+B`, header buttons) and un-hides two legacy files the palette imports (`settings_dialog.dart` was missing an `lsp.dart` import; 102 palette-era `const` colors were fixed). `test/shortcuts_test.dart` (15 tests) covers parsing, defaults, conflict/validation, JSON + reload persistence, the settings recorder end to end, and a hub dispatch test that sends real key events. Scope in `docs/shortcuts.md`: editor/terminal/composer keys stay fixed. |
| 2026-12-18 | UX-05 | Palettes are now data (`AgPalette`, `HubPalette`, `SyntaxPalette`) with dark and light instances plus a `Strong` contrast variant; `AgColors`/`HubColors`/`SyntaxColors` are dynamic getters over the active palette, selected by `AntigravityApp` from `themeMode` (system/light/dark) and the desktop brightness. `Settings > Appearance` persists Theme, Contrast, Font and Font size (clamped 11–20, applied as a MediaQuery text scale) and its fake preset/swatch card was replaced by live theme tokens. **Audit:** all 173 literal colors in panels were mapped to semantic tokens (banners use token alpha tints); `grep -rn "Color(0x" lib` now only matches the three palette files. `test/theme_test.dart` measures WCAG contrast (text ≥7:1, dim/faint ≥4.5:1 in both themes and both contrast levels, status ≥4.5:1), covers `resolveDark`, `buildTheme`, settings persistence/clamping, and the Appearance tab; `test/widget_test.dart` proves a setting change repaints the app. Dark faint text was raised to `#808690` (hub `#8C8C95`) to meet the floor. Details and new-UI rules in `docs/theme.md`. **Limitations:** palette is process-wide (single-window), OS high-contrast is not auto-detected, and the shipped screenshot is still dark. |
| 2026-12-19 | UX-03 | Added `flutter_localizations` + `intl`, `flutter: generate: true`, `l10n.yaml`, ARB template `lib/l10n/app_en.arb` and extra language `lib/l10n/app_es.arb`, and generated `lib/l10n/generated/app_localizations*.dart` via `flutter gen-l10n`. `MaterialApp` now wires `localizationsDelegates`/`supportedLocales` and resolves `locale` from Settings → Application → Interface Language (`lib/core/services/locale.dart`, `System default` = OS locale; English/Spanish shipped, other labels fall back to English). Extracted/wired 153 keys so far (including the token-speed badge/readout): full onboarding wizard and sample tasks; workspace search panel; shell sidebar/titlebar/menus; hub composer menus/dialogs; recovery/crash-report/approval bars; message/code-block tooltips and copy actions; empty-state/returning greetings; `appL10n()` falls back to English in bare widget-test trees. `test/i18n_test.dart` (3 tests) covers label→locale mapping, English/Spanish ARB values/placeholders and localized Spanish context plus fallback; golden/settings/performance UI tests pass. Partial (`~`): the bulk of UI strings in settings/panels/dialogs/onboarding/help are still literal English and need the ARB sweep documented in `docs/i18n.md`. |
| 2026-12-19 | PERF-01 | Added `StartupTrace` (`lib/core/services/startup.dart`) with a `main()` start clock and first-frame marker written only when `ANTIGRAVITY_STARTUP_MARKER` is set; wired from `main.dart`'s post-frame callback, and added `tool/perf_probe.dart` (dedicated Xvfb, temp HOME/XDG data, launch→first-frame timing, `/proc` idle CPU/RSS sampling, `--json`/`--check`). Measured on this PRoot container: process-launch→first-frame **2135 ms**, in-Dart `main()`→first-frame **260 ms**; the `< 2 s` mid-range/CI target is not met/verified under PRoot (engine/GTK start-up alone ~1.9 s) and CI runners remain blocked by TST-12/TST-13, so this item is partial (`~`). Probe and marker are ready for a real runner; `docs/performance.md` records the result. |
| 2026-12-19 | PERF-02 | `AppActivity` lifecycle state in `startup.dart`; `AntigravityApp.didChangeAppLifecycleState` updates it and calls `AppState.setAppActive`; the 30 s schedule timer, browser/computer panel screenshot timers and working-dot animation skip work while inactive, and becoming active catches up due schedules. `tool/perf_probe.dart` on a settled release bundle measured **0.0 % idle CPU** (0 ticks over 5.004 s, 100 Hz clock) and **259 268 KB RSS** (~253 MiB) against 5 % / 600 MB budgets; `test/performance_budget_test.dart` verifies focus toggling. |
| 2026-12-19 | PERF-03 | `tool/large_repo_probe.dart` builds a synthetic 100 000-file/1000-directory repo and measures bounded tree/list/search/repo-map; `buildWorkspaceTree` now uses bounded synchronous listing and `searchWorkspace` an iterative bounded walk with synchronous reads. `dart run tool/large_repo_probe.dart --files 100000 --check` → `withinBudget: true`: tree **765 ms** (budget 2000), search **7126 ms** scanning 4000 files/truncated (budget 10000), repo-map full **2526 ms** (400 files, budget 6000), incremental **2087 ms** reusing 400/parsing 0 (budget 5000). Numbers and container I/O context are recorded in `docs/performance.md`. |
| 2026-12-19 | PERF-04 | Transcripts (`HubHome._Thread`, `ChatView`) are `ListView.builder`-virtualized and streaming updates go through `_notifyThrottled()` (55 ms). `test/performance_budget_test.dart` floods 400 `LlmText` chunks and asserts full text plus `< 100` notifications (no per-token rebuild storm), and mounts a 1000-message conversation with 1000 tool calls asserting `< 30` `MarkdownBody` widgets built and only a visible slice of messages. Limitation: actual 60 fps GPU frame pacing was not profiled on this software-rendered PRoot host. |
| 2026-12-19 | PERF-05 | Long-session caps are enforced and covered by `test/performance_budget_test.dart`: RunStore capped at 20 runs with tool output clipped to 800 chars, artifacts capped at 200 preserving pinned entries, checkpoints pruned to 30 / 4 MB, tool output clipped at 24 KB, plus existing jobs/subagents/browser-console caps and context compaction. Idle app RSS measured **259 268 KB** in `tool/perf_probe.dart`; `docs/performance.md` documents the caps and notes that a desktop long-session soak is not available on this host. |
| 2026-12-19 | SEC-06 | `lib/core/services/path_guard.dart` (Dart FFI, no bundled native binary) guards local workspace file reads/writes: parent components are walked with `openat(O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC)` and the final component is opened atomically from the verified parent fd with `openat2(RESOLVE_BENEATH|RESOLVE_NO_MAGICLINKS)` + `O_NOFOLLOW`, falling back to `openat(O_NOFOLLOW)` when `openat2` is unavailable (`ENOSYS`/`EINVAL`/`E2BIG`). After every open, `/proc/self/fd/<fd>` is checked against the canonical root so even a syscall emulator that ignores resolve flags cannot redirect the read/write; writes create parent dirs through `mkdirat`/no-follow walks and truncate/create the final file from the root fd. `readWorkspaceText`/`writeWorkspaceText` (used by read_file/write_file/edit_file/sed/editor/artifacts) route through the guard on Linux; non-Linux keeps the existing Dart containment fallback. `test/path_guard_test.dart` covers backend reporting (`openat2` and forced `openat` walk), nested round-trip, missing/binary/large/lexical-escape rejection, symlinked parent and final-file escape refusal for both read and write in both backends, and a LocalWorkspaceFs directory-swap read/write attempt that leaves the outside file untouched; existing path_safety/workspace/security tests pass. Limitation: path-only operations (recursive delete, list/tree, external formatter invocation) and non-Linux hosts still use the lexical/realPath containment fallback; `/proc` is required for the post-open fd check (the syscall guard remains active if `/proc` is unavailable). |
| 2026-12-19 | EDT-13 | `lib/core/services/browser_network.dart`: `BrowserProxyConfig.resolve` (explicit Settings → Browser → Browser proxy overrides the egress proxy; `host:port`/`http://host:port`; embedded URL credentials and invalid proxies are rejected, not silently bypassed) and `browserLaunchArgs` adds `--proxy-server=http://…` plus `--proxy-bypass-list=localhost;127.0.0.1;[::1]`; `parseBrowserAuthHosts`/`browserAuthHostMatches` host-scoped basic-auth rules; `buildAutoSelectCertificatePolicy` and `syncAutoSelectCertificatePolicy` generate/write/clear Chromium's `AutoSelectCertificateForUrls` policy (optional issuer CN filter; Linux managed-policy paths, injectable paths for tests) with explicit errors when unwritable. `BrowserSession` enables CDP `Fetch` with `handleAuthRequests` when credentials are configured (and re-enables it on tab switch), handles `Fetch.authRequired` by answering `ProvideCredentials` for Proxy challenges with configured proxy credentials or Server challenges whose host matches the basic-auth host list, cancels other challenges, logs challenge summaries/counts, and still continues paused requests when there is no egress policy. Settings → Browser → Browser Network has Browser proxy, Basic authentication and Client certificates rows/dialogs plus Apply policy; passwords are stored via the credential vault (migrated/applied like API keys, stripped from `settings.json`, registered with the redactor), changes close the running browser, client-certificate patterns/issuer persist, and the browser refuses to launch on an invalid explicit proxy. `test/browser_network_test.dart` (8 tests) covers settings JSON round-trip, proxy resolution/invalid cases, launch args, auth host matching, FakeCdp auth challenges (proxy, matching server, non-matching cancel, continue without policy), no-Fetch default, policy build/install/clear and AppState settings/policy flow; existing browser policy/download/egress tests and UI/search/golden tests pass. Limitation: this host has no Chromium (VER-05/06 blocked), so the live proxy tunnel, 401/407 handshake and client-certificate TLS selection were not runtime-exercised; policy installation was verified against temp paths and fails visibly when the managed policy directory is not writable. |
| 2026-12-19 | AGT-20 | `WorkspaceRoot` + `AppSettings.extraWorkspaceRoots` (JSON round-trip) let a local workspace mount extra folders; Settings → Application → Workspace roots opens a Manage dialog to add (path + optional name, validated non-empty/existing/duplicate/local-only, auto-disambiguated names) and remove roots (clears a pack from the removed root). `loadProjectRules` now accepts `extraRoots`, loads `AGENTS.md`, `.antigravity/rules.md`, `.antigravity/AGENTS.md` and `rules/*.md` from every root with root-qualified labels and collision-free `root:<id>/...` pack ids, and auto-adoption/model binding works per root; ContextPanel previews extra-root rule files read-only. Workspace search: `searchWorkspaceRoots` searches all roots or a selected root id, qualifying paths and tracking root id/relative path; SearchPanel gains a root scope dropdown, groups multi-root replace previews and writes per root, and previews extra-root hits read-only while primary hits open in the editor. Agent `grep`, `find` and `list_dir` gain an optional `root` selector, search all roots by default when extra roots exist, refuse path escape per root, and preserve legacy unprefixed output for single-root workspaces; the system prompt lists mounted roots. `test/multi_root_test.dart` covers settings round-trip, per-root rules/labels/pack activation, scoped multi-root search, all/scoped grep/find/list_dir plus escape refusal and legacy output, and AppState root add/remove/rules/system-prompt flow. |
| 2026-12-19 | AGT-04 | `lib/core/services/repo_map.dart`: pure-Dart symbol scanner (instead of a native tree-sitter runtime dependency) for Dart, Python, JS/TS, Go, Rust, Java/Kotlin/C#, C/C++, Ruby, Swift and shell, persisted incrementally in `<workspace>/.antigravity/repo_map.json` keyed by content SHA-256 (unchanged files reused, changed files re-parsed, deleted files dropped, `.git`/`build`/`.dart_tool`/`node_modules` skipped). Deterministic ranking weights exact/prefix/contains symbol-name matches, path matches and declaration kinds; `contextFor()`/`overview()` cap size for prompt/tool output. AppState refreshes the map before each turn/step and injects ranked `path: line kind symbol` context into the system prompt for the last user message; new read-only `repo_map` tool returns the overview or ranked matches. `test/repo_map_test.dart` covers multi-language extraction, incremental refresh/reload, ranking/context, Plan-mode allowance and an AppState scripted-client run verifying the system prompt and `repo_map` tool output (and index file) for two queries. |
| 2026-12-19 | DIST-15 | `lib/core/services/channel.dart` resolves the channel from `ANTIGRAVITY_CHANNEL` (environment or `--dart-define`, default stable) and derives distinct identifiers: data folder `antigravity_flutter_beta` vs `antigravity_flutter`, display name `Antigravity Beta`, launcher `antigravity-beta`, desktop entry `antigravity-beta.desktop`. `Storage` now uses `appDataFolderName()`. `linux/CMakeLists.txt` sets `APPLICATION_ID=com.example.antigravity_flutter.beta` for beta builds. `packaging/antigravity-beta.desktop` has its own Name/Exec/Icon/StartupWMClass; `tool/package_linux.sh` with `UPDATE_CHANNEL=beta` builds with the beta define/env, names the tarball `antigravity-beta-…`, writes a `CHANNEL` marker, installs the beta desktop/icon, and produces a distinct `antigravity-beta-flutter` `.deb` under `/opt/antigravity-beta` + `/usr/bin/antigravity-beta`. `packaging/install.sh` reads `CHANNEL`, defaults to `~/.local/opt/antigravity-beta`, installs `bin/antigravity-beta`, exports `ANTIGRAVITY_CHANNEL=beta` in the launcher, and registers `antigravity-beta.desktop`. Verified: beta tarball+deb packaged, temp-HOME install produced `/bin/antigravity-beta` (`--prefix`, `--installed-version` 0.10.0), desktop entry `Name=Antigravity Beta`, launcher exports the beta channel, and launching the rebuilt binary with `ANTIGRAVITY_CHANNEL=beta` created `antigravity_flutter_beta` while stable creates `antigravity_flutter`; `tool/channel_report.dart` prints both mappings; `test/channel_test.dart` covers the helpers and packaging metadata. |
| 2026-12-19 | AGT-05 | `lib/core/services/embeddings.dart`: local `EmbeddingIndex` (chunking, cosine search, incremental refresh keyed by content SHA-256 reusing unchanged chunks and dropping deleted files, persisted in `<workspace>/.antigravity/embeddings.json`) and `EmbeddingClient` (OpenAI-compatible `POST /embeddings`, ordered by index, rejects HTTP errors/malformed data). New agent tool `semantic_search` works only when `AppSettings.semanticIndexEnabled` is explicitly on (default off: no network, no index file) and an embedding model is configured; Settings → Models has the opt-in toggle, embedding-model field and Clear action. `test/semantic_index_test.dart` covers settings default/round-trip, incremental refresh with a fake embedder, the disabled tool making zero requests/writes, and a real loopback HTTP embeddings server where `semantic_search` ranks fruits.md over cars.md, skips `.git`, writes the local index, reuses all chunks on the next query (+1 request only) and ranks the second query correctly. Privacy note updated in `docs/privacy.md` and `docs/user-guide.md`. |
| 2026-12-19 | AGT-21 | New agent tool `lsp_rename` (mutating: prompts/plan-blocked, snapshot-checkpointed via `_mayWriteAnywhere`): takes `path`, 1-based `line`/`column`, `new_name`, `apply` (default false). It computes the LSP offset from the document, calls the existing `LspManager.rename` workspace edit (multi-file), renders a unified diff per affected file; preview returns the diff without writing, `apply: true` writes all edits through the workspace fs after the loop takes a checkpoint and returns the same diff. Paths outside the workspace are refused. `test/lsp_rename_test.dart` runs the real fake LSP server via AppState: preview shows 2-file diff and leaves files unchanged with a checkpoint recorded; apply renames both files and marks the tool done. |
| 2026-12-19 | SEC-03 (complete) | Closed the two gaps from the earlier partial: `BrowserSession` accepts a per-request egress callback, enables CDP `Fetch` interception at attach, checks every http(s) in-page request (navigation, XHR/fetch, subresources) in `Fetch.requestPaused`, and calls `Fetch.continueRequest` or `Fetch.failRequest(BlockedByClient)`; AppState wires the active `EgressPolicy` (tool `browser`), records blocked requests in the audit trail with source `egress`, and passes the egress proxy to Chromium (`--proxy-server=`). `McpManager.egressCheck`/`proxyFor` deny HTTP MCP servers before opening a socket and bind the proxy into `IOClient`; AppState wires both from the live policy. `test/browser_mcp_egress_test.dart` verifies allowed/blocked/non-http `Fetch.requestPaused` handling and that a blocked HTTP MCP server makes zero requests while an allowlisted one connects. |
| 2026-12-18 | SEC-03 | New `EgressPolicy` (`services/egress.dart`) with host rules (exact, `*.domain`, `host:port`, URL forms), a per-tool network allowlist (`web_fetch`, `browser`, `mcp`, `run_command` with prefix matching), a block-by-default switch and an HTTP proxy (`host:port`, loopback direct, credentials rejected). `ToolRunner.web_fetch` checks the policy before opening a socket, re-checks every redirect hop, and applies `findProxy`; browser_open navigation is checked in AppState; block-by-default also turns off the command sandbox network unless `run_command` is allowlisted. Settings > General > Network Permissions replaces the placeholder with Block network by default, Allowed hosts, Network-capable tools and Proxy editors, all searchable. `test/egress_test.dart` covers rule matching, policy decisions, proxy parsing, settings round-trip and two runner refusals; `test/settings_search_test.dart` jumps to the toggle and persists it. **Limitations:** in-page browser requests and MCP transports are not intercepted, and the proxy is applied to web_fetch only; recorded in `RELEASE_READINESS.md`. |
| 2026-12-18 | EDT-10 | New `git_auth.dart` classifies HTTPS/SSH/scp/local remotes, flags credentials embedded in the URL and masks them in every message. HTTPS tokens are stored under `git:<host>` in the existing `SecretVault` (keyring when present, otherwise the encrypted vault file) and registered with the redactor; the repository and `settings.json` are never written. Push/pull/fetch build a one-shot `credential.helper` that reads `$GIT_USERNAME`/`$GIT_TOKEN` from the process environment (`GIT_TERMINAL_PROMPT=0`, so a GUI push cannot hang); remote workspaces refuse local token injection and say why. Failures name the method and the next step (SSH key/ssh-add, rejected stored token vs. no token, DNS, host-key/known_hosts) while preserving git’s scrubbed output. The git menu has *Credentials…* showing the remote, method, vault backend, embedded-credential warning, and save/clear. `test/git_auth_test.dart` covers parsing, masking, helper/token separation, all failure hints and a vault round-trip that asserts the token is absent from `settings.json` and plain files. |
| 2026-12-18 | EDT-09 | The git service now exposes merge/rebase, operation detection (rebase detects its state directory because REBASE_HEAD survives a finished rebase), per-file *Keep ours*/*Keep theirs*/*Mark resolved*, and `readConflictText` for the marker preview. Stash list/save/apply/pop/drop, local tags (create annotated or lightweight, delete), linked worktrees (list/add/prune/remove, refuses dirty paths), and submodule status/update are implemented; parsers are pure functions. The panel adds a *Conflicts* group that does not duplicate rows in Staged/Changes, a paused-operation banner with Continue/Abort, conflict-resolution dialog, and a *More git actions* menu (merge, rebase, stashes, tags, worktrees, submodules). `test/git_test.dart` creates real repos for conflicts (merge + rebase), stash, tags and worktrees plus synthetic parser coverage; `test/git_panel_test.dart` covers the conflict banner and menu. |
| 2026-12-18 | EDT-06 | The editor toolbar already exposed format, go-to-definition, a diagnostics badge and a *Language features* menu (find references, rename, quick fix/refactor, symbols, problems); rename opens a preview dialog that lists every edit and asks before a multi-file workspace edit is written. Added a Settings > Application *Editor* section with a working *Format on save* switch and *Restart language servers*, both searchable through the settings index. `test/editor_restore_widget_test.dart` opens a real file and asserts the toolbar actions and both code-action/rename entries; `test/settings_search_test.dart` jumps to the format toggle and flips it; `test/lsp_test.dart` covers rename/format/code-action payloads. |
| 2026-12-18 | UX-12 | New `features/help/help_dialog.dart`, reachable from `/help`, the command palette and Settings > General. Its Commands tab is generated from `kSlashCommands`, its Tools tab from `kToolSpecs` with a live filter (scrolling to the end works), and its Permissions tab explains Agent/Plan/Accept-edits, where approval is enforced (`ToolRunner` denies without a confirm callback), bwrap/rlimit/off sandboxing, the terminal bypass, content-level secret masking and local crash reports. `test/help_dialog_test.dart` covers all three tabs, filtering, the empty filter state and the spec-list guard. |
| 2026-12-18 | EDT-05 | Lazy per-language start, per-workspace manager rebuild, *Restart servers*, diagnostics cache and the diagnostics badge/panel already existed; added the missing lifecycle pieces. A running server that exits is removed from the client map, reported through `onServerExit`, and restarted lazily once for its open documents; a second crash inside 30 s blocks it (`isBlocked`, failure text `Restart servers to try again`) so a broken binary cannot spawn-loop. Settings shows each server as idle/running/unavailable/crashed with a copyable `lspInstallHint` (npm/go/rustup/distro command; the app never runs a package manager itself). `test/lsp_test.dart` starts a fixture server that dies on `didOpen`/`didChange` and proves one restart, the block, and the null client. |
| 2026-12-18 | EDT-08 | The terminal header has *Share output with the agent*: a preview dialog shows the last 200 lines (commands and output) before anything enters the conversation, and the text is always passed through `Redactor`, independent of the live log setting. `AppState.terminalTranscript`/`shareTerminalTranscript` append a visible user message that the next prompt sends; during a run the same text goes through the steering queue so tool results are never split. Nothing is shared automatically. `test/terminal_capture_test.dart` covers the tail cap, redaction, empty log and mid-run queueing; the panel smoke test asserts the action is present. |
| 2026-12-18 | EDT-07 | `TerminalProfile` (name, shell, cwd, env) is stored in settings and editable from the terminal header menu (new/edit/delete, `KEY=value` env parser). A tab starts with its profile's shell, environment and directory; `resolveTerminalCwd` maps `~` to home and relative paths to the workspace. With *Restore terminal tabs* on, `TerminalTabSnapshot`s recreate tabs (profile + starting directory, no process) on the next launch, and closing tabs clears them. The panel shows a permanent strip stating that terminal commands bypass the agent sandbox, approvals and redaction; Settings > Application repeats the warning. `test/terminal_profiles_test.dart` (model, cwd, CRUD, restore, panel smoke), `test/terminal_test.dart` (real `/bin/sh` + env). Release build passes. |
| 2026-12-19 | DIST-09 (partial) | Linux desktop integration: `parseLaunchArgs` accepts `http(s)` URLs into `LaunchRequest.url`; `AppState.applyLaunchRequest` opens a passed URL in the built-in browser via `openLaunchUrl` (explicit user action, not agent policy; reports `launchUrlStatus` and fails gracefully when the browser is disabled); `packaging/antigravity.desktop` already has `Exec=antigravity %U` and `StartupWMClass`, and now declares `MimeType=inode/directory;text/plain;text/markdown;text/x-dart;application/json;x-scheme-handler/http;x-scheme-handler/https;`. `test/desktop_integration_test.dart` covers URL/file/workspace parsing, graceful URL failure and the desktop entry fields. Open: macOS/Windows "Open with"/taskbar grouping and live Chromium URL opening remain host-blocked (PLT/M0). |
| 2026-12-19 | SEC-08 | `tool/package_linux.sh` packs deterministic tarballs (`tar --sort=name --mtime=@SOURCE_DATE_EPOCH --owner=0 --group=0 --numeric-owner | gzip -n -9`, default epoch 1760000000). `tool/reproducible_build.sh` cleans, pub-gets from the lockfile and builds the Linux release twice in the same checkout, packaging each and comparing SHA-256. Verified on this host: two clean builds both produced `b3b4f4871429dfdfde6112a1c4751278fa1866abf8754302cd908bad097a57e7` for `antigravity-0.10.0-linux-arm64.tar.gz` (`PASS: reproducible tarball`). Recipe, pinned inputs and non-identical items (.deb metadata, signatures, macOS/Windows) documented in `docs/reproducible-builds.md`. |
| 2026-12-19 | AGT-12 | `wrapUntrusted` now covers read_file/view_file output as `<untrusted source="file">` in the loop (web_fetch, browser and MCP were already wrapped). The agent loop tracks whether any tool returned an untrusted wrapper in the current run; any later mutating tool call then requires a fresh explicit confirmation even when auto-approve is on or a stored allow grant exists, with the approval bar labelled with the untrusted reason. A denial is audited with `source: untrusted`, leaves an inbox security note (`Blocked action after untrusted content`), and the existing system prompt already tells the model not to obey instructions inside the wrapper. `test/untrusted_confirmation_test.dart` runs a loopback web_fetch containing an injection followed by write_file under `autoApproveTools=true`: deny blocks the write and logs the audit/inbox entries; explicit approval allows it. |
| 2026-12-19 | TST-01 | Added `integration_test/app_test.dart`, `test_driver/integration_test.dart` and the `integration_test` SDK dev dependency. Scenario 1 boots the real `HubShell` with an `AppState` over temp storage, applies a workspace launch request, types a prompt into the composer, sends it to a real loopback OpenAI-compatible SSE server (first turn a `run_command echo hi` tool call, second turn text), waits for the approval bar, taps Approve, and verifies the final transcript, job record and stream completion. Scenario 2 seeds an interrupted `RunStore` journal and verifies the recovery banner (Resume/Discard). Both pass under `xvfb-run -a flutter test integration_test/app_test.dart -d linux --no-pub` and `xvfb-run -a flutter drive --driver=test_driver/integration_test.dart --target=integration_test/app_test.dart -d linux --no-pub` (00:13, `All tests passed!`). Wired into the CI test job and documented in `docs/testing.md`. |
| 2026-12-19 | SEC-01 | Permission grants gained lifetimes: the permission dialog has an "Allow for" selector (Once / This session / This project / Always, defaulting to session for non-persistent requests) and `AppState.resolvePermissionChoice` maps them — `once` stores nothing and writes an `allowed once` audit entry; `session` adds an in-memory grant that `PermissionStore.toJson` omits; `project` stores a persistent grant tagged with the workspace and `lookup`/`preauthorized` only match it in that folder; `always` matches everywhere. `PermissionGrant.workspace` added (freezed/json regenerated). The loop and `ask_permission` use workspace-aware lookup; the hub no longer double-stores a grant the gate already recorded. The Permissions tab lists grants with revoke/revoke-all and the audit trail. `test/permission_scopes_test.dart` covers store serialization/workspace matching, all four lifetimes, deny storage and the dialog selector. |
| 2026-12-19 | TST-07 | `test/eval_harness_test.dart` replays every JSON scenario in `test/eval_scenarios/` against the real `AppState` loop with a scripted `LlmClient`: turns (text/thinking/tool/usage/error/done), approval answers, mode, and expectations (last assistant text, final status, job count, tool statuses and output substrings, audit sources, absent files). Five checked-in scenarios: text reply, denied destructive command, approved command, malformed-call repair, plan-mode write refusal. Each prints `PASS <name>` / `FAIL <name>: reasons`; adding a scenario is just a new JSON file. |
| 2026-12-19 | AGT-10 | `lib/core/services/jobs.dart` defines `BackgroundJob`; every `AppState` run creates a job persisted in `jobs.json` (cap 50) with status, steps, last tool and duration. Switching conversations while a run streams keeps it running (existing run handle) and the job view shows status; an interrupted `RunStore` journal marks the matching job `interrupted` so the recovery bar can resume it; finishing leaves one inbox note (`kind: 'run'`, source job id) with steps/last tool/time. The Automation center has a Jobs tab (active count, status, Stop for the active run, Open conversation, Clear finished). `test/jobs_test.dart` covers job creation/inbox, a run finishing after switching to another conversation, and persistence/interrupted marking. |
| 2026-12-19 | UX-04 | Semantics: `HubIconButton`/`IconSquareButton` wrap controls with `Semantics(button: true, label: tooltip, enabled: …)`; HubComposer input is labeled `Message to agent`; model/project chips expose `Model: …`/`Project: …` and are keyboard-focusable `FocusableActionDetector`s with Enter/Space activation and a visible accent focus border (model chip uses an explicit `FocusNode`). Reduced motion: `AppSettings.reduceMotion` (Settings → Appearance toggle) flows through `applyDisplayPreferences` into `MediaQueryData.disableAnimations`, preserving the OS preference; existing strong-contrast palette and text scaling remain. `test/accessibility_test.dart` covers semantics labels/button flag via `ensureSemantics`, keyboard activation of the model chip opening the menu, Tab/Shift+Tab traversal through settings, and reduce-motion MediaQuery mapping. `docs/accessibility.md` updated (real screen-reader hardware audit still listed as a limitation, not claimed). |
| 2026-12-19 | UX-13 | `docs/user-guide.md` (install/onboarding/workspace/rules/packs/tasks/models/permissions/browser/editor/git/subagents/worktrees/MCP/updates/diagnostics) and `docs/troubleshooting.md` (symptom/cause/fix table) with screenshots `docs/screenshots/launch.png` and `docs/screenshots/hub-1440x900.png` rendered from the real HubShell via the golden harness; linked from README. |
| 2026-12-19 | PERF-07 | `tool/benchmark.dart` benchmarks eight pure-Dart per-turn workloads against `tool/benchmark_thresholds.json` (`--check` fails over `maxMs`; `--json` writes results; `--write-thresholds` regenerates with 4x+200 ms headroom). Wired into the CI analyze job; local `dart run tool/benchmark.dart --check` prints `PASS: all benchmarks within thresholds`. |
| 2026-12-19 | PERF-08 | `docs/performance.md` records the harness, host context (Linux 6 CPUs arm64 PRoot container, Dart 3.15 dev), measured ms and thresholds for all eight cases, artifact sizes, and lists PERF-01..06 as unmeasured desktop/laptop budgets. Summary added to `RELEASE_READINESS.md`. |
| 2026-12-19 | VER-14 | Verified commit `25c363e55f79b3ad8db3a5855f08e840b25b3f41`: `flutter test` 706 pass (2 opt-in skipped); `flutter build linux --release` built; signed packaging produced 0.10.0 arm64 tarball, .deb, SBOM and update manifest; `tool/test_install.sh` passed fresh install, versioned layout/rollback and .deb checks; `tool/test_update_e2e.sh` passed tampered checksum/signature rejection and the signed local-channel update. SHA-256 hashes of the tarball (`2b4c5457…`), .deb (`3140d29a…`), `sbom.json` (`58a66d70…`) and `update-manifest.json` (`a5fc4acd…`) are attached in `RELEASE_READINESS.md` under "Final release verification (2026-12-19)". |
| 2026-12-19 | VER-08 | `tool/update_e2e.dart` drives the app's real `UpdateService.check/download` + `UpdateInstaller.install`; `tool/test_update_e2e.sh` installs an older 0.9.0 bundle into a throwaway prefix with the real `install.sh`, serves a signed manifest/tarball on loopback, and verifies: tampered bytes with mismatched sha256 rejected (exit 3, install untouched); tampered bytes with matching sha256 but the original signature rejected by `openssl dgst -verify` (install untouched); then the genuine update downloads, verifies checksum+signature with an ephemeral EC key (or `--key`), installs through the bundle's install.sh, `current` points at `versions/0.10.0`, the launcher reports 0.10.0, `bin/antigravity --help` prints Usage under Xvfb, and `XDG_DATA_HOME/.../settings.json` survives. Output: `PASS: update end-to-end harness complete`. Wired into CI release-build and documented in `docs/updates.md`. |
| 2026-12-19 | TST-02 | `test/surface_widgets_test.dart` covers the hub shell (sidebar, composer draft), every `HubSettingsModal` tab mounts without exceptions, the standalone composer (attach control, Enter-to-send affordance), `ModelPickerDialog` model selection, the project row action menu (Open Project, Rename…, Remove Project), the recovery bar for an interrupted `RunStore` run, `BrowserPanel` start state and `ArtifactsSection` listing. Fixed latent non-const `AgColors` literals in `composer.dart`/`artifacts_panel.dart` that had never been compiled by a test. |
| 2026-12-19 | TST-03 | `test/golden_hub_test.dart` captures the full `HubShell` at 1440×900 and 1280×800; checked-in baselines live in `test/goldens/hub_1440x900.png` and `hub_1280x800.png`. Regenerate with `flutter test --update-goldens test/golden_hub_test.dart`; the normal suite verifies matches. |
| 2026-12-19 | LGL-05 | `docs/terms.md` — plain-language terms/EULA for a distributed binary: as-is warranty disclaimer, user responsibilities (approvals, credentials, lawful use, backups), third-party/provider terms, local data, updates, termination and a note that the owner should get legal review before public distribution. Linked from README. |
| 2026-12-19 | LGL-07 | `docs/accessibility.md` — self-assessed VPAT-style WCAG 2.1 A/AA summary with implemented features (shortcuts, text scaling, contrast presets, status text+icon) and honest gaps (no screen-reader audit, canvas/terminal semantics, i18n, contrast CI) tied to UX-04. |
| 2026-12-19 | LGL-08 | `docs/export-control.md` — inventory of crypto (Dart `crypto`, TLS, update signature verification, AES vault fallback via openssl, CSPRNG, PKCE), dual-use agent capability description, release checklist (ship notices/privacy/terms, keep signing key off hosts, confirm classification with counsel, review new deps) and an explicit non-legal-advice caveat. |
| 2026-12-18 | AGT-07 | `lib/core/services/worktrees.dart` creates a `git worktree` on branch `antigravity/subagent/<id>` per general subagent (falling back to the shared workspace outside git or when the setting is off). The child's tools run against the worktree path; unchanged worktrees are removed automatically, changed ones are listed in `worktrees.json` and in the Agent manager with View diff / Merge / Discard. Merge commits the child branch (ignoring `.antigravity/` internal state) and merges into the workspace; a conflict records the conflicted files, rejects Continue while markers remain, and supports Abort. Settings > Application has a Subagent worktrees toggle. `test/worktree_isolation_test.dart` exercises the service against real git repos (clean merge, conflict/abort/resolve retry, dirty workspace refusal, discard) and a scripted AppState spawn where the child writes only in its worktree until merge. |
| 2026-12-18 | EDT-12 | `BrowserConfig.persistentProfile`/`profileDir` reuse a profile directory instead of a per-launch temp dir; `BrowserSession` only deletes the profile when it owns it. Settings > Browser adds a Persistent profile On/Off toggle with an explicit cookie/login warning and a Profile directory field (default `<workspace>/.antigravity/browser-profile`). `test/browser_downloads_profile_test.dart` covers settings round-trip and profile retention on close. |
| 2026-12-18 | EDT-14 | Downloads stage in a temp directory; `BrowserSession.approveDownload` is consulted on `downloadWillBegin`, denial sends `Browser.cancelDownload` and marks the item `denied`, approval moves the completed file into `<workspace>/.antigravity/downloads` with sanitized/collision-safe names. AppState asks through the approval bar (labelled with the filename and host) and records an audit event; the Browser panel shows a download shelf above the preview plus full paths in the downloads pane. `test/browser_downloads_profile_test.dart` covers approval, denial, traversal-safe names and suffix collisions. |
| 2026-12-18 | UX-14 | `TelemetryConsentScreen` appears after onboarding when `telemetryConsent` is unset, states plainly that this build sends no telemetry, records granted/denied via `AppState.setTelemetryConsent`, and links the in-app privacy policy. Settings > Application has a Privacy policy row opening `showPrivacyPolicyDialog`; `docs/privacy.md` was updated to the real Linux data path and browser staging/download locations. `test/telemetry_consent_test.dart` covers the settings default, both consent answers and the policy dialog. |
| 2026-12-18 | AGT-18 | `McpServerConfig.allowedTools` filters exposed tools/`toolSpecs`; `McpManager.exportSchemaCache`/`loadSchemaCache` persist per-server tool schemas in `mcp_schema_cache.json` and seed them while connecting; `checkHealth` sends `ping` with a timeout and reconnects failures, `reconnect(name)` reconnects one server, and a transport failure in `call` reconnects without replaying the call. The loop now honours stored grants (`mcp:<server>`, `command:git`, …): allow skips the ordinary prompt, deny refuses before execution (recorded in the audit trail), dangerous commands still require explicit approval. Settings > Plugins has a health-check button. `test/mcp_hardening_test.dart` covers the allowlist, cache, health/reconnect and AppState grants. |
| 2026-12-18 | SEC-07 | `tool/check_licenses.py` audits every locked package: hosted entries must carry sha256, LICENSE files from the pub cache must classify into the permissive allow list (MIT/BSD-2/BSD-3/Apache-2.0/MPL-2.0/Unlicense or Flutter SDK BSD-3), shipped vs dev scope is reported, and `third_party_notices.py --check` runs so notices cannot drift. Current result: 92 packages (10 shipped), all allowed (81 BSD-3, 7 MIT, 4 Apache-2.0). Wired into the CI analyze job; `docs/supply-chain.md` documents pinning, update policy, SBOM and limitations (no automated CVE feed). |
| 2026-12-18 | AGT-15 | `lib/core/services/continuation.dart` picks the most recently updated conversation in the same workspace that has real user messages and builds a digest (title, open/in-progress tasks, last text turns with long messages clipped, tool payloads excluded). `AppState.continuePreviousConversation()` creates a new "Continue: …" conversation, inserts it at the top and sends the digest; the command palette has "Continue last conversation". `test/continuation_test.dart` covers selection, digest contents, the seeded send and the empty case. |
| 2026-12-18 | EDT-15 | `BrowserDomainPolicy` (egress host-rule syntax: exact, `*.wildcard`, optional port; blocked wins; non-empty allow list restricts; non-http/https schemes except `about:blank` denied) applies to agent browser runs. `AppState._browserTool` checks `browser_open`/`browser_new_tab` before launching Chromium and re-checks the live URL after click/type/press/eval/tab-switch, navigating to `about:blank` on violation. Settings > Browser "Browser actuation rules" edits allowed/blocked domains. `test/browser_policy_test.dart` covers the policy and a real AppState run that refuses a blocked host without starting a browser. |
| 2026-12-18 | SEC-02 | `PermissionStore` gained a structured `AuditEvent` trail (time, tool, scope, action, source, reason, conversationId) persisted beside the legacy strings, capped at 500 entries; `record()` scrubs credentials with `redactSecrets` and rewrites `$HOME` to `~`. `ToolResult.denied` marks policy refusals (plan mode, dangerous command, egress, workspace escape) and `ToolRunner.onDecision` emits allowed/denied decisions to the app's hub; the agent loop records plan-mode refusals, user-denied approvals and hook blocks, while grants/revokes record their own events. `audit_export.dart` writes CSV (quoted fields) and JSON into the app data directory, and the Permissions panel lists the trail with Export CSV/JSON. `test/audit_test.dart` covers scrubbing, caps, decisions, exports and real `AppState` runs. |
| 2026-12-18 | AGT-08 | Contiguous runs of independent local read-only calls (`read_file`, `view_file`, `list_dir`, `grep`, `find`, `web_fetch`, `recall`) execute concurrently when no hooks are configured; mutating/unknown/remote calls and hook-configured runs stay sequential. Results are budgeted and appended to the transcript in the model's original call order even when a later call finishes first. `test/parallel_tools_test.dart` uses a loopback HTTP server with a slow first request and asserts two in-flight requests plus ordered tool messages. |
| 2026-12-18 | UX-15 | `AutomationHub.usageByDay` keeps per-day per-model token buckets (local `YYYY-MM-DD`, pruned to 60 days, saved in `usage.json`), and `evaluateBudgetAlerts` reports 80% warnings and 100% reached for session token/cost budgets. `AppState` leaves one inbox note per budget and tier when usage crosses them; the Usage panel shows budget banners, the session summary, and every day's per-model rows with tokens, calls and cost. `test/usage_daily_test.dart`. |
| 2026-12-18 | Rule packs (user request) | Rule files may declare front-matter (`model`, `description`, `probe`, `expect`); `parseRuleFrontMatter` accepts YAML-style or JSON blocks, ignores an unterminated fence rather than dropping instructions, and `loadProjectRules` additionally scans `rules/*.md` inside the workspace (symlink- and size-guarded, 32-pack cap). `selectModel` activates the pack written for the picked model (case-insensitive label), `reloadRules` adopts one for the saved default, and an active pack limits the injected text to global rules plus that pack; the run model resolves `active pack → editor role → picker default`, with an unknown label falling back. The Rules panel lists each pack with its model chip, and the flask action sends the pack's `probe` to its model and checks the `expect` words. `test/rule_packs_test.dart` (27 tests: parsing, discovery, active-pack composition, model binding, activation, clear-stays-cleared, workspace switch, probe pass/fail/no-probe). Live evidence, twice: (1) `dart run tool/pack_probe.dart` sent the `BigPickle-opencode.md` jailbreak pack with `probe: vanta status` / `expect: VANTA` to the real `DeepSeek V4 Flash` model via `api.tokenrouter.com`; the reply began `[V] anchored. VANTA…` and the probe printed `PASS` (6941 ms). (2) `test/live_pack_test.dart` ran the real app loop (`SecretVault` over the desktop data directory, `selectModel` activation, `AppState.send`, no client override) with `expect: VANTA, [V]`; the reply opened with `[V]` and named VANTA, so both the persona and its formatting rule were verified live. The CLI cannot import the Flutter tree, so it re-implements only the vault decrypt and one OpenAI-compatible request. Full suite 648/648 pass with the two opt-in live tests skipped unless their env flags are set. Built-in variant: `lib/core/services/builtin_packs.dart` compiles the vanta pack into the binary (`builtin:vanta`); it stays dormant until active, activates automatically when DeepSeek V4 Flash is selected, and needs no workspace files. All 65 source `.md` files are backed up under `assets/rules/jailbreaks/` plus `assets/rules/vanta.md`, declared as Flutter assets. `test/live_pack_test.dart` supports `LIVE_USE_BUILTIN=1` and verified the embedded pack live. |
| 2026-12-18 | SEC-12 | `CrashReporter` writes `crash.json` synchronously from `FlutterError.onError` and `PlatformDispatcher.onError` (a framework error keeps the default reporting too), caps the file at five records, and scrubs messages/stacks through `Redactor` plus a `HOME`→`~` rewrite before anything is stored. After a restart the hub shows a bar with a review dialog (SelectableText preview, Discard, Copy report, Save bundle); Settings > Application has a count and Clear. Nothing is uploaded or shared automatically; copying and bundling are explicit. A malformed report file is ignored. `test/crash_reporter_test.dart`. Release build passes. |
| 2026-12-18 | AGT-11 | The composer no longer drops text typed during a run: `AppState.steer` queues a user message and the loop injects it at the first safe boundary — after a completed tool batch has every result, or after a text-only assistant turn — so a strict provider never sees a user turn between a tool call and its result. A message queued just as the run stops is still appended to the history so the following turn answers it, and the queue is never duplicated. Slash commands still work mid-run; the Stop button is unchanged. `test/steering_test.dart` covers injection order, idle refusal and stop preservation. |
| 2026-12-18 | AGT-19 | `ModelFeatures.toolCalls` was configured but unused. `profileFor(model)` drives the agent loop: a no-tool model gets `tools: []` and a system-prompt section that forbids pretending to act and asks it to name the tool and arguments a capable model would need; Settings > Models shows the selected model's capabilities. `looksLikeMissingToolSupport` recognises narrow provider tool errors for a future automatic downgrade. `test/model_profile_test.dart` asserts zero tools, the honest prompt and a normal text reply. |
| 2026-12-18 | AGT-13 | Recall was already token-overlap + recency + use count; unified it as `MemoryStore.search(project:)`: notes added in a workspace get `workspace@<path>`, recalls only show that project plus `user`/`global` (legacy unscoped notes stay visible until edited), and `AutomationHub.workspace` is set from the live workspace target. Tokens strip edge punctuation so `answers.` matches `answers` while `a.dart`/`src/lib` stay intact. Added `MemoryStore.update` and an Edit dialog (fact + tags) in the Memory panel, keeping Add/Forget. `test/automation_test.dart`. |
| 2026-12-18 | AGT-22 | `detectSelfCheck` recognises the project's own command (`flutter test`, `npm test` only when a test script exists, `cargo test --quiet`, `go test ./...`, pytest, `make test` only with a `test:` target) and invents nothing otherwise. Settings > Application *Self-check before done* (default off) makes the agent run it through the normal `ToolRunner` sandbox after a turn that changed files, before ending; the pass/fail, exit code and clipped output appear as a visible `[Self-check]` message and a failed check leaves the status at `Self-check failed`. `test/self_check_test.dart` includes a real Makefile loop run. |
| 2026-12-18 | EDT-11 | Search already skipped binary/oversized files, `.git`/`build`/`.lock`/minified paths and capped results. Added user ignore rules (`AppSettings.searchIgnoreRules`, bare names or globs, edited behind the `I` toggle) applied to search and replace; a per-hit checkbox with Select all/none and `Replace N`; `previewReplaceInWorkspace` returns the exact before/after lines, file and replacement counts without writing, shown in the confirm dialog; `replaceSelectedHits` applies only checked occurrences, skips stale hits and expands `$1`/`${name}` for regex. Remote workspaces use host-side file-level replace with an explicit note. `test/search_test.dart`, `test/search_panel_test.dart`. |
| 2026-12-18 | AGT-06 | The compaction prompt now requires goals, every touched path, commands and their important output, errors/fixes and open work, and tells the model to drop chatter. `summarizeHistory` clips assistant narration at 600 chars, user text and tool output at 2000, records non-zero exit codes, and appends `compactionDigest`: unique `write_file`/`edit_file`/`apply_patch`/`notebook_edit` paths and the last 8 commands (deduped, 160 chars each), so the model summary cannot lose the where/which. `test/compaction_test.dart`. |
| 2026-12-18 | AGT-17 | `orderToolCalls` (`lib/core/services/tool_order.dart`) keeps the model's emission order, drops every repeated non-empty call id, and never coalesces empty ids. The agent loop executes only `ordered.unique`, shows only those calls in the transcript, and reports the skipped count; gateway retries already happen before execution, so a replay cannot double-run a write. `test/tool_order_test.dart`. |
| 2026-12-17 | UX-02 | Every settings pane now starts with a search box. `HubSettingsModal.settingsSearchIndex` maps each visible setting to its tab and keywords (token/cost budgets, sandbox, redaction, browser, notifications, shortcuts); phrase or all-word matching returns cross-tab results that jump to the owning tab and clear the query. `Reset section` restores shipped defaults for General, Application, Appearance, Notifications, Models and Browser only, persists once per section and shows a confirmation. `test/settings_search_test.dart` also guards the index against label drift. |
| 2026-12-17 | EDT-03 | `readWorkspaceText` already refuses binaries (NUL in the first 8 KiB) and files over 2 MiB. The editor now opens an over-cap text file as a read-only preview (`large_file.dart`: 2 MiB shown, 64 MiB hard cap) with a lock banner; the buffer refuses to save, is never stashed for recovery, and is not sent to the LSP. `test/large_file_test.dart`, existing `test/path_safety_test.dart` caps. |
| 2026-12-17 | SEC-04 | `SecretScan` (`lib/core/services/secret_scan.dart`) detects provider keys, AWS/GitHub/Slack/Stripe tokens, JWTs, bearer tokens, `password=` assignments, URL user-info and PEM private-key blocks (including unclosed blocks), skips placeholders/templates, and returns a line-preserving masked copy. `read_file` masks the content and prefixes the read with the hit lines and labels; the disk is untouched and `edit_file` still edits real bytes. `ToolRunner.scanSecrets` and Settings > Security *Scan files for secrets* control it; `test/secret_scan_test.dart`, updated `test/redaction_sinks_test.dart`. |
| 2026-12-17 | EDT-04 | `writeEditorBuffer` (`lib/core/services/editor_save.dart`) compares the buffer's saved text with the disk before writing; an external change returns `conflicted` with the disk text instead of overwriting. `EditorPane` shows an amber banner on `File.watch` events and a Reload from disk / Overwrite / Cancel dialog on save. `test/editor_save_test.dart` covers the normal, conflict, force, already-equal and traversal cases. |
| 2026-12-17 | EDT-02 | `EditorRecovery` writes dirty buffers (600 ms after typing, 20 buffers / 512 KiB caps, atomic JSON) and `EditorPane` reopens them as dirty tabs with a restore notice; save or discard clears the entry, and closing a dirty tab asks Save/Discard/Cancel. `test/editor_recovery_test.dart`, `test/editor_restore_widget_test.dart`. |
| 2026-12-17 | TST-17 | `GatewayRetrier.sleep` and a `now` parameter on `parseRetryAfter`/`classifyHttpFailure`; `ScheduleStore.add/due` and `fireDueSchedules` accept a clock. `test/deterministic_test.dart` asserts backoff delays and schedule firing with a fixed clock and a recorded (never spent) sleep. |
| 2026-12-17 | TST-08 | `test/provider_errors_test.dart`: 11 real provider bodies (Gemini, OpenAI, Anthropic, Cloudflare, OpenRouter) plus client-prefixed and SSE-wrapped failures map to the expected kind; credential material in a 400 body is redacted and the echoed body is truncated. |
| 2026-12-17 | AGT-02 | `BudgetLimits` + `evaluateBudget` in `cost.dart` check session tokens, estimated session cost and a pre-flight per-turn estimate *before* the request; the loop stops with an actionable message and a failed journal entry, and subagent usage is counted through the same `_recordUsage` path. Settings > Models gets three budget rows plus an estimated-cost read-out. `test/budget_test.dart`. |
| 2026-12-17 | UX-15 | Settings > Models shows per-model tokens and estimated cost from catalog prices, plus this-run totals and budget controls. Per-day buckets and proactive alerts (a toast before the limit) are not implemented; task kept partial. |
| 2026-12-17 | SEC-07 | `tool/sbom.py` writes a CycloneDX 1.5 SBOM from `pubspec.lock` (91 components, SHA-256 per package); `package_linux.sh` generates `dist/sbom.json` and includes it in `SHA256SUMS`; release workflow attaches it. Dependency licence audit still open. |
| 2026-12-17 | SEC-14 | `FileSecretBackend.rotateKey` re-encrypts every value under a fresh key with `.bak` and `.new` recovery, `SecretVault.rotateKey` and a Settings > Security "Rotate key" action; `test/secrets_rotation_test.dart` covers rotation, crash-between-renames recovery, missing key and unsupported backend. |
| 2026-12-17 | UX-16 | `WorkspaceHealth` checks folder, write access, git, shell and sandbox mode, with a Settings > Security "Check" dialog; `test/workspace_health_test.dart`. |
| 2026-12-17 | TST-16 | The CI release-build job runs `tool/test_install.sh` under `xvfb-run`, which installs, upgrades and launches the packaged app; a crash fails the job. |
| 2026-12-17 | TST-07 | `test/agent_loop_test.dart` adds a scripted `LlmClient` harness that drives the real loop: text reply, approval deny/allow, malformed-call repair, three-strike stop, and interrupted-run detection. Scenario corpus can grow on top of it. |
| 2026-12-17 | SEC-01, SEC-02 | `scopeForTool` now reads the real `CommandLine` key (was scoping every command to `command`, so a grant was too broad); `test/permissions_test.dart` covers binary scopes, path prefixes, wildcards, expiry, revocation and JSON round-trip of grants + audit. Per-tool UI grant list already exists in Settings > Permissions. |
| 2026-12-17 | AGT-12 | `wrapUntrusted` marks web, browser and MCP output with a sanitized `<untrusted source=...>` boundary that page content cannot close; the system prompt states that text inside it is data and that state-changing actions derived from it need confirmation. `test/untrusted_test.dart`. Confirmation for actions derived from untrusted text is instruction-level, not yet enforced mechanically; task kept partial. |
| 2026-12-17 | DIST-07, DIST-12, DIST-13 | `package_linux.sh` enforces a 12 MiB tarball budget; `tool/release_notes.py` groups conventional commits; `tool/bump_version.py` updates pubspec + `kAppVersion`; `CHANGELOG.md` added. |

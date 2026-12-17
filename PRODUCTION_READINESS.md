# Production readiness

Readiness is assessed per capability, with the same four levels used in the
other reports. "Production ready" is used strictly: runtime verified in this
environment, repeatable, with the failure modes for that capability handled.

## Verdict

**Not production ready as a shipped desktop product.** It is a working,
tested, locally usable implementation of the Antigravity hub surface and of an
autonomous development pipeline, verified end to end on Linux for three
stacks. The gaps that block a production release are enumerated below; none of
them is hidden behind a success claim.

## Readiness matrix

| Area | Level | Basis |
| ---- | ----- | ----- |
| Hub UI (home, composer, sidebar, settings, automations, right panel) | Runtime verified | Built, launched at 1440×900 under Xvfb, compared with the real 2.41.1 desktop agent; Review, Open File, Terminal, Browser (in-panel) and Plugins rows each clicked and captured |
| Right-panel Browser (in-panel) | Runtime verified (layout + error path) | Browser opens inside the 574 px side panel with address bar and live frame; Chromium crashes after DevTools startup in this container, so the pane's error path was captured and page rendering is not claimed |
| Hub chat thread + streaming bubbles | Runtime verified (UI), Automated-test verified (streaming) | Seeded conversation rendered; `test/streaming_test.dart` |
| Composer menus (model, project, “+”, slash, @) | Runtime verified (UI) | Screenshots `w_model`, `w_proj`, `w_plus`; real model list loaded from settings |
| Settings persistence | Runtime verified | `/root/.local/share/com.example.antigravity_flutter/antigravity_flutter/settings.json` survives restarts |
| Hub settings pages (General, Application, Appearance, Shortcuts, Notifications, Models, Plugins, Browser) | Runtime verified | Each page opened and captured; Interface Layout, Application toggles and Notification volume persisted to `settings.json` |
| Hub projects + sidebar 3-dot menu | Runtime verified | Project row selected, menu opened, Archive hid the row, Archived Only revealed it, Unarchive restored it, state persisted |
| MCP registration (form + JSON import) | Runtime verified | Imported `{"mcpServers":{"echo-py":{"command":"python3 …/mcp_echo_server.py"}}}`; row reached `Connected · 1 tool`; full command line split into command + args |
| Automations scheduling | Runtime verified + unit tested | 30 s ticker, `fireDueSchedules`, inbox fallback; `test/automation_test.dart` |
| Development pipeline (Node, Python, Flutter) | Runtime verified | Three `verified` reports (`E2E_TEST_RESULTS.md`) |
| Development pipeline (Android) | Blocked | No gradle/SDK/device in this image |
| Autonomous repair loop | Runtime verified | Flutter package-name repair, rebuild and retest green |
| Multi-agent delegation | Runtime verified | 4 agents, exclusive ownership, 22 tests pass |
| Subagent cancellation | Runtime verified | Cancelled a live run at 3 s, reported `cancelled`, exit 2 |
| Test suite | Runtime verified | 189 tests pass (`flutter test`) |
| MCP stdio (live model) | Runtime verified | Server added in Plugins, tools advertised, model called `mcp__…` tools, results rendered; enable switch and Connecting→Connected states captured |
| Local workspace/git/terminal/LSP | Automated-test verified | 20+ test files; not re-exercised against live services here |
| MCP streamable HTTP + OAuth | Automated-test verified | `test/mcp_test.dart`, `test/mcp_oauth_test.dart`; no live remote server reachable from this image |
| macOS / Windows builds | Implemented | Runners committed, never built in this image |
| Authentication | **Not implemented** | No Google sign-in; reference UI captured with `-use_mocked_data` |
| Installer / signing / auto-update | **Not implemented** | Raw bundle only |
| Command sandbox | **Not implemented** | Tools run with the user's permissions |
| Secret storage | **Not production grade** | API keys are plain JSON in the settings file |
| Accessibility / i18n | **Not implemented** | English-only, no screen-reader pass |

## Why it is not production ready

1. **No authentication or cloud backend.** The clone runs entirely locally. The
   visual reference is the real 2.41.1 desktop agent in mock-data mode; real
   account features (signed-in project list, unread/idle agent groups, plugins
   that require the server) are not reproduced and cannot be, without an
   account and the upstream backend.
2. **Packaging.** `flutter build linux --debug` produces a runnable bundle, not
   a release artifact: no release-mode build was performed, no `.deb`/AppImage,
   no signing, no updater. macOS and Windows runners are scaffolded but unbuilt.
3. **Security posture.** Model keys sit in plaintext JSON. The agent tools
   (`run_command`, `write_file`, …) have no sandbox, and `autoApproveTools`
   removes the confirmation step. The pipeline rejects unsafe relative paths
   and keeps writes inside the workspace, but a shell command is still a shell
   command. For a single-operator local tool this is a documented trade-off; for
   a shipped product it is a blocker.
4. **Gateway reliability.** The only reachable model endpoint is a free tier
   that intermittently returns 503s, empty streams and truncated replies. The
   pipeline retries four times with backoff, falls back to per-file generation,
   and reports failure accurately — but a user can still see a run fail for
   reasons outside the app. Runs are not resumable after a crash.
5. **Android.** Generation works; build/test cannot run in this image.
6. **UI parity is close but not exact.** Geometry, palette, typography scale and
   the composer were measured against the reference captures. Differences that
   remain: Liberation Sans substitutes for Google Sans, the sidebar keeps a
   Plugins row (present in the signed-in build the user showed, absent in the
   mock-mode capture), model labels display the friendly name instead of the
   raw id, and some menu contents are approximations of the real ones.
7. **Environment stability.** During this session the host restarted several
   times (uptime reset, in-flight shells killed). Nothing in the app caused it,
   but it means long unattended runs need external supervision here.

## What can be relied on today

- A Linux user can build the clone, launch it, and use the hub UI, settings,
  automations, composer and right-hand panel.
- The pipeline, driven from the UI or `tool/pipeline_cli.dart`, can take a
  brief to a verified Node, Python or Flutter project, repairing real build and
  test failures on the way, and writes an auditable report for every run.
- Multi-agent runs are observable, cancellable, and record file ownership.

## Recommended next steps (in order)

1. Release-mode Linux packaging (`.deb` + AppImage) and a signed build.
2. Move API keys to the platform keyring; add an explicit sandbox or at least a
   per-command approval policy that cannot be silently disabled.
3. Add run persistence/resume: write stage state to `.antigravity/pipeline/`
   as it progresses, not only at the end.
4. Build and smoke-test the macOS and Windows runners.
5. Install an Android SDK in CI (or a container with `gradle` + `sdkmanager`)
   and promote the Android scenario from blocked to verified.
6. Extend the diagnostics parser to shell-level errors so "command not found"
   produces an actionable message instead of "No actionable diagnostics".

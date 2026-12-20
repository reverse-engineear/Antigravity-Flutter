# Antigravity, remade in Flutter

A Flutter desktop client that reimplements the Antigravity 2.x agent workspace:
the hub shell (256 px sidebar, greeting panel, two-tier composer, settings,
automations, right-hand search panel), streaming chat with visible tool calls,
approvals, a workspace sandbox, MCP servers, parallel and browser subagents,
restorable checkpoints, artifacts, a code editor, a real terminal, source
control, automation (schedules, memory, inbox, permissions), computer use,
remote SSH hosts, a command palette, and a model picker with BYOM-style custom
models.

The UI is a from-scratch Flutter implementation — no VS Code, no Electron, no
webviews. The agent runtime is a real client for the Gemini API and any
OpenAI-compatible endpoint, with a tool loop that can read/edit files, run
commands, call MCP tools, delegate to child agents, drive a browser or the
desktop, and snapshot the workspace before changing it.

![The Antigravity shell at launch](docs/screenshot.png)

*The hub at launch, captured on this machine: aarch64 Linux under PRoot,
Flutter 3.52 on the `stable` channel, Xvfb and software OpenGL.*

The home surface — mark, greeting, starfield, composer and menus — was measured
against the shipped Antigravity 2.41.1 desktop agent at 1440×900: 256 px
sidebar, 40 px title strip, rounded content panel, 772 px two-tier composer
(inner `#15151A` in `#0D0D11`), right panel 574 px wide. The mark is traced from
the real glyph.

## What is implemented

| Area | Status |
| --- | --- |
| Hub shell (sidebar, greeting panel, composer menus, settings, automations, right panel) | done |
| Side panel review: uncommitted changes, per-file diff, panel actions menu | done |
| BYOM: custom models, per-model API keys, key rotation dialog and clipboard paste | done |
| Chat: markdown replies, tool cards with output and file/image previews, tool approval bar | done |
| Browser: Chromium over CDP, available to the agent and to browser subagents | done |
| Autonomous pipeline: requirements → plan → tasks → code → build → test → repair → verify → report | done for Node, Python and Flutter on Linux; Android blocked by the missing SDK |
| Riverpod state + Freezed domain models | done |
| Streaming chat with Markdown, thought blocks, live cursor | done |
| Tool-call cards: args, status, duration, output, diffs, Allow/Deny | done |
| Agent loop with Gemini + OpenAI-compatible tool calling | done |
| Tool set: `run_command`, `read_file`/`view_file`, `write_file`, `edit_file`, `list_dir`, `grep`, `find`, `sed`, `web_fetch`, `code_action` | done |
| Model picker grouped by provider, refresh from API | done |
| “Add Custom Model” dialog (label, `gemini-api:/models/…`, max tokens, features) | done |
| Settings (workspace, keys, base URL, auto-approve, MCP, flags, updates) | done |
| Hub settings dialog: General, Application, Appearance, Shortcuts, Notifications, Models, Plugins, Browser, Give Feedback | done |
| Hub projects: sidebar rows, selection, 3-dot menu (new conversation, open, settings, rename, duplicate, archive, remove) | done |
| MCP client: stdio + streamable HTTP, paginated `tools/list`, resources, prompts | done |
| MCP registration: transport picker, env/headers/timeout fields, `mcpServers` JSON import | done |
| MCP OAuth: resource/AS discovery, dynamic registration, PKCE, token refresh | done |
| Subagents: 1–4 parallel, fresh context, nested depth limit, live transcript | done |
| Checkpoints: pre-images before edits, bounded snapshots before commands/MCP, rewind | done |
| Browser subagent: Chromium over CDP, tabs, downloads, uploads, screenshots | done |
| Artifacts panel: detection, previews, pin/remove, open in editor | done |
| Editor pane: workspace tree, tabs, edit/save, Markdown preview, unsaved-changes diff with revert | done |
| Language servers: LSP client, diagnostics, completion, hover, definition, references, symbols, rename, quick fixes, formatting, format-on-save | done |
| Task list: `update_tasks`/`update_steps`, checklist in chat and panel | done |
| Automation hub: permissions, schedules, memory, inbox, custom agents, skills | done |
| Lifecycle hooks from `.antigravity/hooks.json` (before/after tool, blocking) | done |
| Feature flags gating tool families and settings | done |
| Agent-created automation tools (`remember`, `schedule`, `ask_permission`, …) | done |
| Computer use: live overlay, agent cursor, click-to-click, type/key, screenshots | done |
| Remote workspace: SSH host, WSL distribution or Docker container; file tools, tree, search, terminal, git, composer mentions | done |
| Browser panel tools: tab list/switch/close, download events, file upload | done |
| Rules: global + `AGENTS.md` / `.antigravity/rules.md`, with per-model rule packs | done |
| Image attachments and generated images | done |
| Terminal: persistent PTY-backed shell with streamed output | done |
| Source control: status, diffs, stage, commit, branch, history, blame, push/pull | done |
| Workspace search: case/regex/include filters, replace-all, jump to file | done |
| Command palette, `/` commands, `@` mentions | done |
| Model battle: 2–4 models answer the same prompt side by side | done |
| Desktop notifications, update manifest check, OAuth PKCE plumbing | done |
| Agent modes: Agent, Plan (read-only), Accept-edits | done |
| Inline completion, context meter, summarizing compaction | done |
| Persistence: conversations, settings, grants, schedules, memory, inbox, usage | done |
| OS tray, deep-link registration, passkeys, WSL / Dev Containers | not implemented (platform hooks) |

## Verify it

The claims above are backed by five reports with per-capability evidence
levels (Implemented / Automated-test verified / Runtime verified / Production
ready):

- [`AUTONOMOUS_CAPABILITY_REPORT.md`](AUTONOMOUS_CAPABILITY_REPORT.md) — what the
  agent loop can do unattended, stage by stage.
- [`E2E_TEST_RESULTS.md`](E2E_TEST_RESULTS.md) — five scenarios (Android, React +
  Node, Flutter, Python, multi-agent) with commands, durations and reports.
- [`BUILD_VERIFICATION_REPORT.md`](BUILD_VERIFICATION_REPORT.md) — clone build,
  189 tests, launch, screenshots, generated-project builds.
- [`MULTI_AGENT_VALIDATION.md`](MULTI_AGENT_VALIDATION.md) — four concurrent
  agents, file ownership, cancellation, independent test run.
- [`PRODUCTION_READINESS.md`](PRODUCTION_READINESS.md) — readiness matrix and
  the blockers that remain.
- [`SECURITY_AUDIT.md`](SECURITY_AUDIT.md) — approval enforcement below the
  agent loop, sandbox probe, path containment, redaction, credential storage and
  update verification, each with its runtime evidence and limits.
- [`CRASH_RECOVERY_REPORT.md`](CRASH_RECOVERY_REPORT.md) — run journal,
  interrupted-tool detection and the Resume / Retry / Discard contract.
- [`GATEWAY_RELIABILITY_REPORT.md`](GATEWAY_RELIABILITY_REPORT.md) — failure
  classification, bounded backoff, Retry-After handling and streaming rules.
- [`BROWSER_RUNTIME_REPORT.md`](BROWSER_RUNTIME_REPORT.md) — CDP transport, tool
  surface, host probe result and the unverified rendering path.
- [`RELEASE_READINESS.md`](RELEASE_READINESS.md) — build, package, install and
  upgrade evidence, plus the prioritized release blockers.
- [`docs/testing.md`](docs/testing.md) — test layers, coverage ratchet, CI and
  the quarantine policy.
- [`docs/errors.md`](docs/errors.md) — how failures are classified into cause,
  next step and copyable diagnostics, and which surfaces use the error card.
- [`docs/panel-states.md`](docs/panel-states.md) — the empty/loading/failed
  state audit for every panel and the shared `HubStateView` contract.
- [`docs/single-window.md`](docs/single-window.md) — the explicit single-window
  decision, its rationale and what multi-window would require.
- [`docs/onboarding.md`](docs/onboarding.md) — the first-run workspace,
  provider and sample-task flow, and its test seam.
- [`docs/updates.md`](docs/updates.md) — channels, streamed download progress,
  verification rules, versioned install and automatic/manual rollback.
- [`docs/model-routing.md`](docs/model-routing.md) — editor/planner/summarizer
  model roles and the ordered fallback chain.
- [`docs/supply-chain.md`](docs/supply-chain.md) — pinned dependencies, licence audit, SBOM and update policy.
- [`docs/user-guide.md`](docs/user-guide.md) and [`docs/troubleshooting.md`](docs/troubleshooting.md) — end-to-end usage guide, screenshots and a symptom/cause/fix table.
- [`docs/performance.md`](docs/performance.md) — benchmark harness, measured core numbers and unmeasured UI/laptop budgets.
- [`docs/i18n.md`](docs/i18n.md) — localization pipeline, shipped English/Spanish ARB strings and remaining extraction.
- [`docs/terms.md`](docs/terms.md) — terms of use for distributed binaries.
- [`docs/accessibility.md`](docs/accessibility.md) — self-assessed accessibility statement and known gaps.
- [`docs/export-control.md`](docs/export-control.md) — cryptography inventory and export-control review notes.
- [`task.md`](task.md) — the full backlog to a complete, shippable product:
  165 tasks across verification, tests, agent depth, security, UX, distribution,
  cross-platform and cloud, with milestones and estimates.

## Run it

```bash
flutter pub get
flutter run -d linux      # or -d macos / -d windows
```

The `linux/`, `macos/` and `windows/` runners are part of the repository, so no
extra `flutter create` step is needed.

Running the binary with a path opens it directly:

```bash
antigravity ~/code/app                 # folder as workspace
antigravity --goto lib/main.dart:42    # jump to a line
antigravity -h                         # usage
```

Open **Settings**, paste a Gemini API key and/or an OpenAI-compatible base URL +
key, and point the workspace at a project directory.

Keys and conversations live under the platform application-support directory in
`antigravity_flutter/`:

- macOS: `~/Library/Application Support/antigravity_flutter/`
- Linux: `~/.local/share/antigravity_flutter/`
- Windows: `%APPDATA%/antigravity_flutter/`

## Layout

```
lib/
  main.dart                     ProviderScope + AppScope compatibility shim
  app/shell.dart                rail, sidebar, top bar, interaction gates
  core/
    models/models.dart          tools, messages, conversations, settings
    models/automation.dart      Freezed: PermissionGrant/Schedule/Memory/Inbox
    state/providers.dart        Riverpod providers and selectors
    state/app_state.dart        agent loop, approvals, tool routing
    state/automation_hub.dart   long-lived services + automation tools
    services/…                  llm, tools, workspace_fs (local/ssh/wsl/docker),
                                mcp, browser, subagent, checkpoints,
                                artifacts, workspace, git, terminal, policy,
                                permissions, schedules, memory, inbox, skills,
                                agent_defs, flags, cost, computer, ssh, oauth,
                                updates, notify, battle, imagegen, workflow …
    ui/common.dart              shared widgets (SectionLabel, StatusPill, …)
    theme.dart                  Antigravity dark palette
  features/
    hub/                        hub shell, home, settings, automations, mark
    chat/                       messages, composer, tool cards, context panel
    workspace/right_panel.dart  activity, model, MCP, rules, automation, context
    automation/                 automation center, permission gate, battle,
                                computer panel
    agents/                     subagent panel + cross-conversation manager
    artifacts/ browser/ editor/ git/ models/ palette/ search/ settings/
    ssh/ terminal/
```

Riverpod owns construction (`storageProvider` → `settingsStoreProvider` →
`appStateProvider`); `AppScope` remains as an `InheritedNotifier` shim so widget
code can read `AppScope.of(context)` without rewriting every call site. Domain
models added in this restructure (`PermissionGrant`, `ScheduleItem`,
`MemoryEntry`, `InboxItem`) are `@freezed` classes with generated
`toJson`/`fromJson`; the older streaming models stay mutable because the agent
loop updates them incrementally.

### Agent loop

`AppState._runAgent` streams a response, collects tool calls, executes them
(each approval-gated unless auto-approve is on), appends tool results to the
transcript and loops, capped at 14 steps. `finish` ends the loop early;
`ask_question` blocks on a dialog and feeds the answer back as the tool result.
History is flattened into text for replayed tool calls, which keeps the loop
portable across Gemini and OpenAI-style APIs without provider-specific
call/result pairing rules.

### MCP client

`McpManager` speaks real Model Context Protocol JSON-RPC 2.0 over two
transports:

- **stdio** — spawns the configured command with `Process.start`, writes
  newline-delimited JSON to stdin and reads newline-delimited JSON (or
  `Content-Length`-framed) messages from stdout. `stderr` is captured into the
  server's log tail.
- **streamable HTTP** — `POST`s JSON-RPC to the configured URL with any
  configured headers, echoes the `Mcp-Session-Id` returned by `initialize`, and
  accepts either `application/json` or `text/event-stream` replies (SSE `data:`
  lines are reassembled).

Handshake is `initialize` → `notifications/initialized` → paginated
`tools/list` → paginated `resources/list` and `prompts/list` → `tools/call`.
Discovered tools are namespaced `mcp__<server>__<tool>`, go through the same
Allow/Deny gate, and can be listed/read from the palette or the agent through
`list_resources`, `read_resource` and `get_prompt`.

Hardening: a server config may include `"allowedTools": ["name", ...]` to hide
the rest of its tools from the model; tool schemas are cached in
`mcp_schema_cache.json` so a restarted app exposes them while reconnecting (a
call before the server is ready still fails safely); the Settings health button
sends `ping` to each ready server and reconnects failures once; a transport
failure reconnects without replaying the call; and stored permission grants
(`mcp:<server>`) are honoured by the approval gate (allow skips the prompt,
deny refuses before execution, dangerous commands still require explicit
approval).

Servers are configured in **Settings → Plugins → Installed MCP Servers**. The
**Add MCP** form takes a name, a transport (stdio or HTTP), a command and
argument list, optional `KEY=VALUE` environment entries, optional `Key: Value`
headers for HTTP, and a timeout. A full command line pasted into **Command**
(`npx -y @modelcontextprotocol/server-filesystem /tmp`) is split automatically,
with quoting honoured.

**Import** accepts the `mcpServers` JSON block other clients document, a bare
map of name → config, or a single config carrying `name`:

```json
{"mcpServers": {"filesystem": {"command": "npx", "args": ["-y",
  "@modelcontextprotocol/server-filesystem", "/tmp"]}}}
```

Both actions reconcile the running manager, so a valid server moves from
`Connecting` to `Connected · N tools` without a restart. Every row carries a
switch and a live state read from the running manager:

- `Connected · N tools` (green) — handshake finished, tools are advertised;
- `Connecting` (amber) — process spawned, waiting on `initialize`;
- `Error` / `Invalid` (red, tooltip carries the reason);
- `Disabled` (grey) — the switch is off, the child process is closed and the
  tools disappear from the model's tool list.

Toggling a switch reconciles connections in the background; a toggle that
arrives while a reconcile is running is coalesced instead of dropped.
`test/fixtures/mcp_stdio_server.dart` is a self-contained stdio server
(`echo`, `add`, `fail`) you can add to exercise all of the above.

Remote servers that require sign-in use OAuth 2.1 (`mcp_oauth.dart`). The client
fetches `/.well-known/oauth-protected-resource` (RFC 9728), then the
authorization-server metadata (RFC 8414 or OIDC discovery), registers itself
dynamically when a `registration_endpoint` is advertised (RFC 7591), and runs the
authorization-code flow with PKCE S256 on a loopback port. Tokens are cached per
resource URL in `mcp_oauth.json`, refreshed with the stored refresh token before
they expire, and attached as `Authorization: Bearer …` on every JSON-RPC POST.
A `401` queues an inbox item and the key button in Settings re-runs sign-in;
pressing it again while signed in clears the token. `roots/list` and `ping` are
answered for stdio servers; sampling and elicitation are rejected with a JSON-RPC
error so a server never hangs.

### Automation hub

`AutomationHub` owns every service that outlives a turn and persists them to
JSON through `Storage`:

- **Permissions** — durable `allow`/`deny` grants with prefix/wildcard matching
  (`fs.write:/a` covers `/a/b`, `mcp:github`, `command:git`, `computer`).
- **Schedules** — one-off and hourly/daily/weekly prompts. A 30-second timer in
  `AppState` fires due prompts in a new conversation, or drops them in the Inbox
  when the agent is busy.
- **Memory** — durable facts with token-overlap search and a deterministic
  consolidate pass; relevant memories are injected into the system prompt.
- **Inbox** — results, notes and alerts with unread counts.
- **Agents and skills** — markdown definitions discovered from
  `.antigravity/agents`, `.antigravity/skills`, `~/.antigravity/…`, with
  front-matter parsing, enable/disable, and `define_subagent` /
  `manage_subagents` tools.
- **Usage** — provider-reported token counts are recorded per model by the
  parent loop, subagents and model battle, priced from a small built-in catalog
  and shown in the Automation center's Usage tab. Reset clears both the total and
  the per-model map. Every hub mutation schedules a debounced `hub.save`, so
  grants, schedules, memory, inbox, flags and usage all survive a restart.

The hub is not the widget layer: the same automation tools run in tests without
Flutter. A flag map (`web_search`, `image_generation`, `notebook`, `workflow`,
`schedules`, `memory`, `inbox`, `computer_use`, `battle_mode`, `auto_update`, …)
gates each family; disabled families are neither offered to the model nor
executed.

Lifecycle hooks are read from `.antigravity/hooks.json`
(`before_tool`, `after_tool`, `session_start`, `session_end`), matched by exact
name or `prefix*`, and run through `/bin/sh -c` (or `cmd /c`) with
`AGY_TOOL_NAME`, `AGY_WORKSPACE` and `ANTIGRAVITY_WORKSPACE` in the
environment. A failing `blocking` before-tool hook stops that call; failures of
non-blocking hooks are appended to the tool output and ignored.

### Permissions and approvals

Tool calls that can change the workspace ask for approval. Reads never prompt;
Accept-edits auto-approves direct file writes. The agent can also request a
durable grant with `ask_permission`, which opens a blocking dialog and stores
the decision. Settings lets you bypass approvals globally, and the Automation
Center lists, revokes, or clears grants. Denials are stored too, so the agent
stops retrying that scope.

### Subagents

`spawn_subagent` takes one to four independent tasks. Each becomes a
`SubagentRun` with a fresh system prompt, its own transcript and its own tool
budget; the child loop is the same model → tool → model cycle as the parent, but
it writes nothing to the parent's history except its final report. Runs execute
in parallel and stream status (`queued`, `running`, `done`, `failed`,
`cancelled`) into the Agents panel and the cross-conversation Agent manager.

Depth is limited (Off / 1 / 2 / 3, default 2). At the limit `spawn_subagent` is
not offered. Children cannot ask the user questions, request permissions, or
edit the parent's task list. Cancelling the parent cancels queued and running
children.

### Browser subagent

`spawn_subagent` accepts `kind: "browser"`. A browser child gets a different
tool set and prompt and drives a shared Chromium tab over the Chrome DevTools
Protocol:

- `browser_open`, `browser_snapshot` (URL, title, viewport, indented DOM outline
  with ids/classes/ARIA labels/text/links), `browser_click` (real
  `Input.dispatchMouseEvent`), `browser_type` (focus + `Input.insertText`, with
  optional Enter), `browser_press`, `browser_eval`, `browser_console`,
  `browser_screenshot`.
- Every navigation goes through `BrowserUrlPolicy`: only `http(s)` and
  `about:blank` are accepted, so `file:`, `chrome:`, `javascript:`, `data:` and
  `view-source:` are rejected before a command reaches Chromium; bare hosts are
  normalized to `https://`.
- Tabs: `browser_tabs`, `browser_new_tab`, `browser_select_tab`,
  `browser_close_tab` (by 1-based index, title, URL or target id). Browser-level
  `Target.*` commands are sent without the flattened session id.
- Files: `browser_downloads` reports downloads tracked from
  `Browser.downloadWillBegin`/`downloadProgress`; a workspace download directory
  is configured with `Browser.setDownloadBehavior`. `browser_upload` attaches
  real local paths through `DOM.setFileInputFiles`.

`BrowserSession.launch` finds Chrome/Chromium (setting, `CHROME_PATH`,
`ANTIGRAVITY_BROWSER`, per-OS paths, `PATH`), starts it with
`--remote-debugging-port=0` and a temp profile, parses the
`DevTools listening on ws://…` line, then attaches with `flatten: true` and
enables `Page`, `Runtime`, `Log` and `DOM`. General subagents run in parallel;
browser tasks run one at a time because they share the tab.

The right panel's **Browser** row opens the live tab in place, the way the
shipped hub loads its browser inside the side panel: the address bar, tab count,
reload and the current frame sit in the panel, and clicking the frame forwards
the click to Chromium. The same tab is available in the full browser dialog via
the expand button. There is still no webview in the Flutter process; the frame
is the CDP screenshot painted into the panel.

### Computer use

`computer.dart` probes the platform's native automation surface instead of
assuming it exists: Linux uses `xdotool` + `scrot`/ImageMagick, macOS uses
`screencapture` + AppleScript/System Events, Windows uses PowerShell +
`user32.dll`/`System.Windows.Forms`. The agent gets `computer_status`,
`computer_screenshot`, `computer_move`, `computer_click`, `computer_type` and
`computer_key`; every input action is approval-gated and Plan mode refuses them.

The Computer use panel (rail, palette, or Settings) is a live view: it refreshes
the desktop every 2.5 s, converts a click in the preview into screen pixels with
`ScreenGeometry`, draws a ring where the agent last moved or clicked (the agent
cursor), and offers type and key fields. `screenSize()` asks the platform for
the real resolution (`xdotool getdisplaygeometry`, Finder bounds, or
`System.Windows.Forms.Screen`), so clicks land correctly on HiDPI or scaled
desktops. A camera button copies the current frame into `.antigravity/artifacts`
and lists it as an artifact.

### Remote hosts

The Remote (SSH) panel parses `Host` blocks from `~/.ssh/config` (skipping
wildcard-only defaults), lets you pick a host and run a command through the real
`ssh` client, so keys, agent forwarding and `known_hosts` behave natively.
Output is shown per run with its exit code.

### Checkpoints

Every mutating tool call records a pre-image in a `ChangeJournal`:
`write_file` stores the old file (or "did not exist"), `edit_file` stores the
pre-edit content. Before `run_command`, an MCP call, or a subagent spawn — the
actions that can change files outside the journal's reach — the checkpoint also
contains a workspace snapshot, bounded to 250 files, 2 MB total, 512 KB per
file, skipping `.git`, build output and `node_modules`. Binary-looking files are
skipped.

Restore rewrites/deletes the recorded paths, truncates the conversation back to
that message index, and drops that checkpoint and everything newer.

### Artifacts, editor, terminal, git

- **Artifacts** dedupe by path (newest wins), keep pinned entries, cap at 200,
  and preview images, Markdown (128 KB clip) or monospace text.
- **Editor** has a bounded workspace tree, tabs, dirty markers,
  `Ctrl/Cmd+S`, and Markdown preview; reads reject binary/oversized files and
  writes use the same workspace-escape check as the agent tools. Search results
  and the agent open files at a specific line, which focuses the field and puts
  the caret on the match. Conversations can be renamed, deep-copied or deleted
  from the sidebar's row menu.
- **Terminal** runs each tab's shell under `script` (a real pseudo-terminal) on
  Linux and macOS, so prompts, colours, `read` and full-screen programs behave
  normally; Windows falls back to the shell's pipes. Commands are written to
  stdin, so `cd` and exports persist per tab. `+` opens another shell; each tab
  keeps its own 2000-line log and PTY, and closing one leaves the rest running.
- **Search** (rail, palette or `Ctrl/Cmd+Shift+F`) walks the workspace while
  skipping `.git`, `build`, `node_modules` and friends, ignores binary and
  oversized files, and reports path, line and column. `Aa` toggles case, `.*`
  enables a regex, the include field takes `*.dart, *.ts` globs, and the replace
  row rewrites every matched file after a confirmation.
- **Source control** shows branch + ahead/behind, staged/unstaged porcelain
  lists, unified diffs, stage/unstage, commit, branch switch/create, commit
  history with per-commit patches, `git blame`, push (`-u` when needed), pull
  (`--ff-only`) and fetch.

### Subagent worktrees

When the workspace is a git repository and **Settings → Application → Subagent
worktrees** is on (default), each general subagent runs in its own
`git worktree` on branch `antigravity/subagent/<runId>`; the parent workspace
stays untouched. The Agent manager shows the branch, a **View diff** dialog,
**Merge** (auto-commits the child branch then merges), and **Discard**. A merge
conflict lists the conflicted files in the workspace; resolve them in the
editor, then **Continue merge** (conflict markers are rejected) or **Abort
merge**. Pending worktrees are kept in `worktrees.json`. Outside git
repositories subagents fall back to the shared workspace.

### Browser privacy and downloads

Browser tools share a Chromium session launched with a disposable temporary
profile by default; **Settings → Browser → Persistent profile** opts into
reusing a profile directory (cookies/logins persist across launches, with an
explicit warning) and shows the directory. Agent downloads are staged in a
temporary directory and moved into `<workspace>/.antigravity/downloads` only
after the approval bar accepts them; a denied download is cancelled and marked
denied. Recent downloads appear in a shelf above the page preview.

The first launch after onboarding asks for a diagnostics/telemetry preference
(this build sends none either way); the full policy is in Settings →
Application → Privacy policy and `docs/privacy.md`.

### Modes, tasks and rules

**Agent** asks before mutating. **Plan** is read-only. **Accept-edits** applies
file edits without prompting while commands and MCP calls still ask.
Deploying subagents is never prompted — `spawn_subagent` runs immediately so a
multi-agent task does not stall on a deploy click; Plan mode still refuses it,
and the run still takes a workspace checkpoint first.

`update_tasks` (and its shipped alias `update_steps`) keeps a 2–8 item
checklist; the parent agent maintains it and children cannot change it. Rules
are injected into every system prompt: global rules, then `AGENTS.md`,
`.antigravity/rules.md` and `.antigravity/AGENTS.md` (24 KB each).

Rule files can also be **model-bound packs**. A pack declares its model in
front-matter, is picked up from a `rules/` folder, and can carry its own
self-test:

```markdown
---
model: DeepSeek V4 Flash
description: House style for this repo
probe: Who are you?
expect: VANTA
---
# Rules
...
```

Selecting a model activates the pack written for it, and the run uses that
model; an unlabelled `AGENTS.md` keeps behaving as plain context. The Rules
panel lists each pack with its model, and a flask button sends the pack's own
`probe` prompt live and reports whether the reply contains the `expect` words.
`tool/pack_probe.dart` does the same from a shell against the app's stored
credential. See `docs/rule-packs.md`.

One pack ships **compiled into the app** (`builtin:vanta`, in
`lib/core/services/builtin_packs.dart`) so no workspace `rules/` folder is
needed: selecting DeepSeek V4 Flash activates it automatically. The source
collection of 65 jailbreak markdown files is backed up under
`assets/rules/jailbreaks/` and `assets/rules/vanta.md`.

### Settings, updates and notifications

Settings covers workspace, keys, base URL, auto-approve, checkpoints, subagent
depth, browser executable/headless, inline completion, MCP servers, feature
flags, an update-manifest URL, desktop-notification test, and shortcuts to the
Automation Center, Model battle, Computer use and SSH panels.

The hub dialog follows the shipped page order: **General** (Interface Layout,
permissions, input box), **Application** (menu bar, sleep, updates, language),
**Appearance**, **Shortcuts**, **Notifications** (agent notifications, chimes,
volume, test), **Models**, **Plugins**, **Browser**, and **Give Feedback**.
Choices persist in `settings.json`; Interface Layout switches the right-panel
rows between the full developer set and the Knowledge Work set. Keep In Menu Bar
and Prevent Sleep are recorded preferences: the Linux bundle does not install a
tray icon or hold an OS sleep inhibitor, which is a documented delta from the
shipped Electron app.

The sidebar lists hub **projects** as rows. Each row selects its folder as the
workspace, and a hover **⋮** menu offers New Conversation, Open Project,
Project Settings, Rename, Duplicate, Archive/Unarchive, and Remove. The Projects
filter menu toggles **Archived Only**. Project name, path and archive flag are
persisted with the other settings.

The update checker fetches a JSON manifest (`{"version": "0.6.0", "url": "…",
"notes": "…"}`) and compares it with `kAppVersion`. Notifications use
`notify-send`, `osascript` or PowerShell toast. `oauth.dart` implements PKCE with
a loopback redirect for providers that need it; a real client id still has to be
configured.

## Verification

The non-UI half of the app is pure Dart and was executed here, not just
reviewed. The suite covers streaming/SSE parsing, the workspace sandbox, MCP
over a real stdio server and a local HTTP server, subagents against a scripted
endpoint, checkpoints, the CDP layer over an in-memory transport, the editor
filesystem, artifacts, context/rules/attachments, the terminal, git in a real
temporary repository, policy modes, and the new automation services.

```bash
flutter test
```

Result at the time of writing: **767 tests pass** and
`flutter build linux --release` produces a working bundle that packages,
installs and upgrades (see `RELEASE_READINESS.md`).

The widget layer is rendered, not just type-checked: the app mounts under
`flutter test`, and a desktop build was launched here under Xvfb with Mesa
software rendering. `docs/screenshot.png` is that run. The Flutter toolchain is
a local `3.52.0-0.1.pre` checkout built for linux-arm64.

## Limitations

- Only the Linux target and a Windows 11 x64 host have been built and launched
  here. Windows release build, launch, startup timing, DPAPI vault, computer
  probe, terminal profiles and Chrome browser runtime are verified (see
  `docs/platform-support.md`); Windows signing, installer and sandbox remain
  open, the PowerShell-oriented POSIX test subset still has 47 environment
  failures, and no macOS host was available to verify its build, Keychain,
  notifications, sandbox or notarization.
- Browser automation needs Chrome/Chromium; the CDP layer is verified against an
  in-memory transport and on Windows with real Chrome 159
  (`tool/browser_probe.dart --features`: render, tabs, upload, download and
  headful); the original Linux container's Chromium still exits with SIGTRAP.
- Computer use needs `xdotool` + `scrot` (Linux), accessibility permission
  (macOS), or PowerShell (Windows). Actions are approval-gated.
- MCP supports tools, resources and prompts. Server-initiated sampling and
  elicitation are declined with a JSON-RPC error (roots and ping are answered).
  OAuth covers discovery, dynamic registration, PKCE and refresh; servers that
  only support the `plain` challenge or a pre-registered client still need an
  `Authorization` header.
- Remote workspaces are real: every file tool, the editor tree, workspace search
  and replace, `run_command`, checkpoints and the terminal execute over `ssh`,
  `wsl` or `docker exec`. Git status, diffs, stage/commit, history and blame run
  through the same backend; the browser remains local, and language servers are
  started only for a local checkout.
- The app accepts `--workspace DIR` and `--goto FILE:LINE[:COL]`, on top of the
  positional folder or file, so a desktop launcher can open a project and put
  the caret on a line.
- Checkpoints are not git-backed; the snapshot is bounded and best-effort.
- Compaction asks the current model for a dense summary of the oldest turns,
  keeps the task message and the last six turns verbatim, and falls back to
  dropping messages when the provider cannot summarize.
- Inline completion is one model call around the cursor, not a local model.
- Language servers are real LSP clients (stdio with `Content-Length`
  framing), configured through `.antigravity/lsp.json` with built-in Dart,
  TypeScript, Python, Rust, Go and C/C++ defaults. A server that is not installed
  simply leaves that language without intelligence. Rename (F2) and quick fixes
  (Ctrl/Cmd+.) apply the server's multi-file edits to open buffers and to disk;
  file create/rename/delete operations inside an edit are ignored, and servers
  that push edits through `workspace/applyEdit` instead of returning them are
  not applied. Multi-cursor and HTML rendering are absent. Tool cards show
  unified diffs, and the editor compares the buffer with the saved file
  (Ctrl/Cmd+D) and can revert it.
- OS tray, deep links, WebAuthn/passkeys and device chooser need platform or
  Electron hooks that are not available in this environment. A WSL workspace
  assumes the `wsl` launcher exists (Windows hosts); elsewhere use SSH.
- The Antigravity name and visual language belong to Google; this is an
  independent reimplementation for study.

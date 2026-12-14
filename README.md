# Antigravity, remade in Flutter

A Flutter desktop client that reimplements the parts of Antigravity 2.0 / the
Antigravity IDE that make it feel like Antigravity: an agent workspace with
streaming responses, visible tool calls, approvals, a workspace sandbox, MCP
servers, parallel and browser subagents, restorable checkpoints, an artifacts
panel, a code editor, a terminal, workspace rules, a task list, a command
palette, image attachments, and a model picker with BYOM-style custom models.

The UI is a from-scratch Flutter implementation — no VS Code, no Electron, no
webviews. The agent runtime is a real client for the Gemini API and any
OpenAI-compatible endpoint, with a tool loop that can read/edit files, run
commands, call MCP tools, delegate to child agents, and snapshot the workspace
before changing it.

## What is implemented

| Area | Status |
| --- | --- |
| Desktop shell (nav rail, conversation sidebar, chat, agent side panel) | done |
| Streaming chat with Markdown, thought blocks, live cursor | done |
| Tool-call cards: args, status, duration, output, diffs, Allow/Deny | done |
| Agent loop with Gemini + OpenAI-compatible tool calling | done |
| Model picker grouped by provider, checkmark, refresh from API | done |
| “Add Custom Model” dialog (label, `gemini-api:/models/…`, max tokens, features) | done |
| Custom models persisted and listed in the picker | done |
| Settings (workspace, Gemini key, OpenAI base URL/key, auto-approve) | done |
| Workspace-scoped tools (`run_command`, `read_file`, `write_file`, `edit_file`, `list_dir`, `grep`, `web_fetch`) | done |
| MCP client: stdio + streamable HTTP, tool discovery, paginated `tools/list`, `mcp__server__tool` namespacing | done |
| Subagents: parallel delegated runs, own context window, nested depth limit, live transcript in the Agents panel | done |
| Checkpoints: pre-images before edits, bounded workspace snapshots before commands/MCP, rewind conversation + files | done |
| Browser subagent: real Chromium over CDP — navigate, DOM snapshot, click, type, eval, console, screenshots | done |
| Artifacts panel: detected files/screenshots, kind icons, Markdown/image/text preview, pin/remove, open in editor | done |
| Editor pane: workspace tree, tabs, edit + save, Markdown preview | done |
| Task list: `update_tasks` tool, checklist in chat and the Agent panel | done |
| Rules: global rules in Settings plus workspace `AGENTS.md` / `.antigravity/rules.md` injected each turn | done |
| Image attachments: workspace images sent as Gemini `inlineData` / OpenAI `image_url` | done |
| Terminal panel: persistent shell, streamed output, history recall | done |
| Command palette: actions, conversation search, `Ctrl/Cmd+K` | done |
| Composer: `/` commands (`/new`, `/clear`, `/model`, `/settings`, …) and `@` file mentions | done |
| Agent manager: running/finished subagents across conversations, prompt, result, jump to conversation | done |
| Agent modes: Agent, Plan (read-only), Accept-edits (file edits auto-approved) | done |
| Source control: status, diffs, stage/unstage, commit, branch switch/create | done |
| Inline code completion from the selected model (Settings toggle) | done |
| Context meter, compaction budget per model, attach-file-as-prompt | done |
| Conversation/settings persistence (JSON in app support dir) | done |
| Tab completion, inline diff editor, HTML rendering, multi-cursor editing | not implemented |
| Google account OAuth / plan billing | not implemented (API key only) |

## Run it

```bash
flutter pub get
flutter create --platforms=linux,macos,windows .   # once, generates the runners
flutter run -d linux      # or -d macos / -d windows
```

`flutter create .` only fills in the platform shells (`linux/`, `macos/`,
`windows/`); it leaves `lib/`, `test/` and `pubspec.yaml` untouched.

Then open **Settings** and paste a Gemini API key (aistudio.google.com) and/or
an OpenAI-compatible base URL + key, and point the workspace at a project
directory.

Keys and conversations are stored under the platform application-support
directory in `antigravity_flutter/`:

- macOS: `~/Library/Application Support/antigravity_flutter/`
- Linux: `~/.local/share/antigravity_flutter/`
- Windows: `%APPDATA%/antigravity_flutter/`

## How the custom-model flow was derived

The Antigravity IDE 1.107 bundle (`resources/app/out/jetskiAgent/main.js`)
defines an `Add Custom Model` dialog whose state is pushed to the language
server as `addCustomModel` / `editCustomModel` / `removeCustomModel` and stored
in `customModels`. The fields and constraints in `lib/ui/model_picker.dart`
mirror that dialog:

- **Model Label** — free-form
- **Model URL** — must use the `gemini-api:/models/<id>` scheme
  (`ModelInfo.modelIdFromUrl` parses it)
- **Max Tokens Until Compaction** — recommended 64k–256k, since max output
  tokens are subtracted from the real threshold
- **Features** — Images / Tool Calls / Thinking

Unlike the real app, this clone sends requests straight to the Gemini API with
your key, so there is no account gating (`supportsCustomModels`) and no Cloud
Code proxy.

## Architecture

```
lib/
  main.dart                 app bootstrap + InheritedNotifier scope
  models.dart               ModelInfo, tools, messages, conversations, settings
  theme.dart                Antigravity dark palette
  state/app_state.dart      agent loop, approvals, model/settings state
  services/storage.dart     JSON persistence (+ in-memory fallback)
  services/llm.dart         Gemini SSE client, OpenAI-compatible SSE client
  services/tools.dart       workspace-scoped tool execution, diffs, journal
  services/mcp.dart         MCP client: stdio + streamable HTTP, tool discovery
  services/browser.dart     CDP transport, Chromium launch, browser tools
  services/subagent.dart    child agent loop, parallel runs, transcripts
  services/checkpoints.dart file pre-images, workspace snapshots, rewind
  services/artifacts.dart   artifact detection, previews, dedupe/pruning
  services/workspace.dart   editor file tree, safe read/write, path resolution
  services/attachments.dart image mime/types, attachment loading and bytes
  services/rules.dart       global + workspace rules, composed into the prompt
  services/terminal.dart    persistent shell process with streamed output
  services/git.dart         status parsing, diffs, staging, commits, branches
  services/commands.dart    composer slash-command parsing
  services/policy.dart      mode-aware tool approval and plan-mode rules
  ui/shell.dart             rail, sidebar, top bar
  ui/chat_view.dart         messages, thought blocks, tool cards, diffs
  ui/composer.dart          input, mode, model chip, context meter
  ui/model_picker.dart      model list + custom model dialog
  ui/agents_panel.dart      subagent list/transcript, checkpoint restore, MCP rows
  ui/artifacts_panel.dart   artifact rows + preview dialog
  ui/editor_pane.dart       file tree, tabs, save, Markdown preview
  ui/terminal_panel.dart    shell output, command input, history
  ui/context_panel.dart     task checklist and rules section
  ui/git_panel.dart         source-control section and diff dialog
  ui/command_palette.dart   action + conversation search
  ui/agent_manager.dart     cross-conversation subagent list and detail
  ui/right_panel.dart       activity, subagents, artifacts, checkpoints, MCP, context
  ui/settings_dialog.dart   keys, workspace, permissions, agents, browser, MCP
test/core_test.dart         URL parsing, persistence, tool runner
test/streaming_test.dart    Gemini/OpenAI SSE parsing and request shapes
test/mcp_test.dart          stdio + HTTP transports, tool calls, failure states
test/subagent_test.dart     child loop, parallel runs, cancellation, recovery
test/checkpoints_test.dart  journal pre-images, snapshots, rewind, pruning
test/browser_test.dart      CDP command/event flow over a fake transport
test/workspace_test.dart    file tree bounds, safe paths, text/binary reads
test/artifacts_test.dart    classification, dedupe/caps, previews, persistence
test/context_test.dart      tasks, rules loading/composition, attachments
test/terminal_test.dart     persistent shell, cwd, streamed output
test/git_test.dart          status parsing, staging, diffs, commit, branches
test/policy_test.dart       mode-aware approval and plan-mode rules
```

### Agent loop

`AppState._runAgent` streams a response, collects tool calls, executes them
(each approval-gated unless auto-approve is on), appends tool results to the
transcript and loops, capped at 14 steps. History is flattened into text for
replayed tool calls, which keeps the loop portable across Gemini and
OpenAI-style APIs without provider-specific call/result pairing rules.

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
`tools/list` (following `nextCursor`) → `tools/call`. Discovered tools are
namespaced `mcp__<server>__<tool>` so two servers can expose the same tool name;
those names are fed to the model as ordinary tool specs and go through the same
Allow/Deny gate and the same text-result flattening as built-in tools.

Servers are configured in **Settings → MCP servers**: name, transport,
command/args/env or URL/headers, timeout, enabled. A disabled or malformed
server becomes a visible state (`disabled` / `invalid`) instead of an exception,
and a server that fails to start shows its error in both the settings row and
the right panel.

### Subagents

`spawn_subagent` takes one to four independent tasks. Each becomes a
`SubagentRun` with a fresh system prompt, its own transcript, and its own tool
budget; the child loop is the same model → tool → model cycle as the parent, but
it writes nothing to the parent's history except its final report. Runs execute
in parallel and stream status updates (`queued`, `running`, `done`, `failed`,
`cancelled`) into the Agents panel, where a row opens the full transcript,
per-step tool cards and the report.

Depth is limited (setting: Off / 1 / 2 / 3 levels, default 2) so a child cannot
spawn grandchildren forever; at the limit `spawn_subagent` is not offered to the
child at all. Cancelling the parent cancels queued and running children.

### Checkpoints

Every mutating tool call records a pre-image in a `ChangeJournal`:
`write_file` stores the old file (or "did not exist"), `edit_file` stores the
pre-edit content. Before `run_command`, an MCP call, or a subagent spawn — the
actions that can change files outside the journal's reach — the checkpoint also
contains a workspace snapshot, bounded to 250 files, 2 MB total, 512 KB per
file, skipping `.git`, build output and `node_modules`. Binary-looking files are
skipped.

A checkpoint is attached to the conversation with the message index at which it
was taken. **Restore** rewrites/deletes the recorded paths, truncates the
conversation back to that message index, and drops that checkpoint and everything
newer. Checkpoints are pruned to keep the persisted JSON bounded.

### Browser subagent

`spawn_subagent` accepts `kind: "browser"` per task. A browser child gets a
different tool set and prompt and drives a shared Chromium tab over the Chrome
DevTools Protocol:

- `browser_open`, `browser_snapshot` (URL, title, viewport, indented DOM outline
  with ids/classes/ARIA labels/text/links), `browser_click` (real
  `Input.dispatchMouseEvent`), `browser_type` (focus + `Input.insertText`, with
  optional Enter), `browser_press`, `browser_eval`, `browser_console` and
  `browser_screenshot` (PNG into `.antigravity/artifacts/`).

`BrowserSession.launch` finds Chrome/Chromium (explicit setting, `CHROME_PATH`,
`ANTIGRAVITY_BROWSER`, per-OS install paths, then `PATH`), starts it with
`--remote-debugging-port=0` and a temp profile, parses the
`DevTools listening on ws://…` line, then `Target.createTarget` →
`Target.attachToTarget {flatten:true}` and enables `Page`, `Runtime`, `Log`.
Commands are correlated by id, page loads by `Page.loadEventFired`, and console
events feed a bounded buffer.

General subagents still run in parallel; browser tasks run one at a time because
they share the tab. The CDP plumbing takes a `CdpTransport`, so tests exercise
the whole command/event flow with an in-memory transport, without a browser.

### Artifacts

Files written by `write_file`/`edit_file`, editor saves and browser screenshots
become `Artifact`s on the conversation: workspace-relative path, kind from the
extension (code/markdown/html/json/data/image), size, source tool, pinned flag.
The panel shows the newest 12 with icons and sizes; the preview dialog renders
images with `Image.file` (zoomable), Markdown with the Markdown widget, and
everything else as selectable monospace text with a 128 KB clip. Artifacts
dedupe by path (newest wins), pinned entries survive pruning, and the list is
capped at 200.

### Editor pane

A togglable workspace editor (rail button or the Artifacts header): a file tree
with directory expansion, `Ctrl/Cmd+S` save, dirty markers, tabs, and a Markdown
preview toggle. The tree is bounded (6 levels, 1200 entries) and skips VCS/build
directories; reads reject binary files and oversized files; writes resolve
through the same workspace-escape check as the agent tools. Opening an artifact
from its preview jumps to the file in the editor.

### Agent modes

The composer's mode chip changes how the loop behaves. **Agent** runs tools and
asks for approval on mutating calls (unless auto-approve is on). **Plan** is
read-only: filesystem/command/MCP calls are denied with an explanation and the
model is told to present a plan; `update_tasks` still works. **Accept-edits**
applies `write_file`/`edit_file` without prompting while commands and MCP calls
keep the normal approval rule. Reads never prompt in any mode.

### Tasks, rules and terminal

`update_tasks` keeps a 2–8 item checklist on the conversation. The parent agent
is told to call it at the start of multi-step work and update statuses as it
goes; the checklist renders above the composer and in the Agent panel, and
clicking an item cycles pending → in progress → done. Child agents cannot
change the parent's list.

Rules are injected into every system prompt: global rules from Settings, then
`AGENTS.md`, `.antigravity/rules.md` and `.antigravity/AGENTS.md` when present
(each clipped at 24 KB). The same rules are appended to subagent system prompts.
The Agent panel lists what was loaded and can reopen a rules file in the editor.

The terminal panel (`Ctrl/Cmd+J`, rail button, or the palette) starts one shell
per app session in the workspace and streams stdout/stderr into a bounded log.
Because the shell's stdin stays open, `cd` and exported variables persist
between commands; ↑/↓ recall commands.

The command palette (`Ctrl/Cmd+K`) searches actions (new conversation, settings,
panels, model picker, reload rules, reconnect MCP) and conversation titles and
message text.

The agent manager (hub icon in the rail/top bar, or the palette) lists every
subagent run across conversations with status, elapsed time, step count, prompt
and result, and jumps to the owning conversation.

The composer understands `/` commands at the start of a message — `/new`,
`/clear`, `/model`, `/settings`, `/editor`, `/terminal`, `/panel`, `/rules`,
`/mcp` and `/help` — and `@` mentions: typing `@` or pressing the `@` button
opens a searchable list of workspace files and inserts `@path` at the cursor.

### Source control

The Agent panel includes a git section backed by the real `git` binary in the
workspace: branch + ahead/behind, staged and unstaged change lists with
porcelain status letters, click-to-view unified diffs (with a synthetic diff for
untracked text files), per-file and bulk stage/unstage, a commit box, `git init`
for non-repositories, and branch switch/create. Diffs open in a selectable,
colour-coded dialog; reads and writes stay inside the configured workspace.

### Tool sandbox

All relative paths resolve against the configured workspace and paths that
escape it are rejected. Commands run with `/bin/sh -c` and a timeout; outputs
are clipped before they enter the transcript. This is a practical guard rail,
not an OS sandbox — run the app inside a container/VM if you need isolation.

## Verification

The non-UI half of the app is pure Dart, so it was executed here rather than
just reviewed: `lib/models.dart`, `lib/services/llm.dart`,
`lib/services/tools.dart`, `lib/services/mcp.dart`,
`lib/services/subagent.dart`, `lib/services/checkpoints.dart`,
`lib/services/browser.dart`, `lib/services/workspace.dart`,
`lib/services/artifacts.dart`, `lib/services/rules.dart`,
`lib/services/attachments.dart`, `lib/services/terminal.dart`,
`lib/services/git.dart` and `lib/services/commands.dart` were compiled by the
Dart 3.14 SDK and driven against local `HttpServer` instances and a real
spawned MCP server.

```bash
flutter test        # once the SDK is installed
```

- `test/streaming_test.dart` — 7 cases: text/thought/function-call parsing,
  Gemini request shape (system prompt, tools, replayed tool calls), provider
  error bodies, missing key, model listing, and OpenAI tool-call deltas
  reassembled across chunks (including the `[DONE]` sentinel).
- `test/core_test.dart` — custom-model URL parsing, conversation round-trip,
  `flattenToolCalls`, and the sandbox (`write`→`read`→`edit`, path escape
  rejection, `list_dir`, `grep`, `run_command` exit codes).
- `test/mcp_test.dart` — drives a real stdio MCP server
  (`test/fixtures/mcp_stdio_server.dart`, spawned with the Dart executable)
  through initialize, `tools/list`, `tools/call`, `isError` results and an
  unknown tool; drives a local HTTP MCP server that answers `tools/list` with
  SSE and asserts the session id is echoed on every post-initialize request;
  checks invalid, disabled and unstartable servers surface as states rather
  than throwing.
- `test/subagent_test.dart` — scripted Gemini SSE endpoint: a child reads a
  file, replays the tool result in its second request, and reports; cancellation
  stops before any model call; `runAll` runs two children in parallel; a failed
  tool call is recorded and the child recovers.
- `test/checkpoints_test.dart` — journal pre-images for `write_file` and
  `edit_file`, restore deleting created files, snapshot skipping `.git`/
  `node_modules`/binaries, rewind truncating messages and dropping newer
  checkpoints, pruning, and checkpoint JSON round-trip.
- `test/browser_test.dart` — an in-memory CDP transport drives attach, load-event
  waiting, snapshot, center-point clicks, typing + Enter, screenshot file
  writing, console/exception capture and DevTools error propagation.
- `test/workspace_test.dart` — tree sorting/skip list, depth and entry bounds,
  flattened file listing, path-escape rejection, text round-trip and binary
  refusal.
- `test/artifacts_test.dart` — extension classification, relative paths, dedupe
  and cap, pinned pruning, preview clipping, HTML-to-text, JSON round-trip.
- `test/context_test.dart` — task JSON/round-trip and `parseTaskList`
  normalization/caps, slash-command parsing (known/unknown/arguments), rules
  composition and discovery of `AGENTS.md` + `.antigravity/rules.md`,
  attachment path/mime/size validation and byte reads.
- `test/terminal_test.dart` — a real persistent shell runs commands, keeps the
  working directory and streams bare output lines.
- `test/git_test.dart` — a real temporary repository: non-repo detection,
  untracked/staged/modified porcelain parsing, staged and worktree diffs,
  stage/unstage all, commit, and branch create/switch.
- `test/policy_test.dart` — read/write classification, plan-mode blocking,
  Accept-edits auto-approval for file edits, and the global auto-approve path.

All 72 cases pass. The widget layer was then type-checked with `dart analyze`
against the Flutter 3.50 framework sources (see below), which caught four more
compile errors:

1. tool failures thrown inside an `async` tool escaped the agent loop, because
   the switch returned futures without `await`;
2. Gemini history emitted two `text` parts per assistant turn (answer + tool
   transcript) instead of one flattened part;
3. `ui/shell.dart` used `GradientAvatar`/`IconSquareButton`/`StatusPill`/
   `SectionLabel` without importing `common.dart`, and `ui/composer.dart` used
   `AppState` without importing `state/app_state.dart`;
4. `ChatMessage.isError` was `final` but the run loop sets it when a provider
   call fails.

`dart analyze lib` now reports 0 errors and 0 warnings.

### How the widget layer was type-checked on aarch64

The Flutter toolchain is x64-only, but the framework itself is pure Dart. The
x64 SDK archive was downloaded, its `packages/flutter` + `bin/cache/pkg/
sky_engine` sources were extracted, and the arm64 Dart SDK was pointed at them
through a hand-built `.dart_tool/package_config.json`. That gives a real
resolver (not just a parser) for `dart:ui`, `material`, `flutter_markdown`,
`path_provider` and `http`, so API misuse in this code — wrong constructor
argument, wrong setter, missing import — is caught exactly as `flutter analyze`
would.

## Notes and limitations

- This machine (aarch64 Linux under PRoot) cannot run the Flutter SDK: the Flutter
  Linux archives are x64-only host builds, so the widget layer was parsed,
  formatted and reviewed here but not compiled or rendered. Build the UI on a
  normal desktop; the agent runtime underneath is already covered by the tests
  above.
- The tool loop is intentionally simple: one tool batch per model turn, no
  parallel tool execution inside a single agent. Subagents are the parallelism
  mechanism; browser subagents share one tab and run serially. The main chat
  also runs one agent at a time: you can switch conversations while it streams
  (the Agent manager tracks it), but a second send waits until that run ends.
- Inline completion is a single model call on the text around the cursor, not a
  fast local model; it is available from the editor's toolbar via the
  completion setting, not on every keystroke.
- The terminal is a plain shell attached to pipes (no PTY), so full-screen TUI
  programs (vim, top) do not render; line-oriented commands work.
- Browser automation needs Chrome/Chromium installed. This host has neither, so
  the CDP layer was verified against an in-memory transport; the launch path
  (`findBrowserExecutable` + `DevTools listening on …` parsing + websocket
  attach) is the same code a desktop build runs.
- The editor is intentionally small: no inline diffs, multi-cursor, LSP or HTML
  rendering. It edits and saves text and previews Markdown.
- Artifact detection is path-based (tools/editor/screenshots), not a filesystem
  watcher; files a command writes without being named are not auto-added.
- MCP supports tools only (`tools/list` + `tools/call`); resources, prompts,
  sampling and server-initiated requests are not implemented. OAuth discovery
  for HTTP servers is not implemented — configure an `Authorization` header.
- Checkpoints are not git-backed: the journal covers edits made through the
  agent's tools, and the workspace snapshot is a bounded best-effort capture,
  so files outside that budget are not restored.
- Compaction is a crude trim (oldest messages dropped once the model's budget is
  exceeded), not a summarization pass like the original.
- Gemini requests can be pointed at a local gateway
  (`GeminiClient(endpoint: ...)`), which is how the real binary's
  `AGY_LLM_GATEWAY_URL` hook was verified earlier.
- The model catalog ships with real API ids (`gemini-3-pro-preview`,
  `gemini-2.5-pro`, `gpt-4o`, …); use **Refresh** in the picker to enumerate
  what your key can actually access.
- The Antigravity name and visual language belong to Google; this is an
  independent reimplementation for study.

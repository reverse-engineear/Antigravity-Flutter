# User guide

Antigravity is a single-window Flutter desktop app for agentic coding over a
local workspace (Linux build verified; macOS/Windows builds are tracked in
`task.md`).

![The Antigravity shell at launch](screenshots/launch.png)

*The hub shell at 1440×900, rendered from the real widget tree by the golden
test harness ([screenshots/hub-1440x900.png](screenshots/hub-1440x900.png)).*

## Install and start

- **Tarball** (recommended on Linux):
  ```bash
  tar -xzf antigravity-0.10.0-linux-arm64.tar.gz
  cd antigravity-0.10.0-linux-arm64
  ./install.sh --prefix ~/.local/opt/antigravity
  ~/.local/opt/antigravity/bin/antigravity
  ```
  This creates a versioned layout (`versions/<v>`, `current` symlink, launcher
  with one automatic rollback on a failed start, `--rollback`). `--no-desktop`
  skips the `.desktop` entry.
- **.deb**: `sudo dpkg -i antigravity_0.10.0_arm64.deb` installs to
  `/opt/antigravity`. Note: `.deb` installs are managed by `dpkg` and are not
  self-updated by the in-app updater.
- **Data location**: `~/.local/share/com.example.antigravity_flutter/antigravity_flutter/`
  (settings, conversations, vault, permissions, usage). Workspace files stay in
  the folder you open. See `docs/privacy.md`.

## First run

1. **Onboarding** asks for a workspace folder, a provider (Gemini or an
   OpenAI-compatible endpoint, including custom base URL/model id), and seeds a
   sample task draft.
2. **Diagnostics consent** appears once: this build sends no telemetry either
   way; choose *No thanks* or *Allow diagnostics* for your standing preference.
3. Add a key: **Settings → Models** (or the model menu → *Set API key…*). Keys
   are stored in the OS keyring when available, otherwise an encrypted local
   file (see Settings → Security → Credential storage).

## Workspace and chat

- Pick a project/folder in the sidebar. **Projects** can be added, renamed,
  duplicated, archived or removed without deleting files on disk.
- The composer accepts plain prompts, `@` file mentions and `/` slash actions.
  Enter sends, Shift+Enter inserts a newline; queued messages typed during a run
  are injected at the next safe boundary (steering).
- Modes: **Agent** (asks before mutating), **Plan** (read-only investigation,
  writes/commands blocked by the tool layer), **Accept-edits** (file edits
  applied without prompting).
- Tool calls show as cards with output/diff; long output is clipped and the
  full log saved under `.antigravity/tool-output/` as a clickable artifact.

![Hub shell](screenshots/hub-1440x900.png)

## Rules and model-bound rule packs

Rules are injected into the system prompt. Sources:

- Settings → Global rules
- Workspace `AGENTS.md`, `.antigravity/rules.md`, `.antigravity/AGENTS.md`
- Workspace `rules/*.md` packs with optional front-matter:

```markdown
---
model: DeepSeek V4 Flash
probe: vanta status
expect: VANTA, [V]
---
# Rules...
```

The built-in pack `builtin:vanta` is compiled into the app
(`lib/core/services/builtin_packs.dart`) and activates when you pick a matching
model; the source collection is backed up under `assets/rules/`. The Rules
panel lists packs with a model chip; the flask button sends the pack's `probe`
to its model and checks the `expect` words. Details: `docs/rule-packs.md`.

## Tasks, memory, schedules, inbox

- Task lists (`update_tasks`) appear in the Agent panel; schedules run prompts
  on a timer; memory stores notes scoped to a project; the inbox collects
  update notes, budget alerts and automation results. All live in the
  Automation hub tabs.
- **Automation → Jobs** lists every agent run with status, steps, last tool and
  duration. A run keeps going when you switch conversations or panels; it
  leaves one inbox note when it finishes, and an interrupted run is marked so
  the recovery bar can resume it.

## Models and routing

- Configure Gemini or OpenAI-compatible models in Settings → Models; custom
  models take a label, model id and base URL.
- Task roles (`editor`, `planner`, `summarizer`) can use different models; a
  fallback chain walks alternate models on retryable gateway failures. See
  `docs/model-routing.md`.
- Budgets (session tokens, session cost, per-turn tokens) are enforced before
  requests; 80%/100% alerts land in the inbox; Usage shows per-day/per-model
  tokens and cost.
- Multi-root workspaces: add extra folders under Settings → Application →
  Workspace roots. Rule files (`AGENTS.md`, `.antigravity/rules.md`, `rules/*.md`)
  are loaded from every root with a root-qualified label, the system prompt
  lists the mounted roots, and search can target one root or all of them
  (Search panel scope dropdown; `grep`/`find`/`list_dir` accept an optional
  `root` id or name). Edit/write tools and the editor stay anchored to the
  primary root; extra-root rules and search hits open as read-only previews.
- Token speed graph: the title bar (top right) shows live output speed in
  tokens/second with a small sparkline of the current model call; it switches to
  the final response speed when the call completes and uses the provider's
  reported output token count when available. Preview mockups:
  [`docs/preview/token_speed_meter.html`](preview/token_speed_meter.html)
  (interactive),
  [`docs/preview/token_speed_meter.svg`](preview/token_speed_meter.svg), and
  [`docs/preview/app_token_speed_idle.png`](preview/app_token_speed_idle.png)
  (live app capture at 1440×900).
- Repository map: the agent keeps an incremental symbol map of the workspace
  at `.antigravity/repo_map.json` (top-level classes/functions/types in common
  languages), injects the symbols ranked for your message into context, and can
  query it with the read-only `repo_map` tool.
- Semantic search (opt-in): Settings → Models → **Semantic search index** is
  off by default. Enabling it with an embedding model lets the agent's
  `semantic_search` tool rank workspace chunks with a local vector index at
  `.antigravity/embeddings.json`; unchanged files are reused across searches.

## Permissions, approvals and audit

- Mutating tools prompt unless auto-approved; dangerous commands always require
  explicit approval when that setting is on. Approvals and denials happen in
  the execution layer (`ToolRunner`), not only the UI.
- Local workspace file reads/writes go through an atomic Linux path guard
  (`openat2(RESOLVE_BENEATH)` or an `O_NOFOLLOW` component walk) so a symlink
  swapped in during an operation cannot redirect read/write tools, the editor
  or artifacts outside the workspace. Non-Linux and path-only operations keep
  the lexical realpath check.
- Web, browser, MCP and file outputs are wrapped as untrusted `<untrusted>`
  data. After any untrusted output appears in a run, a later state-changing
  tool call always asks for fresh confirmation (even with auto-approve on) and
  a denial is logged to the audit trail and inbox.
- Stored grants (`mcp:<server>`, `command:<bin>`, `fs.write:<path>`, …) skip
  repeated prompts; deny grants refuse before execution. The permission dialog
  lets you allow **Once**, **This session**, **This project** (bound to the
  workspace folder) or **Always**; session grants stay in memory only. Manage
  grants in the Automation panel → Permissions; every decision is listed in the
  audit trail with CSV/JSON export (credentials and `$HOME` scrubbed).

## Browser

- Browser tools drive a real Chromium/Chrome tab. Defaults: disposable
  temp profile per launch; **Persistent profile** is opt-in in Settings →
  Browser with a cookie/login warning.
- **Browser actuation rules** restrict agent navigation (allowed/blocked host
  patterns); redirects are re-checked after click/type/press/eval.
- Downloads stage in a temp folder; the approval bar asks before moving them to
  `.antigravity/downloads`, and the Browser panel shows a download shelf.
- **Browser Network** (Settings → Browser): set a browser proxy
  (`host:port` or `http://host:port`; empty follows the Network permissions
  proxy, loopback stays direct), proxy credentials and host-scoped HTTP basic
  auth. Passwords go to the credential vault, are stripped from
  `settings.json` and are only offered on matching challenges; other 401/407
  challenges are cancelled. **Client certificates** accept http(s) origin
  patterns plus an optional issuer CN; *Apply policy* writes Chromium's
  `AutoSelectCertificateForUrls` managed policy on Linux (restart the browser
  to pick it up) and reports a visible error when the policy directory is not
  writable or the platform needs manual policy installation.
- Chromium runtime is currently unverified on the PRoot host used for
  development (see `RELEASE_READINESS.md`).

## Editor, terminal, git

- Editor: tabs, syntax highlighting, LSP diagnostics/format-on-save, unsaved
  buffer recovery, external-change conflict dialog, large-file read-only preview.
- Terminal: persistent tabs/profiles; commands run through the command sandbox
  when enabled.
- Git: status/diff/stage/commit/branch/history/blame/push/pull, merge/rebase
  controls, stash/tags/worktrees/submodules, conflict resolution, checkpoints
  before mutating batches.
- LSP workspace rename: the agent's `lsp_rename` tool previews multi-file edits
  as a unified diff (`apply: false`) and only writes them with `apply: true`,
  with a workspace checkpoint taken before the mutating batch.

## Subagents and worktrees

- `spawn_subagent` runs up to 4 parallel children with their own context.
- In a git workspace (default on) each general child gets a worktree/branch
  `antigravity/subagent/<id>`. Open the Agent manager to view the diff, Merge
  or Discard; conflicts list files and support Continue merge (markers rejected)
  or Abort. Outside git, children share the workspace. Setting:
  Settings → Application → Subagent worktrees.
- Cross-conversation continuation: command palette → **Continue last
  conversation** seeds a new chat with open tasks and recent turns.

## MCP servers

Settings → Plugins → Installed MCP Servers. Supports stdio and streamable HTTP
JSON-RPC; import `mcpServers` JSON. Per-server `allowedTools` hides unwanted
tools, tool schemas cache in `mcp_schema_cache.json`, the health button pings
and reconnects, and stored `mcp:<server>` grants apply to calls.

## Interface language

Settings → Application → Interface Language accepts the system locale or an
explicit language. English and Spanish (`Español (España)`) are shipped through
`flutter_localizations` + ARB (`lib/l10n/`); the shell greeting and composer
hint are translated so far, and the remaining UI string extraction is tracked
as partial in `docs/i18n.md`.

## Beta channel

Beta builds use a separate GTK app id (`com.example.antigravity_flutter.beta`),
data folder (`antigravity_flutter_beta`), install prefix
(`~/.local/opt/antigravity-beta`), launcher (`antigravity-beta`) and desktop
entry (`antigravity-beta.desktop`), so beta and stable can be installed side by
side. Package with `UPDATE_CHANNEL=beta tool/package_linux.sh`; the launcher
exports `ANTIGRAVITY_CHANNEL=beta` and the app stores its data separately.

## Updates

Settings → Application → Updates. Channels `stable`/`beta`; manifest and
artifact require sha256 (and signature when a public key is configured); the
downloaded tarball is verified before the bundle's own `install.sh` runs. The
launcher can roll back a failed start or with `antigravity --rollback`. See
`docs/updates.md`.

## Diagnostics and support

- Crash reports stay local and scrubbed; on next launch you can review, copy,
  discard or bundle them.
- Settings → Application → Support bundle creates a zip locally; nothing is
  uploaded automatically.
- Logs: terminal output, tool-output artifacts, run journal `runs.json`.

## More docs

`docs/privacy.md`, `docs/terms.md`, `docs/accessibility.md`,
`docs/troubleshooting.md`, `docs/updates.md`, `docs/rule-packs.md`,
`docs/model-routing.md`, `docs/supply-chain.md`, `docs/export-control.md`,
`docs/performance.md`.

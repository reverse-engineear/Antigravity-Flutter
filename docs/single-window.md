# Single-window decision

**Decision:** Antigravity is a single-window desktop app. One process owns one
window, one `AppState`, and one set of panels. Multi-window support and
cross-window state sync are **not implemented** and are not claimed.

This is the documented alternative allowed by UX-10. It is a deliberate product
and safety decision, not an unfinished feature.

## Why

- **Process-global theme.** The palette (`AgPalette`, `HubPalette`,
  `SyntaxColors`), font family and text scale are process globals chosen by
  `AntigravityApp` (UX-05). Two windows with different themes would require
  per-window palettes, which the roughly 945 call sites do not carry.
- **One engine per process.** `AppState` owns the streaming run, the pending
  approval/permission/question completers, the terminal sessions, LSP clients,
  the browser session, the run journal, the undo/checkpoint stack and the usage
  meter. Splitting those across windows means either a per-window engine (two
  agents editing the same workspace with no coordination) or a shared engine
  with a router that fans events out to windows. Neither exists.
- **One writer per data directory.** Settings, conversations, journals and the
  crash report are files under the app data directory. Writes are atomic per
  file (`.bak` + rename), but there is no cross-process lock or merge. Two
  instances can still overwrite each other's settings or run journal; last
  writer wins. Multi-window in one process would remove that particular race,
  but would need a single state store and a window-aware UI first.
- **Approvals are modal to the run.** A permission prompt belongs to the window
  that started the tool. With two windows, an approval raised in window A while
  the user watches window B is a safety bug, not a convenience gap.

## What is guaranteed today

- One `Storage` and one `AppState` per process, created by the provider tree.
- Atomic settings/conversation writes with a `.bak` fallback.
- The run journal records the active run, so a crash still recovers in the next
  single window.
- Closing the window ends the run; long-running work is not kept alive in a
  background process.

## Limits and rules for users

- Launch **one instance**. There is no single-instance lock: starting the app
  twice opens two independent windows that share the data directory. Avoid
  running two agents against the same workspace at the same time; checkpoints
  and the run journal are per-instance and can overwrite one another.
- File/URL launches are handled by the launcher (`antigravity <path|url>`,
  `%U` on Linux, `SetCurrentProcessExplicitAppUserModelID` + taskbar title on
  Windows, `CFBundleDocumentTypes`/`CFBundleURLTypes` on macOS); Windows
  per-user associations are registered by `packaging/windows_register.ps1`.
  Runtime association behaviour is not verified on every desktop environment.
- A second monitor is not a second window: move the single window, or use the
  OS workspace switcher.

## What multi-window would require

1. A window manager that creates additional Flutter views/engines and routes
   `AppState` events to the owning window.
2. Per-window palette/font state (or themed sub-trees) and per-window focus and
   modality for approvals.
3. Either a shared `AppState` with window-scoped panel state, or per-window
   engines plus a cross-window lock on workspace writes, checkpoints and the run
   journal.
4. A defined policy for two runs in the same workspace (the current answer is:
   don't).
5. Tests for approval routing, theme isolation and concurrent runs, none of
   which exist because the feature does not.

Until those exist, the honest position in `RELEASE_READINESS.md` stands: one
window, one instance recommended, no state sync.

## Guard

`test/single_window_test.dart` fails if this document disappears or stops
stating the decision, so the limitation cannot be silently dropped from the
repository. It is a documentation guard, not a behavior test: behavior is the
single `runApp`/`MaterialApp`/`HubShell` path in `lib/main.dart`, which the test
also checks.

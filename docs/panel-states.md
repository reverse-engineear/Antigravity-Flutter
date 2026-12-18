# Panel states

Every panel answers three questions when it has nothing to show: *is it still
working*, *is there genuinely nothing*, or *did something fail*. A spinner in
the wrong place (or a silently empty pane) is a bug; this document is the audit
that each surface has all three.

The shared hub shape is `HubStateView` in
`lib/features/hub/hub_state.dart`: icon (or spinner), title, one-line
explanation, optional action. The older panels (`terminal`, `search`) use the
same structure with their own palette because they predate the hub; they will
move to the shared widget when their surfaces are merged.

## Matrix

| Surface | Empty | Loading | Failed |
| --- | --- | --- | --- |
| Hub home / chat | `_EmptyState` hero with prompt ideas | `_ThinkingRow` while streaming | `HubErrorCard` on an error message |
| Hub sidebar conversations | “No conversations yet…” hint | n/a (local list) | n/a |
| Hub review (changes) | “Nothing to review” + “Not a git repository” with **Initialize repository** | “Reading the workspace…” spinner | status error text in the state view |
| Hub files | “This folder is empty” | sync read, no spinner needed | “Cannot read this folder” + **Try again** |
| Hub automations | title + explanation, header has **New** | n/a | n/a |
| Hub settings | search “No setting matches”, per-section hints | inline progress where work runs | `showErrorDialog` with diagnostics |
| Terminal | “No terminal session” + **New terminal**; “No output yet” | session start writes to the log | shell start error is appended to the log |
| Search | “Search this workspace”; “No matches” with a concrete next step | spinner while searching | cause + next step in the error bar |
| Editor | “Open a file from the tree” | tree spinner | tree error text; unreadable open is a snack |
| Git | “Working tree clean.”, “No commits yet.”, “No stashes.”, “No tags yet.”, “No linked worktrees.”, not-a-repo + **Init** | busy spinner per action | `status.error` / action result text |
| Browser | “No tab open” start view | preview spinner | `HubErrorCard` in the panel and dialog |
| SSH | “No hosts found…” + config hint | loading spinner | command output carries the error |
| Computer | captured frame, or the unavailable explanation | capture spinner | unavailable/error explanation; retry via refresh |
| Artifacts | “No workspace is configured.” | loading spinner | image builder error text |
| Model picker | no models → empty list | linear progress while refreshing | provider row error text |

## What changed in UX-08

- `HubStateView` gives the hub one shape for all three states. It replaces the
  lone centred sentences in the review pane and adds the first states the files
  pane ever had.
- The files pane no longer swallows a directory read error. Permission and
  missing-mount failures show “Cannot read this folder” with the classified next
  step and a **Try again** action, and the pane reloads when the workspace path
  changes.
- The review pane distinguishes *reading*, *clean tree*, and *not a repository*
  and offers **Initialize repository** in place.
- The terminal distinguishes “no session” from “no output”, and explains that
  the panel bypasses the agent sandbox and never sends output to the agent
  unless shared.
- Search distinguishes *not run*, *running*, *no matches* and *failed*, and the
  no-match copy names the query and the likely fix (case sensitivity, include
  filter, ignore rules).
- The conversation sidebar tells a first-run user how to start a conversation
  instead of showing blank space.

## Not changed

Panels that already had all three states were left alone: git, editor, browser,
SSH, computer, artifacts, model picker and settings. Their states are listed
above so a future change that removes one is a visible regression.

## Tests

`test/panel_states_test.dart`:

- `HubStateView` renders icon, title, explanation and action; the action fires;
- loading swaps the icon for a spinner;
- the error tone keeps the same structure;
- terminal shows the no-session state and the no-output state (a synthetic tab,
  no process is started);
- search shows its initial contract, and a real query against a temp workspace
  with no match shows “No matches” plus the next step.

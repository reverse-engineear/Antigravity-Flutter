# Crash Recovery Report

- Version: 0.10.0
- Scope: an agent turn that is cut off by a crash, a killed process, an OS
  reboot or a full disk. Conversation history is handled by the existing
  conversation store; this report covers the *execution* journal.
- Method: source review, `test/recovery_test.dart`, and a runtime launch of the
  packaged binary with a seeded interrupted journal.

## Model

`lib/core/services/run_store.dart` records one `RunSnapshot` per agent turn:

- identity: run id, conversation id, workspace, model label, last user text,
  message index where the turn started;
- progress: step number, current stage, per-tool records
  (`pending`/`running`/`done`/`failed`/`interrupted`);
- timestamps for the run and for each tool.

A snapshot is created when the run starts, touched at every step and every tool
transition, and finished with `completed`, `failed` or `cancelled` in a
`finally` block. Writes are atomic: `runs.json` is written to a temp file,
renamed over the old one, and the previous file is kept as `runs.json.bak`.
On load, a file that cannot be parsed falls back to the backup.

A snapshot still marked `running` at startup means the process died. It is
marked `interrupted`; every tool still `pending`/`running` is marked
`interrupted` with an end time. `interruptedRun` exposes the newest such run,
and `HubHome` shows a recovery bar with **Resume**, **Retry** and **Discard**.

## Recovery semantics

- **Resume** continues the existing conversation from the current workspace
  state. It appends a user message that names the tools that were in flight and
  says they were *not* re-executed. It never replays a command itself.
- **Retry** starts the original prompt in a new conversation and warns that
  side effects may already be applied.
- **Discard** removes the journal entry and leaves the workspace alone.
- Recovery only appears when `resumeInterruptedRuns` is enabled (default on).
  Turning it off hides the banner; it does not delete the journal.
- A tool that was mid-flight is never executed again by any of the three
  actions. Re-running an arbitrary command after a crash is exactly how a
  half-applied migration becomes a doubly applied one.

## Implemented: durability of the journal

- Atomic replace with `.bak` and a parse fallback.
- `maxRuns = 20`; the oldest entries are pruned, so the file cannot grow
  without bound.
- Tool output is clipped to 800 characters and passed through the redactor
  before it is persisted.
- A corrupt/truncated primary file is recovered from `.bak`.
- The journal write is not on the per-token path; it is touched per step and per
  tool, so a crash loses at most the current step.

## Automated-test verified

`test/recovery_test.dart` (8 tests, all passing):

| Test | What it proves |
| --- | --- |
| a run left in running state is marked interrupted on load | startup detection and interrupted tool status |
| a completed run is not offered for recovery | finished work does not produce a banner |
| tool history records start, end and redacted output | journal content and redaction |
| the newest interrupted run is the one offered | recovery ordering without load-time reshuffling |
| discarding removes only that run | targeted deletion, other runs kept |
| journal JSON is valid after an interrupted write | a `.tmp` leftover does not affect the real file |
| a corrupt journal falls back to the previous backup | `.bak` recovery |
| a tool that never ended stays unfinished after finish | a tool with no end is not reported as done |

`test/security_test.dart` → “atomic write keeps the previous file as a backup”
covers the storage primitive.

## Runtime verified

A release binary was launched with a hand-seeded journal:

```json
{"id":"run_runtime_probe","status":"running","step":3,"stage":"run_command",
 "tools":[{"name":"write_file","status":"done"},
          {"name":"run_command","status":"running"}]}
```

and `resumeInterruptedRuns: true` in `settings.json`. Observed after a 14 s
launch (killed by the harness, not by a crash):

- the application window was mapped (`xwininfo` shows a 1440×900
  `antigravity_flutter` window), so the recovery bar did not crash startup;
- no exception or unhandled error appeared in stdout/stderr;
- `runs.json` on disk still had `status: "running"` and tool statuses
  `["done", "running"]` — loading is read-only, so nothing was auto-replayed or
  auto-rewritten before the user chose an action.

The UI buttons themselves were not clicked: this environment has no input
injection tool, so *Resume/Retry/Discard* are verified by unit tests on the
state methods and by source review, not by an automated click.

## Remaining limitations

- A crash during the atomic write loses the step in progress; the previous
  `.bak` is used if the primary file is unreadable.
- Resume re-prompts the model with “continue from the current workspace state”;
  it cannot know which side effects completed. The model may repeat work, which
  is why the message says so and why Retry is a separate action.
- Tool output stored in the journal is clipped to 800 characters; the full
  output exists only in the conversation transcript.
- The journal does not snapshot the workspace. Checkpoints are a separate
  feature; recovering a half-written file requires the user to use them or to
  restore from version control.
- Only the newest interrupted run is surfaced. Older interrupted runs remain in
  the file (up to 20) but have no UI entry point.
- Recovery is desktop-only; there is no cross-device handoff.
- A run interrupted while the process still lived (e.g. a hung provider call) is
  not detected until the app restarts.

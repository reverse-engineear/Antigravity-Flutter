# Actionable errors

Every user-facing failure now answers three questions instead of dumping an
exception string:

1. **What happened** — a one-line cause.
2. **What to do next** — one concrete step.
3. **What to send** — a scrubbed detail block that can be copied.

The model lives in `lib/core/services/diagnostics.dart`; the widgets live in
`lib/features/hub/hub_error.dart`.

## Classification

`ActionableError.from(error)` classifies thrown values:

| Input | Kind | Next step |
| --- | --- | --- |
| `SocketException` | `network` | check connection, DNS, endpoint URL |
| `HandshakeException` | `tls` | check URL, clock, proxy, certificate |
| `TimeoutException` | `timeout` | retry, raise the timeout |
| `FileSystemException` (EACCES/EPERM) | `permission` | fix owner/permissions or workspace |
| `FileSystemException` (ENOSPC) | `disk` | free space |
| `FileSystemException` (ENOENT) | `missingTool` | check the path |
| `ProcessException` | `missingTool` | install the executable or set its path |
| `FormatException` | `data` | retry; attach details if it persists |
| `GatewayFailure` | mapped | reuses the retried provider classification |

`ActionableError.fromMessage(text)` handles errors that only exist as text:
provider replies, tool output, command results, and messages restored from a
saved transcript. It recognises rate limits, rejected credentials, context
overflow, unreachable endpoints, timeouts, sandbox/bubblewrap failures, disk and
permission errors, missing programs, 5xx/503 unavailability, bad requests,
cancellations and truncated responses.

## Detail and privacy

The detail block passes through `Redactor` (API keys, tokens, private keys,
env assignments) and is capped at 2000 characters. The home directory is
already normalised elsewhere; diagnostics never upload anything. "Copy
diagnostics" is the only path off the machine and it requires a click.

`clipboardText()` emits:

```
Antigravity 0.10.0
Context: conversation
Kind: network
Cause: Could not reach the endpoint (chat).
Next step: Check the network connection, DNS and the endpoint URL, then retry.
Detail:
SocketException: ...
```

## Where it is used

| Surface | Widget | Notes |
| --- | --- | --- |
| Conversation error messages | `HubErrorCard(compact: true)` | replaces the bare red text; details + copy + open logs |
| Browser panel error bar | `HubErrorCard(compact: true)` | both the dialog and the side panel |
| Settings actions | `showErrorDialog` | update check, MCP import |
| File preview | `showErrorDialog` | unreadable file in the shell |
| Composer attachments | snack bar + "Copy details" | too small for a card, keeps cause/next step |
| MCP config import | inline cause + next step | stays in the import dialog |

Errors without a widget still flow through `fromMessage`, so the transcript
restores with the same guidance after a restart.

## "Open logs"

`openInFileManager` uses `xdg-open` (Linux), `open` (macOS) or `explorer`
(Windows) with a detached process. The target is the app data directory
(settings, crash report, journals, recent tool-output logs); it is created if it
does not exist yet. Failure returns a message that is shown in a snack bar, so
a machine without a file manager still gets an explanation.

## Limits

- Classification is pattern-based. A provider that invents new wording falls
  back to `unknown`, which still shows the raw cause, a generic next step and
  the scrubbed detail.
- Messages are matched in English only.
- "Open logs" needs a desktop session; headless/SSH sessions cannot open a file
  manager and will see the failure message instead.
- The detail block is scrubbed but not validated field by field; it is capped so
  a runaway stack trace cannot fill the clipboard.

## Tests

`test/diagnostics_test.dart`:

- every exception type maps to the expected kind and next step;
- gateway failures keep their classification;
- provider/tool/shell message text is recognised;
- unknown text still yields cause, next step and detail;
- secrets are redacted and the detail cap holds;
- the clipboard block carries version, context, kind, cause, next step, detail;
- the error card shows cause/next step, hides the raw detail until "Details" is
  tapped, and "Copy diagnostics" writes the expected clipboard payload;
- compact mode keeps every action.

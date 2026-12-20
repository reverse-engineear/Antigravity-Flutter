# Threat model

This document is the design-level threat model for the Antigravity Flutter
clone. It complements `SECURITY.md` (reporting and support status) and
`SECURITY_AUDIT.md` (measured results). Controls named here point at the code
that implements them; anything unverified is marked as such rather than
assumed.

## What the app is

A desktop coding agent. The model proposes tool calls; the app decides whether
to run them, where, with which credentials, and what to show or persist. It can
read and write workspace files, run shell commands, call MCP servers, drive a
browser, spawn subagents, fetch URLs, and check for updates.

The security boundary is therefore **the tool call**, not the chat transcript.
A prompt is untrusted input; a tool call is a privileged action.

## Assets

| Asset | Why it matters | Primary controls |
| --- | --- | --- |
| Workspace files | The user's code and data | Path containment, approval, checkpoints, crash journal |
| Provider credentials, MCP headers, OAuth tokens | Money and account access | Credential vault, redaction, scrubbed child environment |
| Command execution | Arbitrary host access | Command policy, approval gate, sandbox probe |
| Browser session / cookies | Logged-in accounts | Separate profile, per-action approval, no persisted cookies by default |
| Update channel | Code execution on the user's machine | HTTPS, SHA-256, detached signature, public-key check |
| Transcript and run journal | Private code, prompts, tool output | Redaction before persistence, retention controls |
| Support bundles | Shared with maintainers | Allowlist, redaction, home-path scrubbing, explicit consent |

## Actors

| Actor | Capability | In scope |
| --- | --- | --- |
| Local user | Owns the OS account and the app | Yes; the user is trusted with their own data |
| Model / provider | Sees prompts, returns text and tool calls | Untrusted for *authorization*; may be wrong or manipulated |
| Web page, file, MCP server | Supplies text the model reads | Untrusted; may contain injected instructions |
| Malicious MCP server | Runs as a child process, returns arbitrary tool output | Untrusted; must not gain approval or scopes by itself |
| Network attacker | Can observe or modify traffic | HTTPS, certificate validation, signed updates |
| Other local users | Share the machine, not the account | Partially: files are 0600/0700; process memory is out of scope |
| Supply-chain attacker | Publishes a dependency or update | Lockfile, SBOM, pinned versions, signature |

## Trust boundaries

1. **Model → app.** Tool arguments are validated against each tool's JSON
   schema (`validateToolArgs`), policy is evaluated in `ToolRunner` (not only in
   the UI), and a missing approval callback means *deny*.
2. **App → workspace.** Local file reads and writes use the Linux native path
   guard: no-follow component walks plus `openat2(RESOLVE_BENEATH)` and a
   post-open `/proc/self/fd` check; non-Linux and path-only operations keep the
   lexical + `realpath` containment fallback (see residual risks).
3. **App → host.** Commands pass `CommandPolicy` (destructive-command
   classification) and, when the probe passes, a bubblewrap namespace. Resource
   limits apply regardless.
4. **App → network.** Provider calls use HTTPS. `web_fetch` and browser output
   are wrapped as `<untrusted>` before entering the transcript.
5. **App → disk.** Secrets go to the vault first; settings are stripped once a
   backend encrypts at rest. Tool output and journals are redacted before
   persistence. `secrets.json`, `mcp_oauth.json`, conversations and editor
   recovery are excluded from support bundles.
6. **App → update.** The manifest URL must be HTTPS; the archive hash and the
   manifest signature are verified when a public key is configured.

## Attack scenarios and controls

| Scenario | Path | Control | Evidence |
| --- | --- | --- | --- |
| Prompt injection from a web page or issue text | `web_fetch`, browser snapshot, MCP result | `<untrusted>` wrapper, system-prompt rule, approval for state-changing actions | `test/untrusted_test.dart`; confirmation is instruction-level only |
| Tool-call smuggling / malformed arguments | Model output | Schema validation before approval and in `ToolRunner`; three-turn repair cap | `test/tool_args_test.dart`, `test/agent_loop_test.dart` |
| Path traversal or symlink escape | File tools, editor, artifacts | Lexical containment plus Linux `openat2(RESOLVE_BENEATH)`/`O_NOFOLLOW` walks and post-open fd check; atomic writes; path-only ops keep realpath containment | `test/path_guard_test.dart`, `test/path_safety_test.dart`, `test/security_test.dart` |
| Destructive command | `run_command` | `CommandPolicy`, explicit approval, plan-mode deny | `test/policy_test.dart`, `test/ui_wiring_test.dart` |
| Approval bypass via subagent or pipeline | Child runs | `confirmDangerous == null` denies; scopes checked in the runner | `test/subagent_test.dart`, `test/pipeline_test.dart` |
| Credential leak into a card, journal or log | Tool output, command output | Redactor patterns + registered literals; sensitive-file masking | `test/redaction_sinks_test.dart` |
| Credential leak in a settings backup | `settings.json` | Vault migration strips keys once encryption is active | `test/secrets_rotation_test.dart` |
| Support bundle exposes private data | Settings action | Allowlist, per-file caps, redaction, home scrubbing, confirmation | `test/support_bundle_test.dart` |
| Malicious MCP server | MCP child process | Per-server enable switch, tool prefix, untrusted wrapper, explicit connect | `test/mcp_test.dart` |
| Forged update | Manifest fetch | HTTPS-only URL, SHA-256, detached signature, opt-in requirement | `test/release_test.dart` |
| Crash leaves a half-applied command | Agent loop | Journal marks `running` as `interrupted`; resume/discard is a user action; no replay | `test/recovery_test.dart`, `test/agent_loop_test.dart` |
| Denial of wallet | Long agent loop | Per-turn, per-session token and cost budgets checked before the request | `test/budget_test.dart` |
| Malicious workspace file crashes the parser | Diff, markdown, notebooks, hooks | Fuzz/random malformed input tests | `test/parsers_test.dart` |

## Residual risks

These are real and are not fixed by the controls above.

1. **No verified filesystem sandbox on this host.** The bubblewrap probe fails
   in the development container, so commands fall back to resource limits. The
   UI reports this; do not treat the agent as confined.
2. **Prompt injection is mitigated, not eliminated.** The wrapper and prompt
   rule raise the cost; a model can still be persuaded. Only approval and policy
   are enforcement.
3. **TOCTOU.** Local read/write paths are opened atomically with the Linux
   native guard (`openat2`/`O_NOFOLLOW` + fd verification). Recursive delete,
   list/tree and external formatter invocation still check the path before use,
   and non-Linux hosts use the Dart containment fallback.
4. **Browser isolation.** The browser runs as the user; pages reached by the
   agent share a profile with other agent tabs. No per-origin storage isolation
   is claimed.
5. **Terminal is user-driven and unsandboxed.** Commands typed by the user are
   not policy-checked; that is intentional but should be stated in onboarding.
6. **Local key file.** File encryption protects backups and casual reads. An
   attacker who can read the home directory can read the key.
7. **macOS and Windows.** Windows build, launch, DPAPI vault, browser runtime,
   computer-use probe and terminal profiles are verified on Windows 11 x64;
   Windows signing, installer and sandbox remain unimplemented. macOS build,
   sandbox, keychain, notifications and signing are unverified; no full-platform
   security support claim is made (see `docs/platform-support.md`).
8. **Update host and signing key.** The release uses a placeholder host and a
   throwaway key in this repository. A real deployment must replace both.

## Out of scope

- An attacker with the user's OS account or root.
- Provider-side compromise of the model output (mitigated by authorization, not
  by trusting the text).
- Physical access and memory scraping.
- Legal/regulatory compliance beyond the documented data locations.

## Review

Re-run the probes and the full suite after every security-relevant change. The
task backlog (`task.md`) tracks each open item; `RELEASE_READINESS.md` is the
single source of truth for what has actually been verified on which platform.

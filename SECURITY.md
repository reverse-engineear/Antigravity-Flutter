# Security Policy

## Supported versions

| Version | Supported |
| --- | --- |
| 0.10.x | yes (current) |
| < 0.10 | no; upgrade required |

Only the Linux release is built and tested in this repository today. macOS and
Windows runners exist but are untested; do not treat them as supported.

## Reporting a vulnerability

Open a **private security advisory** on the repository
(`Security → Advisories → Report a vulnerability`). Do not open a public issue.

Include the version, platform, a minimal reproduction, and whether the issue
crosses the agent boundary (a command, path, credential, update or browser
action the model could trigger). If GitHub advisories are unavailable, contact
the maintainer through the repository profile.

There is no security email address or PGP key configured for this project yet;
that is a release blocker, not an invitation to disclose publicly.

## What this project tries to protect

The threat model is the agent itself and the content it processes:

- commands proposed by the model (`CommandPolicy`, approval gate, sandbox);
- output from commands, web pages, files and MCP servers (redaction,
  sensitive-file masking);
- credentials the app holds (keyring or encrypted file, scrubbed child env);
- workspace boundaries (lexical + realpath containment);
- update artifacts (HTTPS-only, SHA-256, detached signature).

A local user who shares the OS account is out of scope: they can read process
memory and the user's files regardless.

## Current limitations you must know

The honest status is in `SECURITY_AUDIT.md`. In short:

- The command sandbox only claims filesystem isolation when the kernel enforces
  `--ro-bind / /`, proven by a canary write. On hosts where that probe fails the
  app falls back to resource limits **without** filesystem confinement, and the
  settings screen says so.
- Network isolation via `--unshare-net` is not verified everywhere.
- The browser runs with `--no-sandbox` when the app runs as root, and browser
  actions are not classified by `CommandPolicy`.
- Terminal tabs are user-driven and are neither sandboxed nor approval-gated.
- Credential encryption with a local key protects backups and casual reads, not
  an attacker who can read the home directory.
- Path containment has a TOCTOU window between the realpath check and the open.

## Safe deployment guidance

Until the sandbox and browser paths are verified on your platform, run the agent
in a VM or container on projects whose data you can afford to lose, and do not
point it at production credentials.

## Disclosure timelines

- Acknowledgement within 7 days.
- Triage and severity within 14 days.
- Fix or mitigation: 30 days for high severity, 90 days for others, coordinated
  with the reporter.
- Credit in the release notes unless anonymity is requested.

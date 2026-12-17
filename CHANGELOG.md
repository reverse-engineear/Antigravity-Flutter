# Changelog

All notable changes to this project. The version is mirrored in
`pubspec.yaml` and `lib/core/models/models.dart` (`kAppVersion`); use
`tool/bump_version.py` to move it.

## 0.10.0

### Security

- Command execution policy enforced inside `ToolRunner`, not only in the UI:
  plan mode, destructive-command approval, path containment (lexical and
  realpath) and output redaction.
- Credential vault: libsecret when available, then the macOS Keychain backend,
  then an AES-256-CBC file with a 0600 key; legacy plaintext settings are
  migrated and blanked.
- Sandbox selection probes the kernel with a real canary write; a host where
  `--ro-bind / /` is not enforced falls back to resource limits and says so.
- Run journals and tool output are redacted before they are persisted.

### Reliability

- Gateway retries: bounded attempts, exponential backoff with jitter,
  `Retry-After` capped and surfaced instead of sleeping, no replay after
  partial text, optional model fallback only when retryable and configured.
- Crash recovery: an atomic run journal marks `running` runs `interrupted` on
  load; resume, retry and discard are user-controlled and an in-flight command
  is never replayed.
- Atomic JSON writes keep the previous file as `.bak`; a corrupt primary falls
  back to it.

### Packaging

- Linux release bundle and `.deb`, signed update manifest, checksums, install
  and upgrade scripts, desktop entry and icon.
- CI: analyze, tests with coverage floors, release build, install/upgrade test
  under Xvfb. Tag workflow for signed releases.
- `tool/uninstall.sh` removes program files, and `--purge` removes user data.

### Tests

- 371 tests at this version: unit, contract (loopback HTTP), widget wiring,
  parser fuzz, path containment, concurrency, release metadata.

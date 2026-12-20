# Security Audit

- Version: 0.10.0 (`pubspec.yaml`), engine `kAppVersion` 0.10.0
- Host used for runtime evidence: Linux arm64 container, kernel with user
  namespaces, no D-Bus session, no `secret-tool`, `openssl` present.
- Method: source review, unit/integration tests in `test/`, and direct runtime
  probes of the sandbox, credential store and packaged app. Anything that could
  not be executed is listed as a limitation instead of being implied.

The threat model for this pass was the agent itself: commands proposed by the
model, output produced by those commands, credentials the app holds, workspace
escape through paths, and update artifacts arriving over the network. A
malicious local user with the same OS account is out of scope — they can read
the process memory regardless.

## 1. Command approval is enforced below the agent loop

**Implemented.** `ToolRunner` (`lib/core/services/tools.dart`) classifies every
`run_command` with `CommandPolicy.assess` before execution. A command that
`needsExplicitApproval` is refused unless the caller passes
`dangerousApproved: true`; when `confirmDangerous` is unset (the default), the
runner refuses rather than inheriting an approval. Subagent executors and
pipeline stages therefore cannot bypass the gate, because they call the runner
without an approval flag. Plan mode is enforced inside `ToolRunner.run` as well
as in the agent loop (`mode == 'Plan' && planModeBlocks(name)`).

`CommandPolicy` (`lib/core/services/command_policy.dart`) marks as destructive:
disk formatting/partitioning (`mkfs`, `fdisk`, `parted`, `wipefs`), raw writes to
block devices (`dd of=/dev/...`, `> /dev/sdX`), shutdown/reboot/halt, init level
changes, fork bombs, `kill -1`, `sudo`/`doas`/`su root`, `curl|wget … | sh`,
downloads into `/etc|/usr|/bin|/boot`, world-writable/chown of `/`, force pushes,
`git reset --hard`, `git clean -fdx`, `DROP/TRUNCATE` database statements,
`shred`/`wipe`, and recursive deletes whose target is outside the workspace.
A recursive delete inside the workspace is `mutating`, not destructive.

In the agent loop (`AppState._runAgent`) the user is prompted with the
classification reason before the runner is called. Turning off
“Always ask for destructive commands” is an explicit opt-out: the loop then
passes `dangerousApproved: true`. It is not a silent bypass of an enabled
policy, and the toggle text says exactly that.

**Automated-test verified**
- `test/security_test.dart` → “destructive command is refused without explicit
  approval” (refusal text includes the reason), “destructive command runs only
  when the caller approves it”, “plan mode refuses a mutating tool at the
  execution layer”, “recursive deletes outside the workspace need approval”.
- `test/core_test.dart` → baseline tool behaviour still passes with the gate in
  place (the suite now has 253 tests).
- `test/pipeline_test.dart` → “runs every stage and verifies a repaired build”
  now routes every pipeline command through the `execute` hook the app wires to
  `ToolRunner`.

**Runtime verified.** The packaged 0.10.0 binary starts with
`requireApprovalForDangerous: true` and an interrupted run in the journal; no
exception or gate error appeared. Approval clicks themselves need a human and
are covered by the widget-level approval bar, not by an automated click in this
environment.

**Remaining limitations**
- The classifier is heuristic: an obfuscated or novel destructive command
  (`python -c "...unlink..."`, an alias, a script that runs later) is not
  recognised. It is an approval gate, not a proof of safety.
- The pipeline refuses destructive commands outright instead of prompting; a
  user who wants a destructive pipeline step must run it as a normal tool call.
- MCP tools and browser tools are not classified by `CommandPolicy`; they run in
  their own services. MCP servers are third-party code by definition.
- If the user disables “Always ask”, destructive commands run without a prompt
  (deliberate, visible setting).

## 2. Sandbox: enforced isolation is claimed only after a write probe

**Implemented.** `lib/core/services/sandbox.dart` defines two modes:
- `bwrap`: `--ro-bind / /`, `--bind <workspace> <workspace>`, `--unshare-pid`,
  `--die-with-parent`, `--new-session`, `--cap-drop ALL`, optional
  `--unshare-net`, plus `ulimit` limits applied in the child shell. The child
  environment is rebuilt from an allowlist (`PATH`, `HOME`, locale, proxy,
  `DISPLAY`, `XDG_RUNTIME_DIR`, …); every `*_KEY`, `*TOKEN*`, `*SECRET*`,
  `PASSWORD`, `AUTH`, `COOKIE` name is dropped.
- `rlimit`: scrubbed environment plus CPU, file-size and fd limits. It does not
  restrict filesystem access, and the UI says so.

`CommandSandbox.probeBwrap` runs the real argument vector and then attempts a
canary write outside the workspace. “Enforced” is returned only when the canary
does **not** appear on the host. This matters because this host accepts the
mount and still leaves `/` writable.

**Automated-test verified**
- `scrubbed environment drops credentials`, `rlimit plan wraps the command with
  limits`, `bwrap plan binds the workspace and can drop the network`, `detect
  honours an explicit off request`.
- `bwrap mode isolates the filesystem when the kernel allows it` and `bwrap
  isolates a workspace under HOME when the kernel allows bwrap` probe first and
  assert the fallback when the kernel refuses; they never assert isolation that
  did not happen.

**Runtime verified (negative result).** The bind setup succeeds, but the
read-only root is not enforced on this kernel:

```
$ bwrap --ro-bind / / --bind /root/.agy-probe-ws /root/.agy-probe-ws \
    --unshare-pid --die-with-parent --new-session --cap-drop ALL \
    --chdir /root/.agy-probe-ws /bin/sh -c \
    'touch /root/.agy-probe-canary && echo canary-wrote || echo canary-blocked; …'
canary-wrote
inside-wrote
/dev/block/dm-51 on / type f2fs (rw,nosuid,nodev,…)
```

Because the canary appeared, `probeBwrap` returns false and the app selects
`rlimit`. The sandbox read-out in Settings therefore reports
“resource-limit sandbox (no filesystem isolation)” on this machine rather than
claiming bubblewrap. This is the intended behaviour: a sandbox that cannot be
proven is not announced.

**Remaining limitations**
- On this host there is no filesystem/network confinement from the sandbox; the
  rlimit mode confines resource damage only. Filesystem confinement depends on
  a kernel where the `--ro-bind` probe passes (not available here to verify).
- `--unshare-net` is passed when the network toggle is off, but this container’s
  network namespaces do not demonstrably isolate; network isolation is
  therefore **not** claimed.
- The `rlimit` plan cannot stop a process from writing outside the workspace.
- The sandbox is applied to commands run through `ToolRunner`. Terminal tabs
  started by the user are intentionally not sandboxed (the user is driving
  them), and they are not covered by command approval.
- Windows sandboxing is not implemented; macOS/Linux only use the same
  `sh`-based limits. Windows has no equivalent path in this release.

## 3. Path containment

**Implemented.** `LocalWorkspaceFs.resolveInsideWorkspace` normalises the
candidate, rejects lexical escapes, and resolves the real path (following
symlinks) before accepting it. `joinInsideSecure` does the same for writes.
`ToolRunner._rel/_resolve` normalise Windows and POSIX separators and reject
absolute paths outside the workspace.

**Automated-test verified.** “a symlink pointing outside the workspace cannot be
read” and “a symlink outside the workspace cannot be written through” in
`test/security_test.dart`; `test/workspace_test.dart` and
`test/workspace_fs_test.dart` keep the lexical cases covered.

**Remaining limitations**
- A symlink can be swapped between the check and the open (TOCTOU) by a
  concurrent local process. Closing that needs `openat2(RESOLVE_BENEATH)` or an
  equivalent native helper, which this Dart layer does not use.
- `list_dir`, `grep` and `find` walk with `followLinks: false`, but they still
  read files under the workspace root only; a hard link to an outside file is
  indistinguishable from a normal file.

## 4. Secret redaction

**Implemented.** `lib/core/services/redact.dart` scrubs (a) literal values the
app holds — API keys, MCP headers/env, vault contents — longest first, and
(b) credential shapes: `sk-…`, `AIza…`, GitHub tokens, AWS `AKIA…`, JWTs,
`Bearer …`, `api_key=…`/`password=…`, and `scheme://user:pass@host`. Redaction
is applied to command output, `web_fetch`, `grep`, terminal log lines, the run
journal and `AGY_DEBUG_LLM` dumps. It is deliberately **not** applied to files
the agent writes, because rewriting source code would corrupt it.

Credential-looking files (`.env`, `id_rsa`, `*.pem`, `*.key`, `credentials.json`,
`.netrc`, …) are masked on read and the model is told the values are hidden.

**Automated-test verified.** Six `Redactor` tests (literals, short-value guard,
provider shapes, labels, URL userinfo, nested JSON), “command output is redacted
before it reaches the model”, “a credential-looking file is masked on read”.

**Remaining limitations**
- Pattern redaction is best-effort. A credential in an unknown format, split
  across lines, or encoded (base64) is not caught.
- A model can still exfiltrate a secret it legitimately reads from a non-flagged
  file (for example a config file with a custom key name); the sensitive-file
  list is finite.
- Redaction protects display and persistence, not the process memory.

## 5. Credentials at rest

**Implemented.** `lib/core/services/secrets.dart` selects, in order: libsecret
(`secret-tool`), macOS Keychain (`security`), Windows DPAPI per-user encrypted
file (`ProtectedData`, CurrentUser), OpenSSL AES-256-CBC file with a random
0600 key, plain 0600 file. `SecretVault` keeps an index
(`secrets.index.json`), migrates `geminiApiKey`/`openaiApiKey`/`modelApiKeys.*`
out of `settings.json`, and `SettingsStore.stripSecrets` blanks those fields on
write only when the backend encrypts at rest. The app loads the vault, then
migrates, then applies values back to memory, so a migrated key is still usable
in the session.

**Automated-test verified.** `test/security_test.dart` → keyring migration
clears settings, `applyTo` restores values, plaintext fallback is reported as
unencrypted, encrypted file round-trips without plaintext, and
`stripSecrets` blanks the persisted JSON.

**Runtime verified.** Second launch of the packaged app (seeded plaintext keys):
`settings.json` now has `geminiApiKey: ""`, `openaiApiKey: ""`,
`modelApiKeys: {}`, `secretsBackend: "encrypted file (AES-256-CBC, local key)"`;
`secrets.json`, `secrets.key` and `secrets.index.json` are created with mode
`0600`, and `grep runtime-secret secrets.json` finds nothing (ciphertext starts
with the OpenSSL `Salted__` base64 header).

**Windows DPAPI runtime verified (2026-12-20).** `test/secrets_windows_test.dart`
round-trips a secret through `WindowsDpapiBackend`, asserts
`secrets.dpapi.json` contains no plaintext, reopens from disk, and deletes the
entry; `test/git_auth_test.dart` passes on Windows with the active backend
reported as `Windows DPAPI (per-user encrypted file)` (settings.json has no
token). The OpenSSL encrypted-file tests in `test/secrets_rotation_test.dart`
remain skipped/failing on hosts without the `openssl` CLI.

**Remaining limitations**

- No OS keyring on the Linux host (`secret-tool` and D-Bus are absent), so the
  libsecret and macOS Keychain paths are implemented but not runtime-verified.
  Windows DPAPI is runtime-verified above.
- The AES key sits next to the ciphertext; this protects backups, sync tools and
  casual reads, not an attacker who can read the user’s home directory.
- MCP server headers/env are redacted but not migrated to the vault.
- A user who moves `secrets.json` without `secrets.key` loses the credentials
  (they are reported as unavailable, not silently regenerated).

## 6. Update supply chain

**Implemented.** `lib/core/services/updates.dart` accepts only HTTPS (loopback
HTTP for local manifests), downloads the artifact, verifies SHA-256, and when
`updatePublicKey` is configured verifies the detached signature with
`openssl dgst -sha256 -verify`. A failed verification deletes the download.
`tool/package_linux.sh` produces `SHA256SUMS` and a manifest whose signature is
the base64 of `openssl dgst -sha256 -sign` over the tarball.

**Automated-test verified.** `test/release_test.dart` → checksum mismatch deletes
the artifact, matching checksum accepted, detached RSA signature verifies and
tampering is rejected, a signature without a key is rejected, HTTPS-only URL
rules and version ordering.

**Runtime verified.** The 0.10.0 tarball was signed with a generated RSA key and
the manifest signature verified independently:

```
$ openssl dgst -sha256 -verify update-key.pub -signature manifest.sig \
    antigravity-0.10.0-linux-arm64.tar.gz
Verified OK
```

**Remaining limitations**
- The release manifest in `dist/` uses a placeholder `UPDATE_BASE_URL`
  (`downloads.example.invalid`); a real channel must set the host and publish
  the public key to clients.
- Signature verification uses the `openssl` CLI; a host without `openssl` cannot
  verify signed updates (it still checks SHA-256).
- There is no certificate pinning or manifest freshness/signature on the
  manifest itself beyond HTTPS; the signature covers the artifact.

## 7. Local persistence permissions

**Implemented.** `Storage` creates the data directory 0700 and chmods every
written file 0600; writes are atomic (`*.tmp` + rename, previous file kept as
`.bak`). JSON files may contain conversation text and MCP configuration.

**Automated-test verified.** “stripSecrets blanks credentials in the persisted
JSON” and “atomic write keeps the previous file as a backup” in
`test/security_test.dart`; `test/storage_test.dart` keeps the baseline covered.

**Runtime verified.** Files created during the packaged run were listed as
`-rw-------` for settings, conversations, secrets and the run journal.

**Remaining limitations**
- `chmod` failures are ignored for filesystems that cannot represent them
  (FAT/network mounts); the app cannot enforce 0600 there.
- Crash dumps or the Flutter engine’s own logs are outside this path and are not
  scrubbed by the app.

## 8. What changed in this pass, in one list

- `command_policy.dart`, `sandbox.dart`, `redact.dart`, `secrets.dart`,
  `gateway.dart`, `run_store.dart`, `resilient_llm.dart` added.
- `ToolRunner` now owns plan-mode and destructive-command enforcement, sandbox
  invocation, output redaction and sensitive-file masking.
- `AppState` wires the sandbox probe, vault migration, run journal, gateway
  policy and the pipeline execution hook.
- `SettingsStore` blanks credential fields only for an encrypting backend.
- Pipeline commands now route through the same execution layer as tool calls.
- `main.dart` exits after `--help` (the GTK loop previously kept the process
  alive, which the install test caught).

## 9. Remaining security blockers before a public release

1. Run the sandbox and keyring paths on a host where the kernel actually
   enforces `--ro-bind` and where a session D-Bus/`secret-tool` exists; until
   then, this build runs with rlimit + encrypted file only.
2. Prove network isolation (or remove the promise and the toggle) on a kernel
   where `--unshare-net` is effective.
3. Windows build/launch, DPAPI vault, browser runtime, terminal profiles and
   computer-use input are verified on Windows 11 x64, but Windows signing,
   installer and Job Object sandbox are still absent; macOS remains untested and
   neither platform should be advertised as sandboxed
   (see `docs/platform-support.md`).
4. Add a native helper for TOCTOU-free path confinement if symlink races are in
   the threat model.

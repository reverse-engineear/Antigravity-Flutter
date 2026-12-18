# Updates: channels, progress and rollback

Settings → Application → Updates drives the whole lifecycle through
`AppState` (`UpdatePhase` in `lib/core/services/updates.dart`):

| Phase | What is true |
| --- | --- |
| `idle` | No check has run, or the check found nothing. |
| `checking` | A manifest request is in flight. |
| `available` | `availableUpdate` holds a newer version for the selected channel. |
| `downloading` | Artifact bytes are streaming to disk; `updateProgress` reports bytes and a fraction. |
| `verifying` | The completed file is checked against `sha256` and, when configured, the detached signature. |
| `ready` | The verified tarball is on disk; Install is enabled. |
| `installing` | The bundle's own `install.sh` is running. |
| `restart` | Installed; quit and reopen to use it. |
| `failed` | `updateError` explains what to fix; the state is otherwise clean. |

## Channels

The channel is `stable` (default) or `beta`, stored as
`AppSettings.updateChannel` and selectable in the Updates card.

Two manifest shapes are accepted:

```json
{ "version": "0.11.0", "url": "https://…/antigravity.tar.gz",
  "sha256": "…", "signature": "…", "notes": "…" }
```

```json
{ "channels": {
    "stable": { "version": "0.11.0", "url": "…", "sha256": "…" },
    "beta":   { "version": "0.12.0-beta", "url": "…", "sha256": "…" } } }
```

- A flat manifest applies to every channel, unless it carries a `channel`
  field: a beta-flat manifest is not offered to a stable client.
- A `channels` manifest must contain the requested channel. A missing entry is
  an error with the available channel names — it is not shown as "up to date".
- `package_linux.sh` writes `"channel": "$UPDATE_CHANNEL"` (stable by default)
  and is published per channel with `UPDATE_CHANNEL=beta`.

Channel, version and "up to date" strings are in `updateStatus`; the check
result is re-evaluated whenever the channel changes.

## Manifest and download rules

- Manifest and artifact URLs must be HTTPS, or HTTP on a loopback address.
- The manifest must include a `sha256`. A manifest without one is refused
  before a request is made; there is no unverified download path.
- The download is streamed (`client.send`, chunk by chunk) instead of being
  buffered in memory, reports `UpdateProgress(received, total)` and can be
  cancelled from the UI. A cancelled or failed download deletes the partial
  file and keeps the phase at `available`/`failed`.
- Verification uses `verifyArtifact`: checksum always, signature with
  `openssl dgst -sha256 -verify` when `updatePublicKey` is configured. A
  manifest with a signature but no configured key fails (`signatureOk: false`)
  rather than installing unverified bytes.
- A successful check leaves one inbox note per version
  (`kind: 'update'`), so an automatic startup check is visible without opening
  Settings. Duplicates for the same version are not added.

## Install

Install is only offered for the tarball layout, and only after verification.
`UpdateInstaller` extracts the tarball with path validation (absolute names and
`..` segments abort), recreates symlinks, restores executable bits, finds the
directory that has `install.sh` next to `antigravity_flutter`, and runs:

```
bash install.sh --prefix <prefix>
```

The prefix comes from `UpdateInstaller.inferPrefix(Platform.resolvedExecutable)`:

- `PREFIX/versions/<version>/antigravity_flutter` → `PREFIX`
- `PREFIX/antigravity_flutter` with `PREFIX/VERSION` and `PREFIX/bin` → `PREFIX`
- anything else (a development build) → no install; the UI says to install the
  bundle first instead of guessing a path.

The app does not relaunch itself or kill a running agent. The success state
asks the user to quit and reopen when the current run is finished.

## Versioned install and rollback

`packaging/install.sh` lays out:

```
PREFIX/versions/<version>/…      program files (the tarball contents)
PREFIX/current -> versions/<v>   the active version
PREFIX/bin/antigravity           generated launcher (not a symlink)
PREFIX/antigravity_flutter -> current/antigravity_flutter   compatibility
PREFIX/VERSION              -> current/VERSION              compatibility
PREFIX/rollback                  previous version, if any
```

- **Upgrade**: the previous `current` is recorded in `PREFIX/rollback`; older
  versions are pruned to `--keep N` (default 2) beyond the active and rollback
  versions.
- **Failed start**: the launcher runs `current`. If it exits non-zero *with no
  arguments* before the 20 s grace period, the launcher switches `current` back
  to the recorded version, clears the marker and re-execs once.
- **Manual rollback**: `antigravity --rollback` switches to the recorded
  version without launching anything and fails cleanly when none is recorded.
- **Legacy install** (program files directly in `PREFIX`): the first versioned
  install moves the old build into `versions/<its VERSION>` and records it for
  rollback, so existing tarball installs can still fall back.
- **`--help` / packaging smoke tests do not clear the rollback marker**, because
  only a no-argument session proves the new build. A clean no-argument exit
  (or one that stayed up past the grace period) retires it.

`.deb` installs are managed by the package manager (`/opt/antigravity`), have no
`versions/` directory, and are therefore not self-updated by this flow; update
them with `dpkg -i` / `apt`. `uninstall.sh --purge` removes the whole prefix
including all versions and user data.

## Tests and evidence

- `test/update_ux_test.dart`: channel selection (map, flat-scoped, missing
  channel), streamed progress and cancellation, refusal without `sha256`,
  installer extraction/paths/failure/prefix inference, the `AppState` phase
  machine including a development build refusing to install, channel
  persistence, and the Updates card rendering version/notes/Download.
- `test/update_loopback_test.dart`: a real loopback `HttpServer` serving a real
  generated tarball over a real socket, streamed in two chunks, verified by
  checksum.
- `tool/test_install.sh`: versioned layout, `--prefix` /
  `--installed-version`, automatic rollback from a synthetic broken version,
  manual `--rollback`, and legacy-layout migration.
- `tool/test_update_e2e.sh` + `tool/update_e2e.dart`: installs 0.9.0, serves a
  signed manifest and the real tarball over a loopback HTTP server, rejects a
  tampered artifact twice (bad checksum, then valid checksum with the wrong
  signature) leaving the prefix unchanged, then runs the real
  `UpdateService.download` + `UpdateInstaller.install` path with `openssl`
  verification, checks `current`/`--installed-version`, launches the updated
  app with `--help` under Xvfb, and verifies user data survived. Also wired
  into the CI release-build job.

## Limitations

- No real release host is reachable here (`downloads.example.invalid` is the
  placeholder), so the live channel check and the real signed release are
  covered by loopback/mock and the packaged artifact, not by a public endpoint.
- No delta/incremental updates and no automatic restart.
- The installer requires POSIX `bash` and the tarball layout; `.deb` and
  macOS/Windows packages are not updated by this flow.
- Signature verification depends on `openssl` being installed and
  `updatePublicKey` being configured; the UI reports the missing-key failure
  rather than degrading to checksum-only.

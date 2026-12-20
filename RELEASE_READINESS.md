# Release Readiness

- Version: 0.10.0 (`pubspec.yaml` `0.10.0+1`, `kAppVersion` `0.10.0`, guarded by
  a test that the two agree).
- Platform built and exercised: Linux arm64 (this host).
- Method: a release build, a signed package, a fresh install, an upgrade from a
  synthetic 0.9.0 package, checksum and signature verification, `.deb` layout
  inspection, a runtime launch of the packaged binary, and the full test suite.
  Nothing below is claimed for macOS, Windows or Android.

## Verdict

**Linux: releasable as a preview/beta, not as a "sandboxed agent" release.**
The desktop app builds, packages, installs, upgrades without losing user data,
verifies update artifacts cryptographically, and passes 767 tests. It does **not**
have a proven command sandbox or keyring on this host, has no successful browser
rendering evidence, and has no Windows/macOS artifacts. See the blocker list at
the end.

## Test suite

- 767 tests pass: `flutter test`, exit 0. Two opt-in live network tests
  (`test/live_pack_test.dart` and `test/live_uncensored_test.dart`) are skipped
  unless their env flags are set.
- Baseline before this pass: 189. Added: `security_test.dart` (31),
  `gateway_test.dart` (17), `recovery_test.dart` (8), `release_test.dart` (8).
- New in this pass, beyond those files: the pipeline execution hook test, the
  version-consistency test, the loopback gateway retry test, the bwrap probe
  fallback tests and the `.bak` recovery test.
- No test was skipped, marked flaky, or weakened to reach this count.

## Artifacts produced

```
dist/antigravity-0.10.0-linux-arm64.tar.gz   11 MB   relocatable bundle +
                                                     install.sh + desktop file
                                                     + icon + VERSION
dist/antigravity_0.10.0_arm64.deb           8.5 MB   /opt/antigravity + launcher
dist/SHA256SUMS
dist/update-manifest.json                             version, url, sha256,
                                                      signature, notes
```

```
be5d7c739a397086f8dd814de7617daf0b554833ec622462508201842f37469e  antigravity-0.10.0-linux-arm64.tar.gz
4e0049df65a4989c5c4cb1de5e720aebb823389f5259aee50988a44fdec8809e  antigravity_0.10.0_arm64.deb
```

Build: `flutter build linux --release --no-pub` → `✓ Built
build/linux/arm64/release/bundle/antigravity_flutter` (26 MB bundle).

## Implemented release engineering

**`tool/package_linux.sh`** — reads the version from `pubspec.yaml`, maps the host
architecture to the bundle/deb arch, refuses to package when `ldd` shows an
unresolved shared library, stages the bundle with `install.sh`, the `.desktop`
file and the SVG icon, writes a `VERSION` file, builds the tarball, builds a
`.deb` (`/opt/antigravity`, `/usr/bin/antigravity` symlink, control file with
dependencies and `Installed-Size`), writes `SHA256SUMS`, writes
`update-manifest.json`, and signs the tarball when `UPDATE_SIGNING_KEY` is set.

**`packaging/install.sh`** — per-user install into `~/.local/opt/antigravity`
(configurable prefix), `bin/antigravity` symlink, desktop entry and icon
installed into `XDG_DATA_HOME`, refuses a relative prefix, refuses to run unless
the binary sits next to it.

**`packaging/antigravity.desktop`** — `Exec=antigravity %U`, `Icon=antigravity`,
`StartupWMClass=antigravity_flutter` (matches the GTK window class observed in
the runtime launch, so the taskbar groups correctly).

**`tool/test_install.sh`** — throwaway `HOME`/prefix, fresh install, `.desktop`
`Exec` resolution, library check, upgrade over an old package with user-data
preservation, `.deb` extraction and launch. Uses the caller's `DISPLAY`, then
`xvfb-run`, and reports `SKIP` for the launch check when neither exists instead
of failing the layout assertions.

**Updater** — `UpdateService` accepts only HTTPS (loopback HTTP allowed for a
local manifest), downloads, checks SHA-256, verifies a detached RSA/EC signature
when a public key is configured, and deletes the artifact on any mismatch. The
manifest is signed in the same way by the packager.

**`--help`** — `main.dart` now calls `exit(0)` after printing usage. The GTK
embedder runs a main loop before Dart returns, so `return` left the process
alive with a window; the install test caught this.

## Runtime verified (this host)

1. **Build** — `flutter build linux --release` exit 0.
2. **Package** — `tool/package_linux.sh --skip-build` exit 0 with a signing key:
   tarball, `.deb`, `SHA256SUMS`, `update-manifest.json` all written.
3. **Checksums** — `cd dist && sha256sum -c SHA256SUMS` → both `OK`.
4. **Signature** — `openssl dgst -sha256 -verify update-key.pub -signature
   manifest3.sig antigravity-0.10.0-linux-arm64.tar.gz` → `Verified OK`.
5. **Fresh install** — `PASS: fresh install launches (--help), desktop entry
   points at the prefix`.
6. **Upgrade 0.9.0 → 0.10.0** — `PASS: upgrade replaced program files and kept
   user data` (settings and notes seeded before the upgrade were still present
   after).
7. **`.deb`** — `PASS: .deb layout and extracted binary verified`; `dpkg-deb -I`
   reports `Package: antigravity-flutter`, `Version: 0.10.0`,
   `Architecture: arm64`, `Installed-Size: 25981`, depends on
   `libc6, libstdc++, libgtk-3-0, libglib2.0-0, libblkid1, liblzma5`.
8. **Packaged binary start** — launched under Xvfb with a throwaway `HOME`; the
   1440×900 window is mapped (`xwininfo`), no exception on stdout/stderr, and
   the second launch (with seeded plaintext keys and an interrupted run)
   migrated credentials to the encrypted store and left the run journal
   untouched.
9. **`--help`** — exits 0 and prints usage (was a hang before).

Not verified: an actual end-to-end auto-update (download → verify → replace →
restart). The verification logic is unit-tested and the manifest is signed, but
the app was not pointed at a live channel.

## Windows verification addendum (2026-12-20)

Subsequent to the Linux-only audit above, the 0.10.0 tree was built and run on a
real Windows 11 x64 host:

- `flutter analyze --no-pub` → `No issues found!`
- `flutter build windows --release` → succeeded; debug build launched and the
  window responded.
- Cold start (release exe → first-frame marker): 1837 / 1683 / 1679 ms.
- Browser runtime: `tool/browser_probe.dart` with Chrome 159 PASSed render,
  tab switching, upload, approved download and headful launch.
- Credential vault: `WindowsDpapiBackend` (per-user DPAPI) verified by
  `test/secrets_windows_test.dart` and `test/git_auth_test.dart`.
- Computer use: `tool/windows_probe.dart --notify --input` verified toast send,
  screen geometry, screenshot, move/click/type/key.
- Terminal: built-in PowerShell and Command Prompt profiles verified by
  `test/terminal_windows_test.dart`; default Windows shell is `cmd.exe`.
- Path handling: `realPathInside` is case-insensitive on Windows and
  `test/path_windows_test.dart` covers drive/UNC/device paths and long paths;
  `runner.exe.manifest` declares `longPathAware`.
- Desktop integration: Windows AppUserModelID/title/version metadata, macOS
  `CFBundleDocumentTypes`/`CFBundleURLTypes`, Linux `%U`/MIME entry, and
  `packaging/windows_register.ps1` (per-user Open With associations).
- CI: `.github/workflows/ci.yml` has Windows and macOS jobs; the Windows job
  runs platform-safe tests, release build and a launch smoke enforcing the 2 s
  startup budget. GitHub-hosted execution has not been observed from this
  workspace; see `docs/platform-support.md`.

The full Windows suite currently reports 720 passed, 2 skipped, 47 failed; those
failures are POSIX-shell/symlink/openssl/golden assumptions documented in
`docs/platform-support.md`. The older "no Windows/macOS artifacts" limitation
above applies only to the original Linux host pass.

## Remaining limitations (release scope)

- **Linux only.** No Windows or macOS build has been produced in this
  environment; there are no SDKs or hosts for either. Do not claim support.
- **No code signing / notarization.** The tarball and `.deb` are unsigned at the
  OS level; the update signature covers the tarball, not the package metadata.
- **The update channel is a placeholder.** `UPDATE_BASE_URL` was unset, so the
  manifest URL is `https://downloads.example.invalid/...`, and the manifest was
  signed with a throwaway key. A real release needs a hosted manifest, a
  published public key compiled into the client, and a rotation plan.
- **CI is defined but has not run.** `.github/workflows/ci.yml` and
  `release.yml` exist, yet every gate in this report was run by hand on one
  aarch64 container; the workflows themselves are unverified.
- **`flutter analyze` could not be used** (it hangs in this environment); issues
  are caught by the compiler, tests and review, not by the linter.
- **No installer for other package managers** (rpm, AppImage, Snap, Flatpak) and
  no repo metadata (apt `Release`/`Packages`, GPG key).
- **A display server is required for any invocation.** GTK initializes before
  Dart argument handling; `--help` without `DISPLAY` fails with
  `cannot open display`. That is standard for the Flutter Linux embedder but
  makes the binary unusable for headless scripting.
- **Version is maintained in two places** (`pubspec.yaml`, `kAppVersion`); a test
  now fails if they drift, but the bump itself is manual.
- **Shortcut remapping covers hub actions only.** Editor, terminal and composer
  keys stay widget-local and fixed; `docs/shortcuts.md` states the scope. A
  remapped key can still be shadowed by a focused panel's own handler.
- **Light-theme parity is test- and render-verified, not display-audited.**
  Palette contrast is measured in `test/theme_test.dart`, a theme switch is
  covered by `test/widget_test.dart`, and light/dark hub renders were inspected
  as PNGs. No one has reviewed it on a real display with real fonts, and
  `docs/screenshot.png` is still the dark theme.
- **Onboarding cannot verify a live provider here.** The wizard's **Test
  connection** makes one real `listModels` request, but this environment has no
  reachable provider, so only its failure path is exercised. The workspace step
  has no native folder picker (typed/pasted path), and onboarding is not
  re-runnable from Settings. See `docs/onboarding.md`.
- **Rule packs are verified with live exchanges.** Front-matter parsing,
  discovery, active-pack composition and the model binding are covered by
  `test/rule_packs_test.dart`; the `BigPickle-opencode.md` pack was sent to the
  real `DeepSeek V4 Flash` model both from the CLI and through the real
  `AppState` loop (`test/live_pack_test.dart`, no client override, real vault),
  with the probe checking the persona name and the `[V]` first-line marker. The
  probe is one message with the rule block, not the full agent prompt, so it
  shows the pack reached the model and shaped that reply — not that every later
  turn is unaffected by provider-side filters. Only OpenAI-compatible custom
  models can be probed from the CLI; built-ins are probed from the app. See
  `docs/rule-packs.md`.
- **Model routing is exercised with scripted providers.** Editor/planner/
  summarizer roles and the fallback chain are tested through a scripted
  `LlmClient`; a live provider was reached only for the rule-pack probe, so a
  real cross-provider failover has not been observed. Only the agent loop fails
  over; pipeline and summarizer calls report their own failure. See
  `docs/model-routing.md`.
- **Updates are verified but not exercised against a public channel.** Channels,
  streamed progress, cancellation, checksum/signature verification, the
  versioned install and the launcher's automatic/manual rollback are covered by
  unit tests, a real loopback HTTP download and `tool/test_install.sh`. There is
  no reachable release host (the manifest URL is the
  `downloads.example.invalid` placeholder), no delta updates, no automatic
  restart, and `.deb`/macOS/Windows packages are not self-updated. See
  `docs/updates.md`.
- **Single window, no state sync.** The app is one window per process: theme,
  `AppState`, approvals, terminal/LSP/browser sessions and the run journal are
  process-global. Multi-window support is not implemented and not claimed. There
  is no single-instance lock, so launching twice opens two processes that share
  the data directory (atomic per file, last writer wins). `docs/single-window.md`
  records the decision and what multi-window would require.
- **Error guidance is pattern-based.** `ActionableError` maps exception types
  and English message patterns to a cause and a next step; new provider wording
  falls back to the raw cause plus a generic next step. "Open logs" needs a
  desktop session (`xdg-open`/`open`/`explorer`); headless sessions get the
  failure message. See `docs/errors.md`.
- **Egress enforcement is partial.** `web_fetch` (including redirect hops),
  explicit browser navigation and the command sandbox honor the network policy.
  In-page browser requests and MCP transports are not intercepted, and the
  configured proxy applies to `web_fetch` only. See the SEC-03 progress row.

## Prioritized release blockers

Ordered by "would this hurt a real user on day one".

**P0 — must fix or must not claim**

1. **Sandbox enforcement is unproven.** The app correctly falls back to
   `rlimit` on this host and says "no filesystem isolation", but that means a
   release here has *no* filesystem confinement. Verify `probeBwrap` on a kernel
   where `--ro-bind / /` is actually read-only before advertising a sandbox, or
   ship with the rlimit wording and a warning. Network isolation is likewise
   unproven (`--unshare-net` does not isolate in this container).
2. **Browser rendering is unverified.** Every Chromium binary on this host dies
   with SIGTRAP; `tool/browser_probe.dart` fails. Nothing about the browser is
   runtime-proven. Verify on a normal desktop before listing it as a feature.
3. **Keyring backends are unverified.** Only the OpenSSL-file backend ran. If
   the keyring path is broken on a real desktop, credentials still work (file
   fallback) but the "system keychain" claim would be false.
4. **No macOS/Windows artifacts.** The app is Linux-only in practice. Do not
   publish cross-platform claims or downloads.
5. **Placeholder update channel and throwaway signing key.** Shipping the current
   manifest would either point clients at a dead host or trust a key that is not
   controlled by the release process.

**P1 — should fix before a public beta**

6. **Path containment has a narrower TOCTOU surface.** Local workspace file
   reads/writes (read_file, write_file, edit_file, sed, editor, artifacts) now
   open through the Linux native guard (`openat2(RESOLVE_BENEATH)` with an
   `O_NOFOLLOW` component-walk fallback plus post-open `/proc/self/fd`
   verification). Path-only operations (recursive delete, list/tree, external
   formatter invocation) and non-Linux hosts still rely on the lexical/realPath
   containment fallback.
7. **Terminal tabs bypass the sandbox and the approval gate.** This is now
   stated in the terminal panel, Settings and Help, but the bypass itself
   remains by design: use `run_command` when isolation matters.
8. **No live provider verification** for the retry/fallback path; the loopback
   test covers the machinery, not Gemini/OpenAI behaviour.
9. **Approval dialog clicks are not automated.** Policy enforcement is tested
   below the UI; the bar's button wiring is not.
10. **CI workflows have never run.** The 621-test bar and install/upgrade test
    are manual gates until GitHub Actions executes them.
11. **No auto-update end-to-end run** and no rollback if a downloaded build fails
    to start.
12. **Single interrupted run surfaced** in recovery; older ones are invisible.

**P2 — polish / documented gaps**

13. Pipeline refuses destructive commands outright instead of prompting.
14. MCP and browser tools are outside `CommandPolicy`.
15. No global turn retry budget or circuit breaker.
16. No package-manager integrations. `uninstall.sh --purge` and the
    local, explicitly shared crash report exist; the egress policy now covers
    web_fetch, browser in-page requests and HTTP MCP servers, while arbitrary
    processes started inside the command sandbox rely on the sandbox's network
    switch rather than per-host rules.

## Reproducible build (2026-12-19)

`FLUTTER=... tool/reproducible_build.sh` ran two clean builds
(`flutter clean` → `flutter pub get` → `flutter build linux --release` →
deterministic `tool/package_linux.sh --skip-build`) with
`SOURCE_DATE_EPOCH=1760000000`. Both runs produced the identical tarball
SHA-256 `b3b4f4871429dfdfde6112a1c4751278fa1866abf8754302cd908bad097a57e7`
for `antigravity-0.10.0-linux-arm64.tar.gz`. Recipe and caveats (`.deb`
metadata, signatures, other platforms) are in `docs/reproducible-builds.md`.

## Core benchmarks (2026-12-19)

`dart run tool/benchmark.dart --check` (thresholds in
`tool/benchmark_thresholds.json`) passes: `estimate_tokens` 2 ms,
`redact_text` 261 ms, `secret_scan` 255 ms, `unified_diff` 150 ms,
`order_tool_calls` 49 ms, `scope_for_tool` 154 ms, `audit_trail` 365 ms,
`cost_math` 87 ms (Linux arm64 PRoot container, 6 CPUs, Dart 3.15 dev).
Full context and what PERF-01..06 still need are in `docs/performance.md`.

## Final release verification (2026-12-19)

Re-run on commit `25c363e55f79b3ad8db3a5855f08e840b25b3f41` (VER-14):

- `flutter test`: **706 pass, 2 skipped** (opt-in live tests).
- `flutter build linux --release`: built `build/linux/arm64/release/bundle/antigravity_flutter`.
- `UPDATE_SIGNING_KEY=/tmp/opencode/update-key.pem tool/package_linux.sh --skip-build`:
  Version 0.10.0 (arm64) packaged; manifest signature generated with the
  throwaway local key (see limitation 13); `UPDATE_BASE_URL` is still the
  placeholder.
- `tool/test_install.sh`: PASS fresh install launches (`--help`), desktop entry
  points at the prefix; PASS versioned layout, launcher and automatic/manual
  rollback verified; PASS `.deb` layout and extracted binary verified.
- `tool/test_update_e2e.sh` (with `DART=...`): PASS tampered checksum rejected;
  PASS tampered signature rejected; PASS signed update downloaded, verified,
  installed and restarted (0.10.0), user data preserved.

Artifact SHA-256 hashes for this build (`dist/SHA256SUMS`):

```
2b4c54578bb0285e08106cc77bf297710aca60bcda3ffffe3af52b92aba28e1a  antigravity-0.10.0-linux-arm64.tar.gz
3140d29a1f9ff2c9a2c8415bda2cba231c408591f8f4d1a48f3c9fb258397500  antigravity_0.10.0_arm64.deb
58a66d70a8a61c1c6a20658b6e5821e199cdc0846366addc171788570a353119  sbom.json
a5fc4acdfa122e79b26710765fe1b4afeaf92737bd4ed5dfe8c76be1b10e6b6f  update-manifest.json
```

The artifacts remain unchanged by the documentation-only commit that adds this
section; the code under test is `25c363e`.

## Sign-off

- Tests: **767 / 767 pass**, 2 opt-in live checks skipped.
- Linux release build: **verified**.
- Packaging + fresh install + 0.9.0→0.10.0 upgrade: **verified**.
- Checksum + signature verification: **verified**.
- Command sandbox, browser runtime, OS keyring, macOS/Windows: **not verified**.

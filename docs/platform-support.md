# Platform support

This page records what is **verified**, on which host, and what is only
implemented or configured. It is the support matrix referenced by PLT-13 and
PLT-14.

## Matrix

| Area                        | Linux                                         | Windows                                                                                                                               | macOS                                                            |
|-----------------------------|-----------------------------------------------|---------------------------------------------------------------------------------------------------------------------------------------|------------------------------------------------------------------|
| Release build               | verified (aarch64, 0.10.0)                    | verified (x64, 0.10.0, Windows 11 22621)                                                                                              | workflow defined, not run locally                                |
| Launch / first frame        | verified                                      | verified (`antigravity_flutter.exe` release, 1679–1837 ms cold start)                                                                 | not verified                                                     |
| Unit/widget suite           | 767 pass on Linux host (repo reports)         | 720 pass, 2 skipped, 47 platform-specific failures on Windows host*                                                                   | not verified                                                     |
| Platform CI job             | Ubuntu analyze/test/release-build (`ci.yml`)  | Windows analyze, platform tests, release build, launch smoke (`ci.yml`)                                                               | macOS build job (`ci.yml`), not run                              |
| Browser over CDP            | no working Chromium on original host          | verified with Chrome 159: render, tabs, upload, approved download, headful                                                            | not verified                                                     |
| Credential vault            | OpenSSL encrypted file (libsecret unverified) | Windows DPAPI (CurrentUser, per-value) verified; openssl/plain fallbacks                                                              | Keychain code exists, unverified                                 |
| Command sandbox             | bwrap/rlimit fallback, bwrap unproven         | no filesystem sandbox yet                                                                                                             | no sandbox profile yet                                           |
| Computer use                | xdotool/scrot code, no runtime probe          | verified: screen size, screenshot, move/click/type/key                                                                                | AppleScript/screencapture code, unverified                       |
| Terminal shell              | POSIX PTY via `script`                        | default `cmd.exe`; built-in PowerShell and Command Prompt profiles verified                                                           | `script` starts a login shell (`-l`), unverified                 |
| Desktop integration         | `.desktop` `%U`, MIME types, `StartupWMClass` | taskbar AppUserModelID, window title, file/URL metadata, per-user registration script; remote associations not installed on this host | `Info.plist` document types and http/https URL types; unverified |
| Notifications               | notify-send code, unverified                  | Windows toast send verified by `tool/windows_probe.dart --notify`                                                                     | osascript code, unverified                                       |
| Code signing / notarization | unsigned                                      | Authenticode not configured                                                                                                           | notarization not configured                                      |
| Installer / packages        | tarball + `.deb` verified                     | no installer/MSIX                                                                                                                     | no `.dmg`/`.pkg`                                                 |

\* The 47 Windows test failures are in tests that invoke `/bin/sh`, `make`,
`which`, `openssl`, or create symlinks without Windows Developer Mode, plus
golden-image/font differences and a few POSIX path/CRLF assertions. The Windows
CI job runs the platform-safe tests plus the new Windows-specific suites; the
full suite's POSIX assumptions remain a known gap.

## Windows verification evidence (2026-12-20)

Host: Windows 11 Pro 22H2 (10.0.22621), x64, Flutter 3.47.6, Dart 3.13.5,
Visual Studio Build Tools 2022, Chrome 159.

```text
flutter analyze --no-pub
No issues found!

flutter build windows --release
√ Built build\windows\x64\runner\Release\antigravity_flutter.exe

flutter test --no-pub test/path_windows_test.dart test/secrets_windows_test.dart test/terminal_windows_test.dart test/desktop_integration_test.dart
All tests passed!

dart run tool/browser_probe.dart --features
PASS: a real Chromium rendered, evaluated and painted.
PASS: tabs can be created, listed and switched.
PASS: a local file was attached to the page input.
PASS: an approved download reached the target folder.
PASS: headful Chromium launched and loaded a page.

dart run tool/windows_probe.dart --notify --input
notify: Notification sent.
driver: Windows
available: true
screen: 1366x768
screenshot: 150472 bytes
input type: "probe TEXT 123"
input key: "probe TEXT 12"
PASS: move, click, type and key reached the UI.
PASS: Windows computer backend is available, reports geometry and captures the desktop.
```

Cold-start probe on the release executable (launch → first-frame marker via
`ANTIGRAVITY_STARTUP_MARKER`), three runs: **1837 ms, 1683 ms, 1679 ms**
(in-Dart main → first frame: 14 ms, 8 ms, 8 ms). The Windows CI launch smoke
also enforces the 2000 ms PERF-01 budget.

## Known platform gaps

- **Windows:** no Authenticode signing, MSIX/installer, or Job Object/restricted
  token sandbox; full POSIX-oriented test suite not green on Windows (see above);
  `CI` GitHub-hosted execution was not available on this host, only local runs.
- **macOS:** no macOS host was available. Build/CI/Info.plist changes are
  configured but not runtime-verified; Keychain, notifications, accessibility,
  notarization and sandbox remain open.
- **Linux:** the original host verified packaging/install/update, but bwrap
  enforcement, libsecret, live providers, and RPM/AppImage/Flatpak/Snap/apt
  repository remain open in `task.md`.

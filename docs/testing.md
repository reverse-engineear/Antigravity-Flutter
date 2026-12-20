# Testing

The suite is the only thing standing between "the code runs" and "the claim is
true". This document says what each layer proves, how a test is added, and how
the coverage floor moves.

## Layers

| Layer | Location | Proves | Typical cost |
| --- | --- | --- | --- |
| Unit | `test/*_test.dart` | Pure logic: parsers, policy, retry, vault, journal, path containment. | milliseconds |
| Contract | `test/gateway_test.dart` | The HTTP layer against a real loopback socket (503, 429, truncated bodies). | < 2 s |
| Widget | `test/*_test.dart` (`testWidgets`) | The buttons a user clicks are wired to the state that enforces policy. | ~1 s each |
| Release | `test/release_test.dart` | Version strings, pubspec consistency, packaging metadata. | fast |
| Host verification | `tool/*.dart`, `tool/*.sh` | Things a test binary cannot prove: Chromium rendering, install/upgrade, sandbox canaries. | minutes |

| Integration | `integration_test/app_test.dart` | The real shell on Linux under Xvfb: cold start, opening a workspace, a prompt against a real loopback OpenAI-compatible provider, tool approval through the bar, and the interrupted-run recovery banner. | ~1 min (debug build) |

## Rules

1. **A test asserts behaviour, not implementation.** Prefer "the canary write
   is blocked" over "the plan contains `--ro-bind`".
2. **A security test must fail if the protection is removed.** If deleting the
   guard still passes, the test proves nothing.
3. **No test may claim a runtime it did not observe.** Browser, keyring,
   sandbox and macOS/Windows claims stay open until the matching command runs
   on the real host; a skipped test is recorded as skipped, not passed.
4. **Fixtures are built in a temp directory** (`Directory.systemTemp.createTempSync`)
   and deleted in `tearDown`. Never write into the repository.
5. **Time and randomness are injected.** `GatewayPolicy` takes a `random`
   source; retry tests use a fixed sequence and a delay floor of 1 ms.
6. **A flaky test is quarantined, not retried silently** (see below).

## Adding a test with evidence

1. Write the test. Run it alone: `flutter test test/your_test.dart`.
2. Run the full suite: `flutter test`.
3. If the test proves a release claim, add a row to the matching report
   (`SECURITY_AUDIT.md`, `CRASH_RECOVERY_REPORT.md`,
   `GATEWAY_RELIABILITY_REPORT.md`, `BROWSER_RUNTIME_REPORT.md`,
   `RELEASE_READINESS.md`) with the file name and the command.
4. Record the new total in `README.md` only after the whole suite is green.

## Coverage floors

`tool/check_coverage.py` reads `coverage/lcov.info` and enforces two floors:

- **total** line coverage for `lib/` — currently **51 %**;
- **core** line coverage for `lib/core/services/` — currently **74 %**.

The floors are a **ratchet**: raise them when coverage rises, never lower them
to make a change pass. The whole-app number is lower than the core number
because the hub widgets are expensive to mount and mostly delegate to tested
services; the security, storage, gateway and policy code lives in
`core/services` and is held to the higher floor.

Measured on 2026-12-17: total 52.0 % (7153/13747), core 75.1 % (5593/7448).

## Quarantine policy

A test that fails intermittently is moved to `test/quarantine/` in the same
commit that adds it to the table below, and an issue is opened. Quarantined
tests still run in the nightly job but do not gate a PR. A quarantine entry
needs an owner, a reason and an expiry date; expired entries are deleted or
fixed, never renewed silently.

| Test | Owner | Reason | Expires |
| --- | --- | --- | --- |
| _none_ | — | — | — |

## CI

`.github/workflows/ci.yml` runs:

1. **analyze** (Ubuntu) — `flutter analyze --fatal-infos` (warnings and infos are
   errors), benchmarks, dependency/licence/SBOM checks.
2. **test** (Ubuntu) — `flutter test --coverage`, Linux integration test under
   Xvfb, coverage floors, lcov upload.
3. **release-build** (Ubuntu) — release build, package, install/upgrade test under
   Xvfb, checksum verification.
4. **windows-build** (windows-latest) — analyze, the platform-safe and
   Windows-specific suites (`path_windows`, `secrets_windows`,
   `terminal_windows`, browser protocol, workspace), release build, and a launch
   smoke test that also enforces the 2000 ms PERF-01 cold-start budget.
5. **macos-build** (macos-latest) — configured build/test smoke (not yet run on
   a macOS host from this workspace).

`.github/workflows/release.yml` runs on a `v*` tag: build, optional signing
from `UPDATE_SIGNING_KEY`, package, verify, install/upgrade test, attach
artifacts to the GitHub release, and print (never silently execute) the
manifest publish step. A release without the signing secret produces an
unsigned build; clients with a configured public key refuse it, which is the
safe default.

## Running everything locally

```sh
export PUB_CACHE=/root/.pub-cache CI=true
flutter analyze --no-pub
flutter test --coverage
python3 tool/check_coverage.py coverage/lcov.info --total 51 --core 74
flutter build linux --release --no-pub
tool/package_linux.sh --skip-build
xvfb-run -a tool/test_install.sh dist/antigravity-*-linux-*.tar.gz
xvfb-run -a flutter test integration_test/app_test.dart -d linux --no-pub
xvfb-run -a flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/app_test.dart -d linux --no-pub
```

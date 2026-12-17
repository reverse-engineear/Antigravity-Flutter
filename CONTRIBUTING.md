# Contributing

Thanks for taking the time to improve the project. This repository is a
Flutter desktop clone of the Antigravity agent app; it is not affiliated with
or endorsed by Google.

## Before you start

- Read `README.md`, `docs/testing.md` and `SECURITY.md`.
- Security issues do **not** go in a public issue. Use a private advisory; see
  `SECURITY.md`.
- Check `task.md` for the current backlog and `RELEASE_READINESS.md` for what is
  actually verified. Do not claim a platform works because it compiles.

## Development setup

```bash
flutter pub get
flutter analyze --no-pub
flutter test
```

The Linux release path additionally uses `tool/package_linux.sh` and
`tool/test_install.sh`; both are exercised in CI.

## Ground rules

1. **Security checks stay in the execution layer.** Approvals, plan mode,
   sandboxing and redaction are enforced in `ToolRunner` and the policy
   services, not only in a widget. A new tool must go through the same gate.
2. **Never silently weaken a check to make a test pass.** If a test needs a
   different environment, inject it (see `Storage(enforcePermissions: false)`),
   not a production bypass.
3. **Preserve user data.** Writes are atomic; migrations keep a readable copy;
   destructive actions need an explicit user decision.
4. **No fabricated evidence.** Reports distinguish implemented, automated-test
   verified, runtime verified and remaining limitations. Include the command
   and its output in the matching report.
5. **Small, focused commits.** One concern per commit, with a message that says
   what changed and why.

## Tests

Every behaviour change needs a test at the lowest layer that can prove it:

- pure logic → unit test;
- file/path/concurrency → integration test with a temp directory;
- execution policy → the `ToolRunner` / agent-loop harness;
- a button a user clicks → widget test;
- packaging → `tool/test_install.sh`.

Coverage floors are a ratchet (`tool/check_coverage.py`): raise them when the
measured value rises, never lower them to fit a change. Flaky tests go through
the quarantine policy in `docs/testing.md`.

## Pull requests

- Describe the user-visible change and the risk.
- List the commands you ran and their result.
- Update `task.md` and, when applicable, `CHANGELOG.md`, reports and docs.
- Keep the diff reviewable; unrelated refactors belong in another PR.

By contributing you agree that your contribution is licensed under the MIT
license in `LICENSE`.

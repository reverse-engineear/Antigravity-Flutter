## What changed

<!-- One paragraph. Link the task id from task.md when there is one. -->

## Risk and rollback

<!-- What can this break? Is there a migration? How do we undo it? -->

## Evidence

Commands run and their result. Do not paste a green summary without the command.

```text
$ flutter analyze --no-pub
No issues found!

$ flutter test
All tests passed!
```

## Checklist

- [ ] Security checks stay in the execution layer (approval, policy, sandbox,
      redaction), not only in a widget.
- [ ] No production check was weakened to make a test pass.
- [ ] User data is preserved (atomic writes, migrations keep a readable copy,
      destructive actions are explicit).
- [ ] New behaviour has a test at the lowest layer that can prove it.
- [ ] `task.md` / `CHANGELOG.md` / reports updated where applicable.
- [ ] No macOS/Windows support claim without a real build and runtime check.

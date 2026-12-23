import 'dart:io';

import 'package:antigravity_flutter/core/services/git.dart';
import 'package:flutter_test/flutter_test.dart';

Future<bool> hasGit() async {
  try {
    final result = await Process.run('git', ['--version']);
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}

Future<void> git(Directory dir, List<String> args) async {
  final result = await Process.run('git', args, workingDirectory: dir.path);
  if (result.exitCode != 0) {
    throw StateError('git ${args.join(' ')} failed: ${result.stderr}');
  }
}

void main() {
  test('detects a non-repository and missing workspace', () async {
    final dir = await Directory.systemTemp.createTemp('git_nonrepo');
    addTearDown(() => dir.delete(recursive: true));
    final status = await readGitStatus(dir.path);
    expect(status.isRepo, isFalse);
    expect(status.error, contains('Not a git repository'));

    final missing = await readGitStatus('${dir.path}/nope');
    expect(missing.error, contains('does not exist'));

    expect((await readGitStatus('')).error, contains('No workspace'));
  });

  test('reads status, stages, diffs and commits', () async {
    if (!await hasGit()) return;
    final dir = await Directory.systemTemp.createTemp('git_repo');
    addTearDown(() => dir.delete(recursive: true));
    await git(dir, ['init']);
    await git(dir, ['config', 'user.email', 'test@example.com']);
    await git(dir, ['config', 'user.name', 'Test']);

    await File('${dir.path}/a.txt').writeAsString('one\n');
    await File('${dir.path}/b.txt').writeAsString('bee\n');

    var status = await readGitStatus(dir.path);
    expect(status.isRepo, isTrue);
    expect(status.branch, isNotEmpty);
    expect(status.changes, hasLength(2));
    expect(status.changes.every((c) => c.untracked), isTrue);
    expect(status.changes.map((c) => c.label), everyElement('U'));

    var result = await stagePath(dir.path, 'a.txt');
    expect(result.ok, isTrue);
    status = await readGitStatus(dir.path);
    final a = status.changes.firstWhere((c) => c.path == 'a.txt');
    expect(a.staged, isTrue);
    final b = status.changes.firstWhere((c) => c.path == 'b.txt');
    expect(b.staged, isFalse);

    final stagedDiff = await readGitDiff(dir.path, 'a.txt', staged: true);
    expect(stagedDiff.output, contains('+one'));

    result = await commitChanges(dir.path, 'first');
    expect(result.ok, isTrue, reason: result.output);
    status = await readGitStatus(dir.path);
    // b.txt was never staged, so it is still untracked after the commit.
    expect(status.changes.single.path, 'b.txt');
    expect(status.changes.single.untracked, isTrue);

    await File('${dir.path}/a.txt').writeAsString('two\n');
    status = await readGitStatus(dir.path);
    final modified = status.changes.firstWhere(
      (change) => change.path == 'a.txt',
    );
    expect(modified.path, 'a.txt');
    expect(modified.label, 'M');
    final diff = await readGitDiff(dir.path, 'a.txt');
    expect(diff.output, contains('-one'));
    expect(diff.output, contains('+two'));

    result = await stageAll(dir.path);
    expect(result.ok, isTrue);
    expect((await readGitStatus(dir.path)).stagedChanges, hasLength(2));
    result = await unstageAll(dir.path);
    expect(result.ok, isTrue);
    expect((await readGitStatus(dir.path)).stagedChanges, isEmpty);

    result = await createBranch(dir.path, 'feature');
    expect(result.ok, isTrue, reason: result.output);
    expect((await readGitStatus(dir.path)).branch, 'feature');
    final original = status.branch;
    result = await switchBranch(dir.path, original);
    expect(result.ok, isTrue, reason: result.output);
    expect((await readGitStatus(dir.path)).branch, original);
  });

  test('parses stash, tag, worktree and submodule output', () {
    final stashes = parseGitStashes(
      'stash@{0}\tWIP on main: 1234 wip\nstash@{1}\tOn feature: saved\n',
    );
    expect(stashes, hasLength(2));
    expect(stashes.first.index, 0);
    expect(stashes.first.branch, 'main');
    expect(stashes[1].branch, 'feature');
    expect(stashes[1].message, 'On feature: saved');

    final worktrees = parseGitWorktrees('''
worktree /tmp/repo
HEAD 1111111111111111111111111111111111111111
branch refs/heads/main

worktree /tmp/a b
HEAD 2222222222222222222222222222222222222222
detached

''');
    expect(worktrees, hasLength(2));
    expect(worktrees.first.branchLabel, 'main');
    expect(worktrees[1].path, '/tmp/a b');
    expect(worktrees[1].detached, isTrue);

    final modules = parseGitSubmodules('''
 1234567890abcdef sub/dir (v1.0)
-abcdef0123456789 missing
+9999999999999999 extra (heads/main)
U0000000000000000 conflicted
''');
    expect(modules, hasLength(4));
    expect(modules.first.path, 'sub/dir');
    expect(modules.first.describe, 'v1.0');
    expect(modules.first.initialized, isTrue);
    expect(modules[1].initialized, isFalse);
    expect(modules[2].outOfSync, isTrue);
    expect(modules[3].stateLabel, 'conflict');

    final tags = parseGitTags('v2\t2222\t2026-01-02\nv1\t1111\t2026-01-01\n');
    expect(tags.map((tag) => tag.name), ['v2', 'v1']);
    expect(tags.first.commit, '2222');
  });

  test('stashes can be saved, applied without dropping, and dropped', () async {
    if (!await hasGit()) return;
    final dir = await Directory.systemTemp.createTemp('git_stash');
    addTearDown(() => dir.delete(recursive: true));
    await git(dir, ['init']);
    await git(dir, ['config', 'user.email', 'test@example.com']);
    await git(dir, ['config', 'user.name', 'Test']);
    await git(dir, ['config', 'core.autocrlf', 'false']);
    await File('${dir.path}/a.txt').writeAsString('one\n');
    await git(dir, ['add', '-A']);
    await git(dir, ['commit', '-m', 'base']);

    await File('${dir.path}/a.txt').writeAsString('two\n');
    expect((await readGitStashes(dir.path)), isEmpty);
    final saved = await stashSave(dir.path, message: 'wip changes');
    expect(saved.ok, isTrue, reason: saved.output);
    expect((await readGitStatus(dir.path)).changes, isEmpty);

    final stashes = await readGitStashes(dir.path);
    expect(stashes, hasLength(1));
    expect(stashes.single.message, contains('wip changes'));

    final applied = await stashApply(dir.path, stashes.single.ref);
    expect(applied.ok, isTrue, reason: applied.output);
    expect((await readGitStashes(dir.path)), hasLength(1));
    expect(await File('${dir.path}/a.txt').readAsString(), 'two\n');

    final dropped = await stashDrop(dir.path, stashes.single.ref);
    expect(dropped.ok, isTrue, reason: dropped.output);
    expect((await readGitStashes(dir.path)), isEmpty);
  });

  test('tags are created, listed and deleted locally', () async {
    if (!await hasGit()) return;
    final dir = await Directory.systemTemp.createTemp('git_tags');
    addTearDown(() => dir.delete(recursive: true));
    await git(dir, ['init']);
    await git(dir, ['config', 'user.email', 'test@example.com']);
    await git(dir, ['config', 'user.name', 'Test']);
    await File('${dir.path}/a.txt').writeAsString('one\n');
    await git(dir, ['add', '-A']);
    await git(dir, ['commit', '-m', 'base']);

    var created = await createTag(dir.path, 'v1.0.0');
    expect(created.ok, isTrue, reason: created.output);
    created = await createTag(dir.path, 'v1.1.0', message: 'Release notes');
    expect(created.ok, isTrue, reason: created.output);
    created = await createTag(dir.path, '-bad');
    expect(created.ok, isFalse);

    final tags = await readGitTags(dir.path);
    expect(tags.map((tag) => tag.name), containsAll(['v1.0.0', 'v1.1.0']));
    expect(tags.firstWhere((tag) => tag.name == 'v1.1.0').commit, isNotEmpty);

    final deleted = await deleteTag(dir.path, 'v1.0.0');
    expect(deleted.ok, isTrue, reason: deleted.output);
    expect((await readGitTags(dir.path)).map((tag) => tag.name), ['v1.1.0']);
  });

  test('linked worktrees are added, listed and removed', () async {
    if (!await hasGit()) return;
    final dir = await Directory.systemTemp.createTemp('git_worktree');
    final other = await Directory.systemTemp.createTemp('git_worktree_other');
    addTearDown(() => dir.delete(recursive: true));
    addTearDown(() {
      try {
        other.deleteSync(recursive: true);
      } catch (_) {}
    });
    await git(dir, ['init']);
    await git(dir, ['config', 'user.email', 'test@example.com']);
    await git(dir, ['config', 'user.name', 'Test']);
    await File('${dir.path}/a.txt').writeAsString('one\n');
    await git(dir, ['add', '-A']);
    await git(dir, ['commit', '-m', 'base']);

    var worktrees = await readGitWorktrees(dir.path);
    expect(worktrees, hasLength(1));
    // Git prints worktree paths with forward slashes even on Windows.
    String normalize(String path) =>
        path.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    expect(normalize(worktrees.single.path), normalize(dir.path));

    final added = await addWorktree(
      dir.path,
      '${other.path}/linked',
      branch: 'review',
      createBranch: true,
    );
    expect(added.ok, isTrue, reason: added.output);
    worktrees = await readGitWorktrees(dir.path);
    expect(worktrees, hasLength(2));
    expect(worktrees.map((w) => w.branchLabel), contains('review'));
    expect(Directory('${other.path}/linked').existsSync(), isTrue);
    // The parent checkout is still where it was.
    expect((await readGitStatus(dir.path)).branch, isNotEmpty);

    final removed = await removeWorktree(dir.path, '${other.path}/linked');
    expect(removed.ok, isTrue, reason: removed.output);
    expect((await readGitWorktrees(dir.path)), hasLength(1));
  });

  test(
    'a merge conflict is detected, resolved by side and committed',
    () async {
      if (!await hasGit()) return;
      final dir = await Directory.systemTemp.createTemp('git_merge');
      addTearDown(() => dir.delete(recursive: true));
      await git(dir, ['init']);
      await git(dir, ['config', 'user.email', 'test@example.com']);
      await git(dir, ['config', 'user.name', 'Test']);
      await git(dir, ['config', 'core.autocrlf', 'false']);
      await File('${dir.path}/shared.txt').writeAsString('base\n');
      await git(dir, ['add', '-A']);
      await git(dir, ['commit', '-m', 'base']);
      final main = (await readGitStatus(dir.path)).branch;

      await git(dir, ['checkout', '-b', 'feature']);
      await File('${dir.path}/shared.txt').writeAsString('feature\n');
      await git(dir, ['commit', '-am', 'feature side']);
      await git(dir, ['checkout', main]);
      await File('${dir.path}/shared.txt').writeAsString('main\n');
      await git(dir, ['commit', '-am', 'main side']);

      expect(await readGitOperation(dir.path), GitOperation.none);
      final merge = await mergeBranch(dir.path, 'feature');
      expect(merge.ok, isFalse);
      expect(await readGitOperation(dir.path), GitOperation.merge);

      final status = await readGitStatus(dir.path);
      final conflict = status.changes.firstWhere(
        (change) => change.path == 'shared.txt',
      );
      expect(conflict.conflicted, isTrue);
      expect(
        gitConflictDescription(conflict.indexStatus, conflict.worktreeStatus),
        'both sides changed this path',
      );
      expect(
        await readConflictText(dir.path, 'shared.txt'),
        contains('<<<<<<<'),
      );

      final resolved = await resolveConflict(
        dir.path,
        'shared.txt',
        ours: true,
      );
      expect(resolved.ok, isTrue, reason: resolved.output);
      expect(await File('${dir.path}/shared.txt').readAsString(), 'main\n');
      final staged = await markConflictResolved(dir.path, 'shared.txt');
      expect(staged.ok, isTrue, reason: staged.output);

      final committed = await commitChanges(dir.path, 'merge feature');
      expect(committed.ok, isTrue, reason: committed.output);
      expect(await readGitOperation(dir.path), GitOperation.none);
      expect(
        (await readGitStatus(dir.path)).changes.where((c) => c.conflicted),
        isEmpty,
      );
    },
  );

  test('a rebase conflict can be resolved and continued', () async {
    if (!await hasGit()) return;
    final dir = await Directory.systemTemp.createTemp('git_rebase');
    addTearDown(() => dir.delete(recursive: true));
    await git(dir, ['init']);
    await git(dir, ['config', 'user.email', 'test@example.com']);
    await git(dir, ['config', 'user.name', 'Test']);
    await File('${dir.path}/a.txt').writeAsString('base\n');
    await git(dir, ['add', '-A']);
    await git(dir, ['commit', '-m', 'base']);
    final main = (await readGitStatus(dir.path)).branch;

    await git(dir, ['checkout', '-b', 'topic']);
    await File('${dir.path}/a.txt').writeAsString('topic\n');
    await git(dir, ['commit', '-am', 'topic side']);
    await git(dir, ['checkout', main]);
    await File('${dir.path}/a.txt').writeAsString('main\n');
    await git(dir, ['commit', '-am', 'main side']);
    await git(dir, ['checkout', 'topic']);

    final rebase = await rebaseBranch(dir.path, main);
    expect(rebase.ok, isFalse);
    expect(await readGitOperation(dir.path), GitOperation.rebase);

    final resolved = await resolveConflict(dir.path, 'a.txt', ours: false);
    expect(resolved.ok, isTrue, reason: resolved.output);
    final staged = await markConflictResolved(dir.path, 'a.txt');
    expect(staged.ok, isTrue, reason: staged.output);
    final continued = await continueRebase(dir.path);
    expect(continued.ok, isTrue, reason: continued.output);
    expect(await readGitOperation(dir.path), GitOperation.none);
    expect((await readGitStatus(dir.path)).branch, 'topic');
  });
}

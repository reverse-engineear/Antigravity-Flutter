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
  final result = await Process.run(
    'git',
    args,
    workingDirectory: dir.path,
  );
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
    final modified =
        status.changes.firstWhere((change) => change.path == 'a.txt');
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
}

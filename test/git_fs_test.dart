import 'dart:io';

import 'package:antigravity_flutter/core/services/git.dart';
import 'package:antigravity_flutter/core/services/workspace_fs.dart';
import 'package:flutter_test/flutter_test.dart';

/// Git reaches a remote checkout by running `git` through the workspace
/// backend. These tests drive the same code path with a local shell backend.
void main() {
  group('git through a workspace backend', () {
    late Directory dir;
    late LocalWorkspaceFs fs;

    Future<void> git(List<String> args) async {
      final result = await Process.run('git', args, workingDirectory: dir.path);
      if (result.exitCode != 0) {
        throw StateError('git ${args.join(' ')}: ${result.stderr}');
      }
    }

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('git-fs');
      fs = LocalWorkspaceFs(dir.path);
      await git(['init']);
      await git(['config', 'user.email', 'test@example.com']);
      await git(['config', 'user.name', 'Test']);
      await File('${dir.path}/a.txt').writeAsString('hello\n');
      await git(['add', 'a.txt']);
      await git(['commit', '-m', 'initial']);
    });

    tearDown(() => dir.delete(recursive: true));

    test('status, diff, stage and commit run through the backend', () async {
      final clean = await readGitStatus(dir.path, fs: fs);
      expect(clean.isRepo, isTrue);
      expect(clean.error, isNull);
      expect(clean.branch, isNotEmpty);
      expect(clean.changes, isEmpty);

      await File('${dir.path}/a.txt').writeAsString('hello\nworld\n');
      await File('${dir.path}/b.txt').writeAsString('new\n');

      final dirty = await readGitStatus(dir.path, fs: fs);
      expect(dirty.changes.map((change) => change.path), contains('a.txt'));
      expect(dirty.changes.map((change) => change.path), contains('b.txt'));

      final diff = await readGitDiff(dir.path, 'a.txt', fs: fs);
      expect(diff.output, contains('+world'));

      // Untracked files get a synthetic diff built from the backend's read.
      final untracked = await readGitDiff(dir.path, 'b.txt', fs: fs);
      expect(untracked.output, contains('new file mode'));
      expect(untracked.output, contains('+new'));

      expect(await stagePath(dir.path, 'a.txt', fs: fs), isA<GitResult>());
      final staged = await readGitStatus(dir.path, fs: fs);
      expect(
        staged.changes.firstWhere((change) => change.path == 'a.txt').indexStatus,
        'M',
      );

      expect(await stageAll(dir.path, fs: fs), isA<GitResult>());
      final commit = await commitChanges(dir.path, 'update', fs: fs);
      expect(commit.ok, isTrue, reason: commit.output);

      final log = await readGitLog(dir.path, fs: fs);
      expect(log.first.subject, 'update');
      expect(log, hasLength(2));

      final blame = await readGitBlame(dir.path, 'a.txt', fs: fs);
      expect(blame.ok, isTrue);
      expect(blame.output, contains('hello'));
    });

    test('failure output is reported instead of thrown', () async {
      final plain = await Directory.systemTemp.createTemp('git-fs-plain');
      addTearDown(() => plain.delete(recursive: true));
      final missing = await readGitStatus(
        plain.path,
        fs: LocalWorkspaceFs(plain.path),
      );
      expect(missing.isRepo, isFalse);
      expect(missing.error, 'Not a git repository.');
    });
  });
}

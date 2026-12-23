import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/checkpoints.dart';
import 'package:antigravity_flutter/core/services/search.dart';
import 'package:antigravity_flutter/core/services/tools.dart';
import 'package:antigravity_flutter/core/services/workspace_fs.dart';
import 'package:flutter_test/flutter_test.dart';

/// These groups emulate a remote POSIX host by running `/bin/sh` locally. That
/// is the same shell the real ssh/wsl/container launchers use on the far side,
/// but stock Windows has no `/bin/sh` on PATH.
final String? _posixShellSkip = Platform.isWindows
    ? 'Emulated remote hosts require /bin/sh; Windows has no POSIX shell.'
    : null;

String _sh(String script) => script;

void main() {
  group('paths and quoting', () {
    test('joinInside keeps paths in the workspace', () {
      expect(joinInside('/work', 'lib/a.dart'), '/work/lib/a.dart');
      expect(joinInside('/work/', './lib/a.dart'), '/work/lib/a.dart');
      expect(joinInside('/work', 'a/../b'), '/work/b');
      expect(joinInside('/work', ''), '/work');
      expect(joinInside('/work', '../etc/passwd'), isNull);
      expect(joinInside('/work', '/etc/passwd'), isNull);
      expect(joinInside('/work', r'C:\Windows\a'), isNull);
      expect(joinInside('', 'a'), isNull);
    });

    test('shQuote survives embedded single quotes', () {
      expect(shQuote('plain'), "'plain'");
      expect(shQuote("it's"), r"""'it'"'"'s'""");
      expect(shQuote(r'$HOME `x`'), r"'$HOME `x`'");
    });

    test('targets serialize and describe problems', () {
      const remote = WorkspaceTarget(
        kind: WorkspaceKind.ssh,
        root: '/srv/app',
        host: 'dev-box',
      );
      expect(remote.isRemote, isTrue);
      expect(remote.label, 'ssh://dev-box/srv/app');
      expect(remote.problem, isNull);
      expect(WorkspaceTarget.fromJson(remote.toJson()).host, 'dev-box');
      expect(
        const WorkspaceTarget(kind: WorkspaceKind.ssh).problem,
        'Choose an SSH host.',
      );
      expect(
        const WorkspaceTarget(kind: WorkspaceKind.container).problem,
        'Choose a running container.',
      );
      expect(const WorkspaceTarget().problem, isNull);
    });

    test('remote shells start in the workspace', () {
      expect(remoteShellCommand(const WorkspaceTarget()), isEmpty);
      final ssh = remoteShellCommand(
        const WorkspaceTarget(
          kind: WorkspaceKind.ssh,
          root: "/srv/it's",
          host: 'box',
        ),
      );
      expect(ssh.take(2), ['ssh', '-tt']);
      expect(ssh, contains('box'));
      expect(ssh.last, startsWith('cd '));
      expect(ssh.last, contains('exec sh -l'));

      final wsl = remoteShellCommand(
        const WorkspaceTarget(
          kind: WorkspaceKind.wsl,
          distro: 'Ubuntu',
          root: '/work',
        ),
      );
      expect(wsl.take(4), ['wsl', '-d', 'Ubuntu', '--']);

      final container = remoteShellCommand(
        const WorkspaceTarget(
          kind: WorkspaceKind.container,
          container: 'dev',
          root: '/work',
        ),
      );
      expect(container.take(4), ['docker', 'exec', '-i', 'dev']);
    });
  });

  group('local workspace', () {
    late Directory dir;
    late LocalWorkspaceFs fs;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('wsfs-local');
      fs = LocalWorkspaceFs(dir.path);
    });

    tearDown(() => dir.delete(recursive: true));

    test('write, read, exists, list and delete', () async {
      expect(await fs.write('src/a.dart', 'void main() {}\n'), isNull);
      expect(await fs.exists('src/a.dart'), isTrue);
      final read = await fs.read('src/a.dart');
      expect(read.text, 'void main() {}\n');
      expect(read.error, isNull);

      final missing = await fs.read('src/none.dart');
      expect(missing.text, isNull);
      expect(missing.error, 'File not found.');

      final listing = await fs.list('src');
      expect(listing.map((e) => e.name), ['a.dart']);
      expect(listing.single.isDirectory, isFalse);
      expect(listing.single.size, greaterThan(0));

      expect(await fs.list('nope'), isEmpty);
      expect(await fs.delete('src/a.dart'), isNull);
      expect(await fs.exists('src/a.dart'), isFalse);
      expect(await fs.delete('src/a.dart'), 'Path not found.');
    });

    test('tree, files, grep and find', () async {
      await fs.write('lib/a.dart', '// TODO one\nclass A {}\n');
      await fs.write('lib/deep/b.dart', 'class B {}\n');
      await fs.write('README.md', 'todo two\n');
      await fs.write('node_modules/x.js', 'todo three\n');

      final tree = await fs.tree();
      expect(tree.children.map((e) => e.name), ['lib', 'README.md']);
      final files = await fs.files();
      expect(files, contains('lib/a.dart'));
      expect(files, contains('lib/deep/b.dart'));
      expect(files, isNot(contains('node_modules/x.js')));

      final hits = await fs.grep('TODO', '');
      expect(hits, contains('lib/a.dart:1'));
      expect(hits, isNot(contains('node_modules')));

      final found = await fs.find('*.dart', 'lib');
      expect(found, contains('lib/a.dart'));
      expect(found, contains('lib/deep/b.dart'));
      expect(await fs.find('*.rs', 'lib'), isEmpty);
    });

    test('run executes in the workspace root', () async {
      await fs.write('hello.txt', 'hi\n');
      await fs.write('lib/keep.txt', '');
      await Directory('${dir.path}/lib').create(recursive: true);
      final result = await fs.run(
        Platform.isWindows ? 'type hello.txt' : 'cat hello.txt',
      );
      expect(result.exitCode, 0);
      expect(result.output.trim(), 'hi');
      final failing = await fs.run(Platform.isWindows ? 'exit /b 3' : 'exit 3');
      expect(failing.exitCode, 3);
      final nested = await fs.run(
        Platform.isWindows ? 'cd' : 'pwd',
        cwd: 'lib',
      );
      expect(nested.exitCode, 0);
      expect(
        nested.output.trim().replaceAll('\\', '/').toLowerCase(),
        '${dir.path}/lib'.replaceAll('\\', '/').toLowerCase(),
      );
    });

    test('a timed-out command is killed instead of left running', () async {
      final stopwatch = Stopwatch()..start();
      final result = await fs.run(
        Platform.isWindows
            ? 'ping -n 6 127.0.0.1 >nul & echo late > late.txt'
            : 'sleep 5; echo late > late.txt',
        timeout: const Duration(milliseconds: 400),
      );
      stopwatch.stop();
      expect(result.exitCode, -1);
      expect(result.output, contains('timed out'));
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 4)));
      // The shell and its child must both die; otherwise a build keeps writing
      // after the agent has already been told it failed.
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(File('${dir.path}/late.txt').existsSync(), isFalse);
    });
  });

  group('remote workspace over a local shell', () {
    late Directory dir;
    late RemoteWorkspaceFs fs;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('wsfs-remote');
      await Directory('${dir.path}/lib').create(recursive: true);
      // `sh -c` is the prefix the real launchers add after ssh/wsl/docker.
      fs = RemoteWorkspaceFs(
        WorkspaceTarget(kind: WorkspaceKind.ssh, root: dir.path, host: 'test'),
        prefix: ['/bin/sh', '-c'],
        localDirectory: dir.path,
      );
    });

    tearDown(() => dir.delete(recursive: true));

    test('round-trips text and reports missing files', () async {
      expect(await fs.write('lib/a.dart', 'void main() {}\n'), isNull);
      final read = await fs.read('lib/a.dart');
      expect(read.text, 'void main() {}\n');
      expect(await fs.exists('lib/a.dart'), isTrue);
      expect(await fs.exists('lib/nope.dart'), isFalse);
      final missing = await fs.read('lib/nope.dart');
      expect(missing.text, isNull);
      expect(missing.error, 'File not found.');
      expect(await fs.write('../escape', 'x'), contains('outside'));
    });

    test('lists, walks and searches', () async {
      await fs.write('lib/a.dart', '// TODO one\n');
      await fs.write('lib/deep/b.dart', 'class B {}\n');
      await fs.write('README.md', 'todo two\n');
      await fs.write('.git/config', 'todo three\n');

      final listing = await fs.list('lib');
      expect(listing.map((e) => e.name), ['deep', 'a.dart']);
      expect(listing.first.isDirectory, isTrue);

      final tree = await fs.tree();
      expect(tree.children.map((e) => e.name), ['lib', 'README.md']);
      expect(tree.children.first.children.first.name, 'deep');

      final files = await fs.files();
      expect(files, contains('lib/deep/b.dart'));
      expect(files, isNot(contains('.git/config')));

      final hits = await fs.grep('TODO', '');
      expect(hits, contains('lib/a.dart:1'));
      expect(await fs.grep('TODO', ''), isNot(contains('.git/config')));

      final found = await fs.find('*.dart', '');
      expect(found, contains('lib/a.dart'));
      expect(await fs.find('*.rs', ''), isEmpty);

      expect(await fs.run('echo ok'), isA<FsCommandResult>());
      expect((await fs.run('echo ok')).output.trim(), 'ok');
      expect((await fs.run('false')).exitCode, 1);

      expect(await fs.delete('lib/deep/b.dart'), isNull);
      expect(await fs.exists('lib/deep/b.dart'), isFalse);
    });

    test('a failed launcher turns into an error, not a crash', () async {
      final broken = RemoteWorkspaceFs(
        const WorkspaceTarget(
          kind: WorkspaceKind.container,
          root: '/srv',
          container: 'missing',
        ),
        prefix: ['definitely-not-a-launcher', '-x'],
      );
      final read = await broken.read('a.txt');
      expect(read.error, contains('Could not launch'));
      expect((await broken.run('echo hi')).exitCode, -1);
      expect(await broken.list(''), isEmpty);
      expect(await broken.write('a', 'b'), contains('Could not launch'));
    });
  }, skip: _posixShellSkip);

  group('createWorkspaceFs', () {
    test('falls back to local when the remote target is incomplete', () {
      final fs = createWorkspaceFs(
        const WorkspaceTarget(kind: WorkspaceKind.container, root: '/srv'),
        fallbackRoot: '/tmp',
      );
      expect(fs.isRemote, isFalse);
      expect(fs.root, '/tmp');
    });

    test('uses the remote root when the target is complete', () {
      final fs = createWorkspaceFs(
        const WorkspaceTarget(
          kind: WorkspaceKind.wsl,
          root: '/home/me/app',
          distro: 'Ubuntu',
        ),
      );
      expect(fs.isRemote, isTrue);
      expect(fs.label, 'wsl://Ubuntu/home/me/app');
    });
  });

  group('agent tools over a remote workspace', () {
    late Directory dir;
    late ToolRunner runner;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('wsfs-tools');
      final fs = RemoteWorkspaceFs(
        WorkspaceTarget(kind: WorkspaceKind.ssh, root: dir.path, host: 'test'),
        prefix: ['/bin/sh', '-c'],
      );
      runner = ToolRunner(dir.path, fs: fs);
    });

    tearDown(() => dir.delete(recursive: true));

    test('write, read, edit, list, grep, find, sed and run', () async {
      final write = await runner.run('write_file', {
        'path': 'src/a.dart',
        'content': 'one\ntwo\n',
      });
      expect(write.failed, isFalse);
      expect(write.diff, contains('+ one'));

      final read = await runner.run('read_file', {
        'path': 'src/a.dart',
        'start_line': 2,
      });
      expect(read.output, '2: two');

      final edit = await runner.run('edit_file', {
        'path': 'src/a.dart',
        'old_text': 'two',
        'new_text': 'three',
      });
      expect(edit.failed, isFalse);

      final listing = await runner.run('list_dir', {'path': 'src'});
      expect(listing.output.trim(), 'a.dart');

      final grep = await runner.run('grep', {
        'pattern': 'three',
        'path': 'src',
      });
      expect(grep.output, contains('src/a.dart:2: three'));

      final found = await runner.run('find', {'pattern': '*.dart', 'path': ''});
      expect(found.output.trim(), 'src/a.dart');

      final sed = await runner.run('sed', {
        'path': 'src/a.dart',
        'start_line': 1,
        'end_line': 1,
        'replacement': 'ONE',
      });
      expect(sed.failed, isFalse);
      final after = await runner.run('read_file', {'path': 'src/a.dart'});
      expect(after.output, '1: ONE\n2: three');

      final command = await runner.run('run_command', {
        'CommandLine': 'cat src/a.dart',
      });
      expect(command.exitCode, 0);
      expect(command.output, contains('ONE'));

      final cwd = await runner.run('run_command', {
        'CommandLine': 'pwd',
        'Cwd': 'src',
      });
      expect(cwd.output.trim(), '${dir.path}/src');

      final missing = await runner.run('read_file', {'path': 'src/none'});
      expect(missing.failed, isTrue);
      expect(missing.output, 'File not found.');
    });
  }, skip: _posixShellSkip);

  group('remote search and replace', () {
    late Directory dir;
    late WorkspaceFs fs;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('wsfs-search');
      await Directory('${dir.path}/lib').create(recursive: true);
      fs = RemoteWorkspaceFs(
        WorkspaceTarget(kind: WorkspaceKind.ssh, root: dir.path, host: 'test'),
        prefix: ['/bin/sh', '-c'],
      );
      await fs.write('lib/a.dart', 'final needle = 1;\n');
      await fs.write('lib/b.dart', '// nothing\n');
    });

    tearDown(() => dir.delete(recursive: true));

    test('finds hits and replaces only matching files', () async {
      final result = await searchWorkspaceFs(fs, 'needle');
      expect(result.hits, hasLength(1));
      expect(result.hits.single.path, 'lib/a.dart');
      expect(result.hits.single.line, 1);
      expect(result.hits.single.preview, contains('final needle'));

      final summary = await replaceInWorkspaceFs(
        fs,
        'needle',
        'thread',
        only: result.hits.map((hit) => hit.path).toList(),
      );
      expect(summary.error, isNull);
      expect(summary.replacements, 1);
      expect(summary.files, 1);
      expect((await fs.read('lib/a.dart')).text, 'final thread = 1;\n');
      expect((await fs.read('lib/b.dart')).text, '// nothing\n');

      final insensitive = await searchWorkspaceFs(fs, 'THREAD');
      expect(insensitive.hits, hasLength(1));
      final exact = await searchWorkspaceFs(fs, 'THREAD', caseSensitive: true);
      expect(exact.hits, isEmpty);
    });
  }, skip: _posixShellSkip);

  group('remote checkpoints', () {
    late Directory dir;
    late WorkspaceFs fs;
    late ToolRunner runner;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('wsfs-checkpoint');
      fs = RemoteWorkspaceFs(
        WorkspaceTarget(kind: WorkspaceKind.ssh, root: dir.path, host: 'test'),
        prefix: ['/bin/sh', '-c'],
      );
      runner = ToolRunner(dir.path, fs: fs);
    });

    tearDown(() => dir.delete(recursive: true));

    Checkpoint checkpointFrom(ChangeJournal journal) => Checkpoint(
      id: 'cp',
      label: 'test',
      messageIndex: 0,
      createdAt: DateTime.now(),
      files: [
        for (final record in journal.records.values)
          CheckpointFile(
            path: record.path,
            existed: record.existed,
            content: record.content ?? '',
            complete: record.complete,
          ),
      ],
    );

    test('captures pre-images and restores them through the backend', () async {
      final journal = ChangeJournal();
      runner.journal = journal;
      await runner.run('write_file', {'path': 'a.txt', 'content': 'one'});
      expect(journal.records['a.txt']!.existed, isFalse);

      final created = checkpointFrom(journal);
      expect(await fs.exists('a.txt'), isTrue);
      final deleted = await CheckpointService.restore(created, remoteFs: fs);
      expect(deleted.deleted, 1);
      expect(await fs.exists('a.txt'), isFalse);

      await fs.write('b.txt', 'old');
      final journal2 = ChangeJournal();
      runner.journal = journal2;
      await runner.run('edit_file', {
        'path': 'b.txt',
        'old_text': 'old',
        'new_text': 'new',
      });
      expect(journal2.records['b.txt']!.existed, isTrue);
      expect(journal2.records['b.txt']!.content, 'old');
      final edited = checkpointFrom(journal2);
      expect((await fs.read('b.txt')).text, 'new');
      final restored = await CheckpointService.restore(edited, remoteFs: fs);
      expect(restored.restored, 1);
      expect((await fs.read('b.txt')).text, 'old');
    });

    test('snapshots a remote workspace with the same limits', () async {
      await fs.write('lib/a.dart', 'class A {}\n');
      await fs.write('lib/image.png', 'not really a png');
      final snapshot = await CheckpointService.snapshotWorkspaceFs(fs);
      expect(snapshot.map((file) => file.path), contains('lib/a.dart'));
      expect(
        snapshot.map((file) => file.path),
        isNot(contains('lib/image.png')),
      );
    });
  }, skip: _posixShellSkip);

  // Keeps the analyzer from flagging the unused helper if a case is removed.
  test('helper stays referenced', () {
    expect(_sh('x'), 'x');
  });
}

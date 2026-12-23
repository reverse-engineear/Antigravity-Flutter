import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/services/run_store.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/services/workspace.dart';
import 'package:antigravity_flutter/core/services/workspace_fs.dart';
import 'package:flutter_test/flutter_test.dart';

/// Path containment is a security boundary: the model chooses these strings.
/// Every escape shape the agent can produce is enumerated here rather than
/// trusted to the happy-path symlink review.
String _inside(Directory root, String relative) =>
    [root.path, ...relative.split('/')].join(Platform.pathSeparator);

String _forward(Directory root, String relative) {
  final base = root.path.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
  return '$base/$relative';
}

/// Symlink creation needs Developer Mode or an elevated token on Windows;
/// skip the link-shaped cases only when the host refuses to make one.
final String? _symlinkSkip = () {
  final probe = Directory.systemTemp.createTempSync('agy-symlink-probe-');
  try {
    Link('${probe.path}/link').createSync(probe.path);
    return null;
  } catch (_) {
    return 'Creating symlinks is not permitted on this host.';
  } finally {
    try {
      probe.deleteSync(recursive: true);
    } catch (_) {}
  }
}();

void main() {
  late Directory root;
  late Directory outside;

  setUp(() {
    root = Directory.systemTemp.createTempSync('agy-path-');
    outside = Directory.systemTemp.createTempSync('agy-out-');
    File('${root.path}/inside.txt').writeAsStringSync('ok');
    File('${outside.path}/secret.txt').writeAsStringSync('secret');
  });

  tearDown(() {
    for (final dir in [root, outside]) {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  group('resolveInsideWorkspace', () {
    test('accepts plain relative paths', () {
      expect(
        resolveInsideWorkspace(root.path, 'a.txt'),
        _inside(root, 'a.txt'),
      );
      expect(
        resolveInsideWorkspace(root.path, 'deep/nested/a.txt'),
        _inside(root, 'deep/nested/a.txt'),
      );
    });

    test('normalizes redundant separators and dots', () {
      expect(
        resolveInsideWorkspace(root.path, './a//b/./c'),
        _inside(root, 'a/b/c'),
      );
      expect(resolveInsideWorkspace(root.path, 'a/../b'), _inside(root, 'b'));
    });

    test('accepts the empty path as the root itself', () {
      expect(resolveInsideWorkspace(root.path, '   '), root.path);
    });

    test('rejects absolute POSIX paths', () {
      expect(resolveInsideWorkspace(root.path, '/etc/passwd'), isNull);
      expect(
        resolveInsideWorkspace(root.path, '${outside.path}/secret.txt'),
        isNull,
      );
    });

    test('rejects Windows drive and UNC paths', () {
      expect(resolveInsideWorkspace(root.path, r'C:\Windows\win.ini'), isNull);
      expect(resolveInsideWorkspace(root.path, r'\\server\share\file'), isNull);
    });

    test('rejects any leading .. sequence', () {
      expect(resolveInsideWorkspace(root.path, '..'), isNull);
      expect(resolveInsideWorkspace(root.path, '../outside.txt'), isNull);
      expect(resolveInsideWorkspace(root.path, 'a/../../outside.txt'), isNull);
      expect(resolveInsideWorkspace(root.path, 'a/b/../../../x'), isNull);
    });

    test('allows .. that stays inside the workspace', () {
      expect(
        resolveInsideWorkspace(root.path, 'a/../a.txt'),
        _inside(root, 'a.txt'),
      );
    });

    test('rejects a symlink that points outside', () {
      Link('${root.path}/link').createSync(outside.path);
      expect(resolveInsideWorkspace(root.path, 'link/secret.txt'), isNull);
      expect(resolveInsideWorkspace(root.path, 'link'), isNull);
    }, skip: _symlinkSkip);

    test('allows a symlink that points inside', () {
      Directory('${root.path}/real').createSync();
      Link('${root.path}/alias').createSync('${root.path}/real');
      expect(
        resolveInsideWorkspace(root.path, 'alias/x.txt'),
        _inside(root, 'alias/x.txt'),
      );
    }, skip: _symlinkSkip);

    test('rejects a dangling symlink', () {
      Link('${root.path}/dead').createSync('${outside.path}/gone');
      expect(resolveInsideWorkspace(root.path, 'dead/file'), isNull);
    }, skip: _symlinkSkip);

    test('rejects a symlink loop', () {
      Link('${root.path}/loop').createSync('${root.path}/loop');
      expect(resolveInsideWorkspace(root.path, 'loop/file'), isNull);
    }, skip: _symlinkSkip);

    test('a non-existent root is treated as trusted (new workspace)', () {
      final missing = _inside(root, 'new-project');
      expect(
        resolveInsideWorkspace(missing, 'a.txt'),
        '$missing${Platform.pathSeparator}a.txt',
      );
    });
  });

  group('joinInside and joinInsideSecure', () {
    test('lexical join refuses absolute paths and escapes', () {
      expect(joinInside(root.path, '/etc/passwd'), isNull);
      expect(joinInside(root.path, '../x'), isNull);
      expect(joinInside(root.path, 'a/b'), _forward(root, 'a/b'));
    });

    test('secure join adds the symlink check', () {
      Link('${root.path}/link').createSync(outside.path);
      expect(joinInsideSecure(root.path, 'link/secret.txt'), isNull);
      expect(
        joinInsideSecure(root.path, 'inside.txt'),
        _forward(root, 'inside.txt'),
      );
      expect(
        joinInsideSecure(root.path, 'new/dir/file.txt'),
        _forward(root, 'new/dir/file.txt'),
      );
    }, skip: _symlinkSkip);
  });

  group('readWorkspaceText and writeWorkspaceText', () {
    test('round-trips a file', () async {
      expect(
        await writeWorkspaceText(root.path, 'notes/today.md', 'hi'),
        isNull,
      );
      final read = await readWorkspaceText(root.path, 'notes/today.md');
      expect(read.text, 'hi');
      expect(read.error, isNull);
    });

    test('refuses an escape without touching the outside file', () async {
      final error = await writeWorkspaceText(
        root.path,
        '../secret.txt',
        'pwned',
      );
      expect(error, isNotNull);
      expect(File('${outside.path}/secret.txt').readAsStringSync(), 'secret');
    });

    test('refuses binary and oversized files', () async {
      File('${root.path}/bin.dat').writeAsBytesSync([1, 0, 2]);
      expect(
        (await readWorkspaceText(root.path, 'bin.dat')).error,
        'Binary file.',
      );

      final big = List<int>.filled(2 * 1024 * 1024 + 10, 65);
      File('${root.path}/big.txt').writeAsBytesSync(big);
      final read = await readWorkspaceText(root.path, 'big.txt');
      expect(read.error, contains('too large'));
    });

    test('reports a missing file', () async {
      final read = await readWorkspaceText(root.path, 'nope.txt');
      expect(read.error, 'File not found.');
    });
  });

  group('Storage atomic writes', () {
    late Storage storage;

    setUp(() {
      storage = Storage(directory: root, enforcePermissions: false);
    });

    test('keeps the previous file as .bak', () async {
      await storage.writeJsonAtomic('state.json', {'v': 1});
      await storage.writeJsonAtomic('state.json', {'v': 2});
      expect(await storage.readJson('state.json'), {'v': 2});
      final backup = await storage.readJson('state.json.bak');
      expect(backup, {'v': 1});
    });

    test('a failure leaves the previous complete file readable', () async {
      await storage.writeJsonAtomic('state.json', {'ok': true});
      // A value that jsonEncode cannot serialize forces the write to fail
      // after the temp file exists.
      final cyclic = <String, dynamic>{};
      cyclic['self'] = cyclic;
      await storage.writeJsonAtomic('state.json', cyclic);
      expect(await storage.readJson('state.json'), {'ok': true});
      expect(File('${root.path}/state.json.tmp').existsSync(), isFalse);
    });

    test('concurrent writers never produce a partial JSON document', () async {
      await storage.writeJsonAtomic('state.json', {'n': 0});
      await Future.wait([
        for (var i = 1; i <= 20; i++)
          storage.writeJsonAtomic('state.json', {'n': i, 'blob': 'x' * 1000}),
      ]);
      final json = await storage.readJson('state.json');
      expect(json, isA<Map>());
      expect(json!['n'], isA<int>());
    });
  });

  group('RunStore concurrency and recovery', () {
    late Storage storage;

    setUp(() {
      storage = Storage(directory: root, enforcePermissions: false);
    });

    test('parallel saves leave a valid journal', () async {
      final store = RunStore(storage);
      await store.load();
      for (var i = 0; i < 10; i++) {
        store.begin(
          conversationId: 'c1',
          workspace: root.path,
          modelLabel: 'test',
          lastUserText: 'task $i',
          messageIndex: i,
        );
      }
      await Future.wait([for (var i = 0; i < 5; i++) store.save()]);

      final fresh = RunStore(storage);
      await fresh.load();
      expect(fresh.runs, isNotEmpty);
      expect(fresh.runs.length, lessThanOrEqualTo(RunStore.maxRuns));
      for (final run in fresh.runs) {
        expect(run.id, startsWith('run_'));
      }
    });

    test('running at load becomes interrupted, done stays done', () async {
      final store = RunStore(storage);
      await store.load();
      final crashed = store.begin(
        conversationId: 'c',
        workspace: '',
        modelLabel: 'm',
        lastUserText: 'x',
        messageIndex: 0,
      );
      final done = store.begin(
        conversationId: 'c',
        workspace: '',
        modelLabel: 'm',
        lastUserText: 'y',
        messageIndex: 0,
      );
      await store.finish(done, status: 'done');
      await store.finish(crashed, status: 'running');
      // finish(running) is not the production path; force the on-disk status
      // to what a killed process would leave.
      await store.save();
      final onDisk = File('${root.path}/runs.json');
      final decoded = jsonDecode(onDisk.readAsStringSync()) as Map;
      for (final raw in decoded['runs'] as List) {
        if (raw['id'] == crashed.id) raw['status'] = 'running';
      }
      onDisk.writeAsStringSync(jsonEncode(decoded));

      final fresh = RunStore(storage);
      await fresh.load();
      final byId = {for (final run in fresh.runs) run.id: run};
      expect(byId[crashed.id]!.status, 'interrupted');
      expect(byId[done.id]!.status, 'done');
    });

    test('falls back to .bak when the primary journal is corrupt', () async {
      await storage.writeJsonAtomic('runs.json', {
        'runs': [
          {
            'id': 'recovered',
            'conversationId': 'c',
            'workspace': '',
            'modelLabel': 'm',
            'lastUserText': 'x',
            'messageIndex': 0,
            'startedAt': '2026-12-17T00:00:00.000',
            'status': 'done',
          },
        ],
      });
      await storage.writeJsonAtomic('runs.json', {'runs': []});
      // Corrupt the primary file the way a torn write would.
      File('${root.path}/runs.json').writeAsStringSync('{"runs": [');

      final store = RunStore(storage);
      await store.load();
      expect(store.runs.map((r) => r.id), contains('recovered'));
    });

    test('prunes to maxRuns, keeping the newest', () async {
      final store = RunStore(storage);
      await store.load();
      final ids = <String>[];
      for (var i = 0; i < RunStore.maxRuns + 5; i++) {
        final run = store.begin(
          conversationId: 'c',
          workspace: '',
          modelLabel: 'm',
          lastUserText: 'x',
          messageIndex: i,
        );
        ids.add(run.id);
        store.touch(run);
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      await store.save();
      final fresh = RunStore(storage);
      await fresh.load();
      expect(fresh.runs.length, RunStore.maxRuns);
      expect(fresh.runs.map((r) => r.id), isNot(contains(ids.first)));
      expect(fresh.runs.map((r) => r.id), contains(ids.last));
    });
  });
}

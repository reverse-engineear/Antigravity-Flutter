import 'dart:io';

import 'package:antigravity_flutter/core/services/workspace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tree sorts directories first and skips build/VCS folders', () async {
    final dir = await Directory.systemTemp.createTemp('workspace_tree');
    addTearDown(() => dir.delete(recursive: true));
    await Directory('${dir.path}/src/lib').create(recursive: true);
    await Directory('${dir.path}/.git').create();
    await Directory('${dir.path}/node_modules').create();
    await Directory('${dir.path}/build').create();
    await File('${dir.path}/src/main.dart').writeAsString('void main() {}');
    await File('${dir.path}/README.md').writeAsString('# hi');
    await File('${dir.path}/.gitignore').writeAsString('build/');
    await File('${dir.path}/.git/config').writeAsString('secret');
    await File('${dir.path}/node_modules/x.js').writeAsString('junk');

    final tree = await buildWorkspaceTree(dir.path);
    final names = tree.children.map((entry) => entry.name).toList();
    expect(names.first, 'src');
    expect(names, containsAll(['README.md', '.gitignore']));
    expect(names, isNot(contains('.git')));
    expect(names, isNot(contains('node_modules')));
    expect(names, isNot(contains('build')));

    final src = tree.children.firstWhere((entry) => entry.name == 'src');
    final lib = src.children.firstWhere((entry) => entry.name == 'lib');
    expect(lib.isDirectory, isTrue);
    final main = src.children.firstWhere((entry) => entry.name == 'main.dart');
    expect(main.path, 'src/main.dart');
    expect(main.size, 'void main() {}'.length);
  });

  test('tree growth is bounded by maxEntries and maxDepth', () async {
    final dir = await Directory.systemTemp.createTemp('workspace_bounds');
    addTearDown(() => dir.delete(recursive: true));
    for (var i = 0; i < 30; i++) {
      await File('${dir.path}/f$i.txt').writeAsString('$i');
    }
    await Directory('${dir.path}/a/b/c/d').create(recursive: true);
    await File('${dir.path}/a/b/c/d/deep.txt').writeAsString('deep');

    final bounded = await buildWorkspaceTree(dir.path, maxEntries: 10);
    var total = 0;
    void count(WorkspaceEntry entry) {
      total++;
      for (final child in entry.children) {
        count(child);
      }
    }

    count(bounded);
    expect(total, lessThanOrEqualTo(11)); // 10 visible entries + root
    expect(bounded.children.length, greaterThan(1));

    final shallow = await buildWorkspaceTree(dir.path, maxDepth: 2);
    final a = shallow.children.firstWhere((entry) => entry.name == 'a');
    final b = a.children.firstWhere((entry) => entry.name == 'b');
    expect(b.isDirectory, isTrue);
    // At the depth limit the child directory is listed but not read.
    expect(b.children, hasLength(1));
    expect(b.children.single.name, 'c');
    expect(b.children.single.children, isEmpty);
  });

  test('listWorkspaceFiles flattens files in bounded tree order', () async {
    final dir = await Directory.systemTemp.createTemp('workspace_files');
    addTearDown(() => dir.delete(recursive: true));
    await Directory('${dir.path}/src/lib').create(recursive: true);
    await File('${dir.path}/src/main.dart').writeAsString('main');
    await File('${dir.path}/src/lib/util.dart').writeAsString('util');
    await File('${dir.path}/README.md').writeAsString('# hi');
    await Directory('${dir.path}/.git').create();
    await File('${dir.path}/.git/config').writeAsString('x');

    final files = await listWorkspaceFiles(dir.path);
    expect(files,
        containsAll(['src/main.dart', 'src/lib/util.dart', 'README.md']));
    expect(files.any((path) => path.startsWith('.git')), isFalse);
    expect(await listWorkspaceFiles('   '), isEmpty);

    final limited = await listWorkspaceFiles(dir.path, limit: 2);
    expect(limited, hasLength(2));
  });

  test('resolveInsideWorkspace rejects escapes and accepts nested paths', () {
    final root = Directory.systemTemp.path;
    expect(resolveInsideWorkspace(root, 'a/b.txt'),
        '${Directory(root).absolute.path}${Platform.pathSeparator}a${Platform.pathSeparator}b.txt');
    expect(resolveInsideWorkspace(root, '../outside.txt'), isNull);
    expect(resolveInsideWorkspace(root, 'a/../../outside.txt'), isNull);
    expect(resolveInsideWorkspace('', 'a.txt'), isNull);
    expect(resolveInsideWorkspace(root, File('/etc/passwd').path), isNull);
  });

  test('read/write round-trip and binary refusal', () async {
    final dir = await Directory.systemTemp.createTemp('workspace_io');
    addTearDown(() => dir.delete(recursive: true));

    expect(await writeWorkspaceText(dir.path, 'notes/a.txt', 'hello'), isNull);
    final read = await readWorkspaceText(dir.path, 'notes/a.txt');
    expect(read.text, 'hello');
    expect(read.error, isNull);

    await File('${dir.path}/blob.bin').writeAsBytes([0, 1, 2, 3]);
    final binary = await readWorkspaceText(dir.path, 'blob.bin');
    expect(binary.text, isNull);
    expect(binary.error, 'Binary file.');

    final missing = await readWorkspaceText(dir.path, 'nope.txt');
    expect(missing.error, 'File not found.');

    final escape = await writeWorkspaceText(dir.path, '../x.txt', 'bad');
    expect(escape, isNotNull);
  });
}

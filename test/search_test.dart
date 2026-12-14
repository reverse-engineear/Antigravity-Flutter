import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/search.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('agy-search');
    Future<void> write(String path, String contents) async {
      final file = File('${root.path}/$path');
      await file.parent.create(recursive: true);
      await file.writeAsString(contents);
    }

    await write('src/a.dart', 'Hello World\nhello again\nthird\n');
    await write('docs/readme.md', 'hello docs\n');
    await write('node_modules/pkg/index.js', 'hello dependency\n');
    await write('.git/config', 'hello git\n');
    await write('assets/logo.txt', 'nothing here\n');
    await File('${root.path}/assets/blob.bin')
        .writeAsBytes('hello\u0000binary'.codeUnits);
  });

  tearDown(() async {
    await root.delete(recursive: true);
  });

  test('finds every match and skips ignored directories', () async {
    final result = await searchWorkspace(root.path, 'hello');
    expect(result.error, isNull);
    expect(result.hits.map((hit) => hit.path).toSet(), {
      'src/a.dart',
      'docs/readme.md',
    });
    expect(result.filesMatched, 2);
    expect(result.hits, hasLength(3));
    expect(result.hits.first.line, 1);

    final second = result.hits.firstWhere((hit) => hit.path == 'src/a.dart');
    expect(second.column, 1);
    expect(second.preview, 'Hello World');
  });

  test('case sensitivity and regex change the result set', () async {
    final sensitive = await searchWorkspace(root.path, 'Hello', caseSensitive: true);
    expect(sensitive.hits, hasLength(1));
    expect(sensitive.hits.single.path, 'src/a.dart');

    final regex = await searchWorkspace(root.path, r'h[a-z]+o', regex: true);
    expect(regex.hits, isNotEmpty);
    expect(regex.hits.every((hit) => hit.length > 1), isTrue);

    final invalid = await searchWorkspace(root.path, '(');
    expect(invalid.error, isNull);

    final broken = await searchWorkspace(root.path, '(', regex: true);
    expect(broken.error, contains('Invalid pattern'));
  });

  test('include filter, truncation and empty queries', () async {
    final onlyDart = await searchWorkspace(root.path, 'hello', include: '*.dart');
    expect(onlyDart.hits.every((hit) => hit.path.endsWith('.dart')), isTrue);
    expect(onlyDart.hits, hasLength(2));

    final limited = await searchWorkspace(root.path, 'hello', maxResults: 1);
    expect(limited.hits, hasLength(1));
    expect(limited.truncated, isTrue);

    final empty = await searchWorkspace(root.path, '   ');
    expect(empty.hits, isEmpty);

    final missing = await searchWorkspace('${root.path}/nope', 'hello');
    expect(missing.error, contains('not found'));
  });

  test('replace rewrites only the requested files', () async {
    final result = await searchWorkspace(root.path, 'hello');
    final docsOnly = result.hits
        .where((hit) => hit.path == 'docs/readme.md')
        .map((hit) => hit.path)
        .toSet()
        .toList();

    final summary = await replaceInWorkspace(
      root.path,
      'hello',
      'goodbye',
      only: docsOnly,
    );
    expect(summary.error, isNull);
    expect(summary.files, 1);
    expect(summary.replacements, 1);
    expect(
      await File('${root.path}/docs/readme.md').readAsString(),
      'goodbye docs\n',
    );
    expect(
      await File('${root.path}/src/a.dart').readAsString(),
      contains('Hello World'),
    );
  });
}

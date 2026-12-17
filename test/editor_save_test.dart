import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/editor_save.dart';
import 'package:antigravity_flutter/core/services/workspace_fs.dart';

/// A save must never silently overwrite an external change. The dialog is the
/// UI's job; this proves the decision underneath it.
void main() {
  late Directory dir;
  late LocalWorkspaceFs fs;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-save-');
    fs = LocalWorkspaceFs(dir.path);
    File('${dir.path}/a.dart').writeAsStringSync('base\n');
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('an unchanged file saves normally', () async {
    final result = await writeEditorBuffer(
      fs: fs,
      path: 'a.dart',
      buffer: 'edited\n',
      saved: 'base\n',
    );
    expect(result.saved, isTrue);
    expect(File('${dir.path}/a.dart').readAsStringSync(), 'edited\n');
  });

  test('an external change is reported instead of overwritten', () async {
    File('${dir.path}/a.dart').writeAsStringSync('from another editor\n');
    final result = await writeEditorBuffer(
      fs: fs,
      path: 'a.dart',
      buffer: 'my typing\n',
      saved: 'base\n',
    );
    expect(result.conflicted, isTrue);
    expect(result.conflictText, 'from another editor\n');
    expect(File('${dir.path}/a.dart').readAsStringSync(),
        'from another editor\n');
  });

  test('force writes after the user chooses to overwrite', () async {
    File('${dir.path}/a.dart').writeAsStringSync('theirs\n');
    final result = await writeEditorBuffer(
      fs: fs,
      path: 'a.dart',
      buffer: 'mine\n',
      saved: 'base\n',
      force: true,
    );
    expect(result.saved, isTrue);
    expect(File('${dir.path}/a.dart').readAsStringSync(), 'mine\n');
  });

  test('a file that already matches the buffer is not a conflict', () async {
    File('${dir.path}/a.dart').writeAsStringSync('same\n');
    final result = await writeEditorBuffer(
      fs: fs,
      path: 'a.dart',
      buffer: 'same\n',
      saved: 'base\n',
    );
    expect(result.saved, isTrue);
    expect(result.conflicted, isFalse);
  });

  test('a write failure is surfaced', () async {
    final result = await writeEditorBuffer(
      fs: fs,
      path: '../outside.dart',
      buffer: 'x',
      saved: '',
    );
    expect(result.saved, isFalse);
    expect(result.error, isNotNull);
  });
}

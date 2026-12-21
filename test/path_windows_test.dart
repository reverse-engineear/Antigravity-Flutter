import 'dart:io';

import 'package:antigravity_flutter/core/services/workspace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('agy-win-path-');
  });

  tearDown(() {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  });

  test(
    'Windows drive roots are case-insensitive and separators are handled',
    () {
      final upper = root.path;
      final lower = upper[0].toLowerCase() + upper.substring(1);
      expect(resolveInsideWorkspace(lower, 'a/b.txt'), isNotNull);
      expect(resolveInsideWorkspace(upper, r'a\b.txt'), isNotNull);
      expect(
        resolveInsideWorkspace(upper, r'a\b.txt'),
        '$upper${Platform.pathSeparator}a${Platform.pathSeparator}b.txt',
      );
      expect(
        resolveInsideWorkspace('$upper${Platform.pathSeparator}', 'a.txt'),
        '$upper${Platform.pathSeparator}a.txt',
      );
    },
    skip: !Platform.isWindows ? 'Windows paths only' : false,
  );

  test(
    'Windows rejects drive letters, UNC shares, device paths and escapes',
    () {
      expect(resolveInsideWorkspace(root.path, r'C:\Windows\win.ini'), isNull);
      expect(resolveInsideWorkspace(root.path, r'c:/Windows/win.ini'), isNull);
      expect(
        resolveInsideWorkspace(root.path, r'\\server\share\file.txt'),
        isNull,
      );
      expect(resolveInsideWorkspace(root.path, r'\\?\C:\Windows'), isNull);
      expect(resolveInsideWorkspace(root.path, r'\\.\pipe\name'), isNull);
      expect(resolveInsideWorkspace(root.path, r'..\outside.txt'), isNull);
      expect(resolveInsideWorkspace(root.path, r'a\..\..\outside.txt'), isNull);
      expect(resolveInsideWorkspace(root.path, r'a\..\b\file.txt'), isNotNull);
    },
    skip: !Platform.isWindows ? 'Windows paths only' : false,
  );

  test(
    'Windows accepts a nested path longer than the legacy MAX_PATH marker',
    () {
      final longRelative = List.filled(35, 'segment').join('/');
      final resolved = resolveInsideWorkspace(root.path, longRelative);
      expect(resolved, isNotNull);
      expect(resolved!.length, greaterThan(260));
    },
    skip: !Platform.isWindows ? 'Windows paths only' : false,
  );
}

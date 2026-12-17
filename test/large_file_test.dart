import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/large_file.dart';
import 'package:antigravity_flutter/core/services/workspace.dart';

void main() {
  group('previewPrefix', () {
    test('returns short text whole', () {
      final result = previewPrefix('hello', limit: 10);
      expect(result.text, 'hello');
      expect(result.truncated, isFalse);
    });

    test('cuts a long file at the limit', () {
      final result = previewPrefix('abcdef', limit: 4);
      expect(result.text, 'abcd');
      expect(result.truncated, isTrue);
    });

    test('a non-positive limit keeps everything rather than crashing', () {
      final result = previewPrefix('abc', limit: 0);
      expect(result.text, 'abc');
      expect(result.truncated, isFalse);
    });
  });

  group('largeFileNotice', () {
    test('names the preview size and disabled saving', () {
      final notice =
          largeFileNotice('File is 3.1 MB; too large to open.\n', truncated: true);
      expect(notice, contains('File is 3.1 MB'));
      expect(notice, isNot(contains('\n')));
      expect(notice, contains('first 2.0 MB'));
      expect(notice, contains('saving is disabled'));
    });

    test('does not claim truncation when there is none', () {
      final notice = largeFileNotice('Binary-safe preview.', truncated: false);
      expect(notice, contains('read-only'));
      expect(notice, isNot(contains('first')));
    });
  });

  group('workspace open caps', () {
    late Directory root;

    setUp(() {
      root = Directory.systemTemp.createTempSync('agy-large-');
    });

    tearDown(() {
      try {
        root.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('the normal read refuses a file over 2 MiB', () async {
      File('${root.path}/big.log')
          .writeAsStringSync('A' * (kEditorOpenCap + 1));
      final read = await readWorkspaceText(root.path, 'big.log');
      expect(read.text, isNull);
      expect(read.error, contains('too large'));
    });

    test('the preview read can reach the same file within the hard cap',
        () async {
      final body = 'A' * (kEditorOpenCap + 1);
      File('${root.path}/big.log').writeAsStringSync(body);
      final read =
          await readWorkspaceText(root.path, 'big.log', maxBytes: kEditorHardCap);
      expect(read.error, isNull);
      expect(read.text, hasLength(body.length));
      final preview = previewPrefix(read.text!);
      expect(preview.truncated, isTrue);
      expect(preview.text, hasLength(kEditorPreviewChars));
    });

    test('binary detection still wins over a preview', () async {
      File('${root.path}/blob.bin').writeAsBytesSync([65, 0, 66]);
      final read =
          await readWorkspaceText(root.path, 'blob.bin', maxBytes: kEditorHardCap);
      expect(read.error, 'Binary file.');
    });
  });
}

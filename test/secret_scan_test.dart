import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/secret_scan.dart';
import 'package:antigravity_flutter/core/services/tools.dart';

void main() {
  group('SecretScan', () {
    test('finds known key shapes and names the line', () {
      const text = 'name: demo\nkey: AIzaSyD-123456789012345678901234567890123\n'
          'other: value\n';
      final scan = SecretScan.scan(text);
      expect(scan.hits, hasLength(1));
      expect(scan.hits.first.line, 2);
      expect(scan.hits.first.label, 'Google API key');
      expect(scan.masked, isNot(contains('AIzaSyD-')));
      expect(scan.masked, contains('name: demo'));
    });

    test('keeps the label and masks only the value', () {
      const text = 'API_KEY = "sk-live-abcdefghijklmnopqrstuvwxyz"\n';
      final scan = SecretScan.scan(text);
      expect(scan.masked, startsWith('API_KEY = "'));
      expect(scan.masked, contains('[REDACTED]'));
      expect(scan.masked, isNot(contains('abcdefghijklmnop')));
    });

    test('leaves placeholders, templates and short values alone', () {
      const text = 'password = "changeme"\n'
          'api_key = "\${API_KEY}"\n'
          'token: <your-token-here>\n'
          'secret = "short"\n';
      final scan = SecretScan.scan(text);
      expect(scan.hits, isEmpty);
      expect(scan.masked, text);
    });

    test('masks a PEM private-key block across lines', () {
      const text = 'before\n'
          '-----BEGIN RSA PRIVATE KEY-----\n'
          'MIIEowIBAAKCAQEA1234567890abcdefghijklmnopqrstuvwxyz\n'
          '-----END RSA PRIVATE KEY-----\n'
          'after\n';
      final scan = SecretScan.scan(text);
      expect(scan.hits, isNotEmpty);
      expect(scan.masked, isNot(contains('MIIEowIBAAKCAQEA')));
      expect(scan.masked, contains('-----END RSA PRIVATE KEY-----'));
      expect(scan.masked, contains('before'));
      expect(scan.masked, contains('after'));
    });

    test('masks an unclosed PEM block to end of file', () {
      const text = '-----BEGIN PRIVATE KEY-----\nAAAA\nBBBB\n';
      final scan = SecretScan.scan(text);
      expect(scan.masked, isNot(contains('AAAA')));
      expect(scan.masked, isNot(contains('BBBB')));
    });

    test('reports at most maxHits lines but masks them all', () {
      final text = List.generate(10, (i) => 'k$i: AKIAABCDEFGHIJKLMNOP')
          .join('\n');
      final scan = SecretScan.scan(text, maxHits: 3);
      expect(scan.hits, hasLength(3));
      expect(scan.masked, isNot(contains('AKIAABCDEFGHIJKLMNOP')));
    });
  });

  group('read_file', () {
    late Directory dir;
    late ToolRunner runner;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('agy-secret-');
      runner = ToolRunner(dir.path);
      File('${dir.path}/config.dart').writeAsStringSync(
        'const name = "demo";\n'
        'const token = "ghp_abcdefghijklmnopqrstuvwxyz0123456789";\n'
        'const port = 8080;\n',
      );
    });

    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('masks a credential found in an ordinary file and says so', () async {
      final result = await runner.run('read_file', {'path': 'config.dart'});
      expect(result.failed, isFalse);
      expect(result.output, contains('Secret scan'));
      expect(result.output, contains('GitHub token'));
      expect(result.output, isNot(contains('ghp_abcdefghijklmnop')));
      expect(result.output, contains('2: const token = "[REDACTED]"'));
      expect(result.output, contains('3: const port = 8080;'));
      // The disk is untouched: masking is a view, not a mutation.
      expect(
        File('${dir.path}/config.dart').readAsStringSync(),
        contains('ghp_abcdefghijklmnop'),
      );
    });

    test('edit_file still works on the real file around a masked line',
        () async {
      await runner.run('read_file', {'path': 'config.dart'});
      final edit = await runner.run('edit_file', {
        'path': 'config.dart',
        'old_text': 'const port = 8080;',
        'new_text': 'const port = 9090;',
      });
      expect(edit.failed, isFalse, reason: edit.output);
      expect(
        File('${dir.path}/config.dart').readAsStringSync(),
        contains('9090'),
      );
      expect(
        File('${dir.path}/config.dart').readAsStringSync(),
        contains('ghp_abcdefghijklmnop'),
      );
    });

    test('redactOutput=false leaves the raw text for trusted callers',
        () async {
      runner.redactOutput = false;
      final result = await runner.run('read_file', {'path': 'config.dart'});
      expect(result.output, contains('ghp_abcdefghijklmnop'));
    });

    test('a file without credentials is not annotated', () async {
      File('${dir.path}/plain.dart').writeAsStringSync('const a = 1;\n');
      final result = await runner.run('read_file', {'path': 'plain.dart'});
      expect(result.output, isNot(contains('Secret scan')));
      expect(result.output, contains('1: const a = 1;'));
    });
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/redact.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/services/support_bundle.dart';

/// A support bundle is only useful if it can be attached to a public issue.
/// These tests open the generated zip and assert what is inside it, rather than
/// trusting the allowlist.
void main() {
  late Directory dir;
  late Storage storage;
  late Redactor redactor;

  const secret = 'sk-abcdefghijklmnopqrstuvwx';

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-support-');
    storage = Storage(directory: dir, enforcePermissions: false);
    redactor = Redactor()..register(secret);
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  void seed(String name, Map<String, dynamic> data) {
    File('${dir.path}/$name').writeAsStringSync(jsonEncode(data));
  }

  Future<Map<String, String>> unzip(String path) async {
    final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
    final files = <String, String>{};
    for (final file in archive.files) {
      if (!file.isFile) continue;
      files[file.name] = utf8.decode(file.content as List<int>);
    }
    return files;
  }

  test('the zip carries diagnostics and excludes private files', () async {
    Directory('${dir.path}/.antigravity/tool-output').createSync(
      recursive: true,
    );
    File('${dir.path}/.antigravity/tool-output/run.log')
        .writeAsStringSync('curl -H "Authorization: Bearer $secret"');
    seed('settings.json', {
      'openaiApiKey': secret,
      'workspacePath': '${dir.path}/project',
      'theme': 'dark',
    });
    seed('runs.json', {'runs': []});
    seed('conversations.json', {
      'conversations': [
        {'title': 'private chat', 'messages': []},
      ],
    });
    seed('secrets.json', {'openai': secret});
    seed('mcp_oauth.json', {'token': secret});

    final result = await SupportBundle.write(
      storage: storage,
      redactor: redactor,
      appVersion: '9.9.9',
      destination: '${dir.path}/out',
      now: DateTime.utc(2026, 12, 17, 12),
      extra: {'model': 'test'},
    );

    expect(File(result.path).existsSync(), isTrue);
    expect(result.bytes, greaterThan(0));

    final files = await unzip(result.path);
    expect(files.keys, contains('manifest.json'));
    expect(files.keys, contains('settings.json'));
    expect(files.keys, contains('runs.json'));
    expect(files.keys, contains('environment.txt'));
    expect(files.keys, contains('tool-output/run.log'));

    // Private material is not in the archive under any name.
    expect(files.keys, isNot(contains('conversations.json')));
    expect(files.keys, isNot(contains('secrets.json')));
    expect(files.keys, isNot(contains('mcp_oauth.json')));

    final all = files.values.join('\n');
    expect(all, isNot(contains(secret)));
    expect(all, isNot(contains('private chat')));
    // The home directory is rewritten so a public bundle does not leak it.
    final home = Platform.environment['HOME'] ?? '';
    if (home.length >= 4) {
      expect(all, isNot(contains(home)));
    }

    final manifest = jsonDecode(files['manifest.json']!) as Map;
    expect(manifest['version'], '9.9.9');
    expect(manifest['model'], 'test');
    expect(manifest['excluded'], contains('conversations.json'));
    expect(manifest['excluded'], contains('secrets.json'));
  });

  test('a redaction is counted and applied to settings', () async {
    seed('settings.json', {'token': secret});
    final result = await SupportBundle.write(
      storage: storage,
      redactor: redactor,
      appVersion: '1.0.0',
      destination: '${dir.path}/out',
    );
    expect(result.redactions, greaterThan(0));
    final files = await unzip(result.path);
    expect(files['settings.json'], contains(Redactor.replacement));
    expect(files['settings.json'], isNot(contains(secret)));
  });

  test('an oversized journal is replaced with a marker, not silently cut',
      () async {
    final big = '{"runs":"${'x' * (SupportBundle.maxFileBytes + 1)}"}';
    File('${dir.path}/runs.json').writeAsStringSync(big);
    final result = await SupportBundle.write(
      storage: storage,
      redactor: redactor,
      appVersion: '1.0.0',
      destination: '${dir.path}/out',
    );
    final files = await unzip(result.path);
    expect(files['runs.json'], contains('omitted'));
  });

  test('the encoder refuses a non-allowlisted file', () {
    // Guards against a future caller passing conversations.json directly.
    expect(
      () => SupportBundle.included.add('conversations.json'),
      throwsUnsupportedError,
    );
  });
}

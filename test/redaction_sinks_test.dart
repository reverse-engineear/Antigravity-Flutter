import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/redact.dart';
import 'package:antigravity_flutter/core/services/run_store.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/services/tools.dart';

/// Redaction is only as good as its weakest sink. Each test here feeds a real
/// credential shape into a different persistence or display path and reads the
/// stored bytes back, rather than trusting the call site.
void main() {
  const secret = 'sk-abcdefghijklmnopqrstuvwx';
  final redactor = Redactor();

  group('run journal', () {
    late Directory dir;
    late Storage storage;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('agy-redact-');
      storage = Storage(directory: dir, enforcePermissions: false);
    });

    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('tool arguments and output are scrubbed on disk', () async {
      final store = RunStore(storage, redactor: redactor);
      await store.load();
      final run = store.begin(
        conversationId: 'c',
        workspace: '',
        modelLabel: 'm',
        lastUserText: 'use $secret',
        messageIndex: 0,
      );
      store.noteToolStart(
        run,
        'call_1',
        'run_command',
        const {'CommandLine': 'curl -H "Authorization: Bearer $secret"'},
      );
      store.noteToolEnd(
        run,
        'call_1',
        status: 'done',
        output: 'server echoed $secret',
      );
      await store.finish(run, status: 'done');

      final raw = File('${dir.path}/runs.json').readAsStringSync();
      expect(raw, isNot(contains(secret)));
      expect(raw, contains(Redactor.replacement));
    });
  });

  group('tool runner', () {
    late Directory dir;
    late ToolRunner runner;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('agy-redact-tool-');
      runner = ToolRunner(
        dir.path,
        sandboxMode: SandboxMode.off,
        redactor: redactor,
      );
    });

    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('command output is redacted before it reaches a card', () async {
      final result = await runner.run(
        'run_command',
        const {'CommandLine': 'echo "token $secret"'},
      );
      expect(result.output, isNot(contains(secret)));
      expect(result.output, contains(Redactor.replacement));
    });

    test('sensitive files are masked on read', () async {
      File('${dir.path}/.env').writeAsStringSync('API_KEY=$secret\nOTHER=1');
      final result = await runner.run('read_file', const {'path': '.env'});
      expect(result.output, isNot(contains(secret)));
      expect(result.output, contains('OTHER=1'));
    });

    test('ordinary source files are scanned before context injection',
        () async {
      File('${dir.path}/main.dart').writeAsStringSync(
        "const key = 'sk-abcdefghijklmnopqrstuvwx';\n",
      );
      final result = await runner.run('read_file', const {'path': 'main.dart'});
      // SEC-04: a token pasted under a harmless file name is masked before the
      // model sees it. The view is partial; the bytes on disk are untouched so
      // edit_file still works around the masked line.
      expect(result.output, isNot(contains(secret)));
      expect(result.output, contains('Secret scan'));
      expect(
        File('${dir.path}/main.dart').readAsStringSync(),
        contains(secret),
      );
    });

    test('the read scan can be turned off only explicitly', () async {
      runner.scanSecrets = false;
      File('${dir.path}/main.dart').writeAsStringSync(
        "const key = 'sk-abcdefghijklmnopqrstuvwx';\n",
      );
      final result = await runner.run('read_file', const {'path': 'main.dart'});
      expect(result.output, contains(secret));
    });

    test('redaction can be turned off only explicitly', () async {
      runner.redactOutput = false;
      final result = await runner.run(
        'run_command',
        const {'CommandLine': 'echo "$secret"'},
      );
      expect(result.output, contains(secret));
    });
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/tools.dart';

/// A malformed tool call is a policy event, not a crash: it must be refused
/// before approval and before execution, with an instruction the model can act
/// on.
void main() {
  clipTests();

  group('validateToolArgs', () {
    test('accepts a complete run_command call', () {
      expect(
        validateToolArgs(
          kToolSpecs,
          'run_command',
          const {'CommandLine': 'ls -la'},
        ),
        isNull,
      );
    });

    test('rejects a missing required argument', () {
      final error = validateToolArgs(kToolSpecs, 'run_command', const {});
      expect(error, contains('CommandLine'));
      expect(error, contains('Re-issue'));
    });

    test('rejects an empty command', () {
      expect(
        validateToolArgs(kToolSpecs, 'run_command', const {'CommandLine': '  '}),
        isNotNull,
      );
    });

    test('recognizes the raw fallback from a failed JSON parse', () {
      final error = validateToolArgs(
        kToolSpecs,
        'run_command',
        const {'raw': '{"CommandLine": "ls"'},
      );
      expect(error, contains('could not be parsed'));
      expect(error, contains('CommandLine'));
    });

    test('allows an empty file body', () {
      expect(
        validateToolArgs(kToolSpecs, 'write_file', const {'path': 'a', 'content': ''}),
        isNull,
      );
    });

    test('rejects edit_file without old_text', () {
      expect(
        validateToolArgs(
          kToolSpecs,
          'edit_file',
          const {'path': 'a', 'new_text': 'b'},
        ),
        contains('old_text'),
      );
    });

    test('unknown tools are not judged here', () {
      expect(validateToolArgs(kToolSpecs, 'mcp__svc__tool', const {}), isNull);
    });
  });

  group('ToolRunner refuses malformed calls', () {
    late Directory dir;
    late ToolRunner runner;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('agy-args-');
      runner = ToolRunner(dir.path, sandboxMode: SandboxMode.off);
    });

    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('run_command without CommandLine fails fast', () async {
      final result = await runner.run('run_command', const {});
      expect(result.failed, isTrue);
      expect(result.output, contains('CommandLine'));
    });

    test('write_file without content fails fast', () async {
      final result = await runner.run('write_file', const {'path': 'a.txt'});
      expect(result.failed, isTrue);
      expect(result.output, contains('content'));
      expect(File('${dir.path}/a.txt').existsSync(), isFalse);
    });

    test('write_file with empty content creates an empty file', () async {
      final result = await runner.run(
        'write_file',
        const {'path': 'empty.txt', 'content': ''},
      );
      expect(result.failed, isFalse);
      expect(File('${dir.path}/empty.txt').readAsStringSync(), isEmpty);
    });

    test('run_command with CommandLine still runs', () async {
      final result = await runner.run(
        'run_command',
        const {'CommandLine': 'echo ok'},
      );
      expect(result.exitCode, 0);
      expect(result.output, contains('ok'));
    });
  });
}

void clipTests() {
  group('clipToolOutput', () {
    test('returns short output unchanged', () {
      final result = clipToolOutput('short');
      expect(result.clipped, isFalse);
      expect(result.text, 'short');
      expect(result.omitted, 0);
    });

    test('keeps head and tail and counts the omitted middle', () {
      final output = 'A' * 10000 + 'B' * 10000 + 'C' * 10000;
      final result = clipToolOutput(output, budget: 24000);
      expect(result.clipped, isTrue);
      expect(result.omitted, 14000);
      expect(result.text, startsWith('AAAA'));
      expect(result.text, endsWith('CCCC'));
      expect(result.text, contains("14000 characters omitted"));
      expect(result.text.length, lessThan(output.length));
    });

    test('exactly at the budget is not clipped', () {
      final output = 'x' * 24000;
      expect(clipToolOutput(output).clipped, isFalse);
    });
  });
}

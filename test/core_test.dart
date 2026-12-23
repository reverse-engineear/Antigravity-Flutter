import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/tools.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ModelInfo URL parsing', () {
    test('accepts the gemini-api scheme', () {
      expect(
        ModelInfo.modelIdFromUrl('gemini-api:/models/gemini-2.5-pro'),
        'gemini-2.5-pro',
      );
      expect(
        ModelInfo.modelIdFromUrl('  gemini-api://models/gemini-x  '),
        'gemini-x',
      );
    });

    test('accepts a bare model id', () {
      expect(
        ModelInfo.modelIdFromUrl('gemini-3-pro-preview'),
        'gemini-3-pro-preview',
      );
    });

    test('rejects other schemes and empty input', () {
      expect(ModelInfo.modelIdFromUrl('https://example.com/model'), isNull);
      expect(ModelInfo.modelIdFromUrl(''), isNull);
    });
  });

  group('Conversation serialization', () {
    test('round-trips messages, tool calls and statuses', () {
      final conversation = Conversation(
        id: 'c1',
        title: 'Fix the build',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 2),
        workspace: '/work',
        modelLabel: 'Gemini 3 Pro',
        messages: [
          ChatMessage(id: 'm1', role: ChatRole.user, text: 'hello'),
          ChatMessage(
            id: 'm2',
            role: ChatRole.assistant,
            text: 'running',
            toolCalls: [
              ToolCallRecord(
                id: 't1',
                name: 'run_command',
                args: {'CommandLine': 'ls'},
                status: ToolStatus.done,
                output: 'a.txt',
                exitCode: 0,
              ),
            ],
          ),
        ],
      );

      final restored = Conversation.fromJson(
        jsonDecode(jsonEncode(conversation.toJson())) as Map<String, dynamic>,
      );

      expect(restored.title, 'Fix the build');
      expect(restored.messages.length, 2);
      expect(restored.messages[1].toolCalls.single.name, 'run_command');
      expect(restored.messages[1].toolCalls.single.status, ToolStatus.done);
      expect(restored.messages[1].toolCalls.single.exitCode, 0);
    });
  });

  group('ToolRunner', () {
    late Directory temp;
    late ToolRunner runner;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('agy_tools_');
      runner = ToolRunner(temp.path);
    });

    tearDown(() async {
      await temp.delete(recursive: true);
    });

    test('write, read, edit and diff', () async {
      final write = await runner.run('write_file', {
        'path': 'lib/a.txt',
        'content': 'one\ntwo\n',
      });
      expect(write.failed, isFalse);
      expect(write.diff, contains('+ one'));

      final read = await runner.run('read_file', {'path': 'lib/a.txt'});
      expect(read.output, contains('1: one'));

      final edit = await runner.run('edit_file', {
        'path': 'lib/a.txt',
        'old_text': 'two',
        'new_text': 'three',
      });
      expect(edit.failed, isFalse);
      expect(edit.diff, contains('- two'));
      expect(edit.diff, contains('+ three'));

      final content = await File('${temp.path}/lib/a.txt').readAsString();
      expect(content, contains('three'));
    });

    test('absolute paths inside the workspace are accepted', () async {
      // The model often echoes the workspace root it was given, e.g. as Cwd.
      final write = await runner.run('write_file', {
        'path': '${temp.path}/note.txt',
        'content': 'abs',
      });
      expect(write.failed, isFalse, reason: write.output);
      expect(File('${temp.path}/note.txt').existsSync(), isTrue);

      final read = await runner.run('read_file', {
        'path': '${temp.path}/note.txt',
      });
      expect(read.failed, isFalse, reason: read.output);
      expect(read.output, contains('1: abs'));

      final run = await runner.run('run_command', {
        'CommandLine': Platform.isWindows ? 'cd' : 'pwd',
        'Cwd': temp.path,
      });
      expect(run.failed, isFalse, reason: run.output);
      expect(
        run.output.trim().toLowerCase(),
        temp.path.toLowerCase(),
      ); // Windows paths are case-insensitive and may differ in case.
    });

    test('paths outside the workspace are still rejected', () async {
      final write = await runner.run('write_file', {
        'path': '${temp.path}/../escape.txt',
        'content': 'x',
      });
      expect(write.failed, isTrue);
      expect(write.output, contains('escapes the workspace'));
    });

    test('edit_file fails when the snippet is absent', () async {
      await runner.run('write_file', {'path': 'a.txt', 'content': 'hello'});
      final result = await runner.run('edit_file', {
        'path': 'a.txt',
        'old_text': 'missing',
        'new_text': 'x',
      });
      expect(result.failed, isTrue);
    });

    test('rejects paths outside the workspace', () async {
      final result = await runner.run('read_file', {
        'path': '../../etc/passwd',
      });
      expect(result.failed, isTrue);
      expect(result.output, contains('escapes the workspace'));
    });

    test('list_dir and grep', () async {
      await runner.run('write_file', {
        'path': 'src/app.dart',
        'content': 'void main() {}',
      });
      await runner.run('write_file', {
        'path': 'src/util.dart',
        'content': '// helper',
      });
      final listing = await runner.run('list_dir', {'path': 'src'});
      expect(listing.output, contains('app.dart'));

      final grep = await runner.run('grep', {
        'pattern': 'helper',
        'path': 'src',
      });
      expect(grep.output, contains('util.dart'));
    });

    test('run_command returns exit code and output', () async {
      final cmd = Platform.isWindows
          ? 'echo hello && exit /b 3'
          : 'printf hello && exit 3';
      final result = await runner.run('run_command', {'CommandLine': cmd});
      expect(result.exitCode, 3);
      expect(result.output, contains('hello'));
    });
  });

  test('flattenToolCalls keeps results in the transcript', () {
    final message = ChatMessage(
      id: 'm',
      role: ChatRole.assistant,
      text: 'working',
      toolCalls: [
        ToolCallRecord(
          id: 't',
          name: 'read_file',
          args: {'path': 'a.txt'},
          output: 'contents',
        ),
      ],
    );
    final flat = flattenToolCalls(message);
    expect(flat, contains('[tool call] read_file'));
    expect(flat, contains('[tool result] contents'));
  });
}

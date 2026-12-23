import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/self_check.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

class _ScriptedClient implements LlmClient {
  final List<List<LlmEvent>> turns;
  int calls = 0;

  _ScriptedClient(this.turns);

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    final index = calls < turns.length ? calls : turns.length - 1;
    calls++;
    for (final event in turns[index]) {
      yield event;
    }
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => const [];
}

void main() {
  group('detectSelfCheck', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('agy-check-');
    });

    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('prefers the Flutter manifest', () {
      File('${dir.path}/pubspec.yaml').writeAsStringSync('name: demo\n');
      File(
        '${dir.path}/package.json',
      ).writeAsStringSync('{"scripts":{"test":"jest"}}');
      final check = detectSelfCheck(dir.path);
      expect(check?.command, 'flutter test');
    });

    test('uses npm only when a test script exists', () {
      File('${dir.path}/package.json').writeAsStringSync('{"scripts":{}}');
      expect(detectSelfCheck(dir.path), isNull);
      File(
        '${dir.path}/package.json',
      ).writeAsStringSync('{"scripts":{"test":"vitest run"}}');
      expect(detectSelfCheck(dir.path)?.command, 'npm test --silent');
    });

    test('detects Cargo, Go, pytest and the Makefile test target', () {
      File('${dir.path}/Cargo.toml').writeAsStringSync('[package]\n');
      expect(detectSelfCheck(dir.path)?.command, 'cargo test --quiet');
      File('${dir.path}/Cargo.toml').deleteSync();

      File('${dir.path}/go.mod').writeAsStringSync('module x\n');
      expect(detectSelfCheck(dir.path)?.command, 'go test ./...');
      File('${dir.path}/go.mod').deleteSync();

      File('${dir.path}/pyproject.toml').writeAsStringSync('[project]\n');
      expect(detectSelfCheck(dir.path)?.label, 'pytest');
      File('${dir.path}/pyproject.toml').deleteSync();

      File('${dir.path}/Makefile').writeAsStringSync('all:\n\techo hi\n');
      expect(detectSelfCheck(dir.path), isNull);
      File(
        '${dir.path}/Makefile',
      ).writeAsStringSync('test:\n\t@echo tests pass\n');
      expect(detectSelfCheck(dir.path)?.command, 'make test');
    });

    test('an empty directory declares no check', () {
      expect(detectSelfCheck(dir.path), isNull);
    });
  });

  test(
    'the agent runs the project check after an edit',
    timeout: const Timeout(Duration(seconds: 90)),
    () async {
      final dir = Directory.systemTemp.createTempSync('agy-check-loop-');
      final storage = Storage(directory: dir, enforcePermissions: false);
      final scripted = _ScriptedClient([
        [
          const LlmToolCall('call_1', 'write_file', {
            'path': 'note.txt',
            'content': 'hello\n',
          }),
          const LlmDone('tool_calls'),
        ],
        [const LlmText('Done.'), const LlmDone('stop')],
      ]);
      final state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
        clientOverride: () => scripted,
      );
      addTearDown(() {
        state.dispose();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      await state.init();
      // `make` is not part of a stock Windows install; use npm there so the
      // self-check hook still runs a real project command.
      var hasMake = false;
      try {
        hasMake = (await Process.run('make', ['--version'])).exitCode == 0;
      } catch (_) {}
      final String expectedCheck;
      if (hasMake) {
        File(
          '${dir.path}/Makefile',
        ).writeAsStringSync('test:\n\t@echo tests pass\n');
        expectedCheck = 'make test';
      } else {
        File('${dir.path}/package.json').writeAsStringSync(
          jsonEncode({
            'scripts': {'test': 'node -e "console.log(\'tests pass\')"'},
          }),
        );
        expectedCheck = 'npm tests';
      }
      state.updateWorkspace(dir.path);
      state.settings
        ..autoApproveTools = true
        ..requireApprovalForDangerous = true
        ..resumeInterruptedRuns = false
        ..selfCheckOnFinish = true;
      state.sandboxMode = SandboxMode.off;

      await state.send('write a note');

      final texts = state.current!.messages
          .map((message) => message.text)
          .join('\n');
      expect(texts, contains('[Self-check] $expectedCheck passed'));
      expect(texts, contains('tests pass'));
      expect(state.runStatus, isNot('Self-check failed'));
    },
  );
}

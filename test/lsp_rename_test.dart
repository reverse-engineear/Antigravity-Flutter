import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/lsp.dart';
import 'package:antigravity_flutter/core/services/policy.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

String get _dartExecutable {
  if (Platform.executable.endsWith('dart') ||
      Platform.executable.endsWith('dart.exe')) {
    return Platform.executable;
  }
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null && flutterRoot.isNotEmpty) {
    final bundled = File(
      '$flutterRoot/bin/cache/dart-sdk/bin/dart'
      '${Platform.isWindows ? '.exe' : ''}',
    );
    if (bundled.existsSync()) return bundled.path;
  }
  final dir = Directory(Platform.resolvedExecutable).parent;
  final cacheDart = File(
    '${dir.path}${Platform.pathSeparator}cache${Platform.pathSeparator}'
    'dart-sdk${Platform.pathSeparator}bin${Platform.pathSeparator}'
    'dart${Platform.isWindows ? '.exe' : ''}',
  );
  if (cacheDart.existsSync()) return cacheDart.path;
  return Platform.isWindows ? 'dart.bat' : 'dart';
}

class ScriptedClient implements LlmClient {
  final List<List<LlmEvent>> turns;
  int calls = 0;

  ScriptedClient(this.turns);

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
  test('lsp_rename is mutating and blocks in plan mode', () {
    expect(isMutatingTool('lsp_rename'), isTrue);
    expect(planModeBlocks('lsp_rename'), isTrue);
  });

  test(
    'lsp_rename previews without writing, then applies with a checkpoint',
    () async {
      final dir = Directory.systemTemp.createTempSync('agy-rename-');
      File('${dir.path}/a.dart').writeAsStringSync('xxxxxAlpha y\n');
      File('${dir.path}/b.dart').writeAsStringSync('xxxxxAlpha y\n');
      File('${dir.path}/settings.json').writeAsStringSync(
        jsonEncode({
          'workspacePath': dir.path,
          'automaticUpdates': false,
          'onboardingComplete': true,
        }),
      );
      final storage = Storage(directory: dir, enforcePermissions: false);
      final scripted = ScriptedClient([
        [
          const LlmToolCall('r1', 'lsp_rename', {
            'path': 'a.dart',
            'line': 1,
            'column': 7,
            'new_name': 'Beta',
            'apply': false,
          }),
          const LlmDone('tool_calls'),
        ],
        [const LlmText('Preview ready.'), const LlmDone('stop')],
        [
          const LlmToolCall('r2', 'lsp_rename', {
            'path': 'a.dart',
            'line': 1,
            'column': 7,
            'new_name': 'Beta',
            'apply': true,
          }),
          const LlmDone('tool_calls'),
        ],
        [const LlmText('Renamed.'), const LlmDone('stop')],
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
      state.settings
        ..autoApproveTools = true
        ..requireApprovalForDangerous = false
        ..resumeInterruptedRuns = false
        ..selfCheckOnFinish = false
        ..checkpointsEnabled = true;
      state.sandboxMode = SandboxMode.off;
      state.lsp = LspManager(
        servers: [
          LspServerConfig(
            name: 'fake-dart',
            command: _dartExecutable,
            args: [
              '${Directory.current.path}/test/fixtures/fake_lsp_server.dart',
            ],
            extensions: const ['.dart'],
            languageIds: const {'.dart': 'dart'},
          ),
        ],
      )..workspace = dir.path;

      await state.send('preview rename');
      final previewMessage = state.current!.messages
          .where((m) => m.role == ChatRole.tool)
          .last
          .text;
      expect(previewMessage, contains('Rename preview for "Beta"'));
      expect(previewMessage, contains('- xxxxxAlpha y'));
      expect(previewMessage, contains('+ xxxxxBetaa y'));
      expect(File('${dir.path}/a.dart').readAsStringSync(), 'xxxxxAlpha y\n');
      expect(File('${dir.path}/b.dart').readAsStringSync(), 'xxxxxAlpha y\n');
      expect(state.current!.checkpoints, isNotEmpty);

      await state.send('apply rename');
      final appliedMessage = state.current!.messages
          .where((m) => m.role == ChatRole.tool)
          .last
          .text;
      expect(appliedMessage, contains('Renamed to "Beta" in 2 files'));
      expect(File('${dir.path}/a.dart').readAsStringSync(), 'xxxxxBetaa y\n');
      expect(
        File('${dir.path}/b.dart').readAsStringSync(),
        'xxxxxAlpha y\nBeta',
      );
      final call = state.current!.messages
          .expand((m) => m.toolCalls)
          .lastWhere((c) => c.id == 'r2');
      expect(call.status, ToolStatus.done);
    },
  );
}

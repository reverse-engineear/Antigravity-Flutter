import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/embeddings.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/services/workspace_fs.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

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

List<double> _vector(String text) {
  final lower = text.toLowerCase();
  if (lower.contains('banana') || lower.contains('fruit')) return [1.0, 0.0];
  if (lower.contains('engine') || lower.contains('car')) return [0.0, 1.0];
  return [0.5, 0.5];
}

Future<void> _waitFor(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) throw StateError('timeout');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  test('settings default semantic index off and round-trip', () {
    expect(AppSettings().semanticIndexEnabled, isFalse);
    expect(AppSettings().embeddingModel, isEmpty);
    final copy = AppSettings.fromJson(
      AppSettings(semanticIndexEnabled: true, embeddingModel: 'emb').toJson(),
    );
    expect(copy.semanticIndexEnabled, isTrue);
    expect(copy.embeddingModel, 'emb');
    expect(AppSettings.fromJson(const {}).semanticIndexEnabled, isFalse);
  });

  test('index refresh is incremental and drops removed files', () async {
    final dir = Directory.systemTemp.createTempSync('agy-emb-unit-');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    File('${dir.path}/a.md').writeAsStringSync('banana bread recipe\n');
    File('${dir.path}/b.md').writeAsStringSync('engine repair manual\n');
    final fs = LocalWorkspaceFs(dir.path);
    final index = EmbeddingIndex();
    var embeddedInputs = <String>[];
    Future<List<List<double>>> embed(List<String> inputs) async {
      embeddedInputs = [...embeddedInputs, ...inputs];
      return inputs.map(_vector).toList();
    }

    final first = await index.refresh(fs: fs, embed: embed, model: 'm');
    expect(first.files, 2);
    expect(first.embeddedChunks, 2);
    expect(first.reusedChunks, 0);

    embeddedInputs = [];
    final second = await index.refresh(fs: fs, embed: embed, model: 'm');
    expect(second.embeddedChunks, 0);
    expect(second.reusedChunks, 2);
    expect(embeddedInputs, isEmpty);

    File('${dir.path}/a.md').writeAsStringSync('fruit salad with banana\n');
    embeddedInputs = [];
    final third = await index.refresh(fs: fs, embed: embed, model: 'm');
    expect(third.embeddedChunks, 1);
    expect(third.reusedChunks, 1);
    expect(embeddedInputs.single, contains('fruit salad'));

    File('${dir.path}/b.md').deleteSync();
    final fourth = await index.refresh(fs: fs, embed: embed, model: 'm');
    expect(fourth.files, 1);
    expect(fourth.removedFiles, 1);
    expect(index.files.keys, ['a.md']);
  });

  test(
    'semantic_search is off by default, then embeds and ranks over HTTP',
    () async {
      final workspace = Directory.systemTemp.createTempSync('agy-emb-ws-');
      final data = Directory.systemTemp.createTempSync('agy-emb-data-');
      File(
        '${workspace.path}/fruits.md',
      ).writeAsStringSync('# Fruit notes\nbanana split recipe\n');
      File(
        '${workspace.path}/cars.md',
      ).writeAsStringSync('# Car notes\nengine repair manual\n');
      Directory('${workspace.path}/.git').createSync();
      File('${workspace.path}/.git/notes.md').writeAsStringSync('banana git\n');

      var requests = 0;
      final requestInputs = <List<String>>[];
      final modelsRequested = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        requests++;
        final body =
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>;
        modelsRequested.add('${body['model']}');
        final inputs = [
          for (final item in (body['input'] as List? ?? const [])) '$item',
        ];
        requestInputs.add(inputs);
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          jsonEncode({
            'data': [
              for (var i = 0; i < inputs.length; i++)
                {'index': i, 'embedding': _vector(inputs[i])},
            ],
          }),
        );
        await request.response.close();
      });

      File('${data.path}/settings.json').writeAsStringSync(
        jsonEncode({
          'workspacePath': workspace.path,
          'automaticUpdates': false,
          'onboardingComplete': true,
        }),
      );
      final storage = Storage(directory: data, enforcePermissions: false);
      final scripted = ScriptedClient([
        [
          const LlmToolCall('s0', 'semantic_search', {'query': 'banana'}),
          const LlmDone('tool_calls'),
        ],
        [const LlmText('Disabled.'), const LlmDone('stop')],
        [
          const LlmToolCall('s1', 'semantic_search', {'query': 'banana'}),
          const LlmDone('tool_calls'),
        ],
        [const LlmText('Found fruit.'), const LlmDone('stop')],
        [
          const LlmToolCall('s2', 'semantic_search', {'query': 'engine'}),
          const LlmDone('tool_calls'),
        ],
        [const LlmText('Found cars.'), const LlmDone('stop')],
      ]);
      final state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
        clientOverride: () => scripted,
      );
      addTearDown(() {
        state.dispose();
        try {
          workspace.deleteSync(recursive: true);
          data.deleteSync(recursive: true);
        } catch (_) {}
      });
      await state.init();
      state.settings
        ..openaiBaseUrl = 'http://127.0.0.1:${server.port}/v1'
        ..openaiApiKey = 'sk-test'
        ..embeddingModel = 'emb-test'
        ..autoApproveTools = true
        ..requireApprovalForDangerous = false
        ..resumeInterruptedRuns = false
        ..selfCheckOnFinish = false;
      state.sandboxMode = SandboxMode.off;

      await state.send('disabled try');
      final disabled = state.current!.messages
          .where((m) => m.role == ChatRole.tool)
          .last
          .text;
      expect(disabled, contains('off (private by default)'));
      expect(requests, 0);
      expect(
        File('${workspace.path}/.antigravity/embeddings.json').existsSync(),
        isFalse,
      );

      state.setSemanticIndexEnabled(true);
      await state.send('search fruit');
      final fruit = state.current!.messages
          .where((m) => m.role == ChatRole.tool)
          .last
          .text;
      expect(fruit, contains('fruits.md'));
      expect(fruit, isNot(contains('cars.md')));
      expect(
        File('${workspace.path}/.antigravity/embeddings.json').existsSync(),
        isTrue,
      );
      final indexJson =
          jsonDecode(
                File(
                  '${workspace.path}/.antigravity/embeddings.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>;
      expect(
        (indexJson['files'] as Map).keys,
        isNot(contains('.git/notes.md')),
      );
      expect(requests, greaterThanOrEqualTo(1));
      expect(modelsRequested.first, 'emb-test');
      expect(
      requestInputs.expand((i) => i).join('\n'),
      contains('banana split recipe'),
    );

      final beforeSecondSearch = requests;
      await state.send('search cars');
      final cars = state.current!.messages
          .where((m) => m.role == ChatRole.tool)
          .last
          .text;
      expect(cars, contains('cars.md'));
      expect(cars, isNot(contains('fruits.md')));
      expect(cars, contains('0 embedded now'));
      expect(cars, contains('2 reused'));
      expect(
        requests,
        beforeSecondSearch + 1,
        reason: 'unchanged files must not be re-embedded',
      );
    },
  );
}

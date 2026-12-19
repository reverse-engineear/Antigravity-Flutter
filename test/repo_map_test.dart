import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/policy.dart';
import 'package:antigravity_flutter/core/services/repo_map.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/services/workspace_fs.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

class PromptClient implements LlmClient {
  final List<List<LlmEvent>> turns;
  final List<String> systemPrompts = [];
  int calls = 0;

  PromptClient(this.turns);

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    systemPrompts.add(systemPrompt);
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
  test('extracts top-level symbols for common languages', () {
    expect(
      RepoMap.extractSymbols(
        'lib/a.dart',
        'abstract class Alpha {}\nFuture<int> beta(int x) async {\n  return x;\n}\nenum Gamma { a, b }\n',
      ).map((s) => '${s.kind}:${s.name}@${s.line}'),
      containsAll(['class:Alpha@1', 'function:beta@2', 'enum:Gamma@5']),
    );
    expect(
      RepoMap.extractSymbols(
        'src/app.py',
        'class Widget:\n    pass\ndef render(x):\n    return x\n',
      ).map((s) => '${s.kind}:${s.name}'),
      ['class:Widget', 'function:render'],
    );
    expect(
      RepoMap.extractSymbols(
        'src/app.ts',
        'export interface Shape {}\nexport function draw(s: Shape) {}\nconst helper = (x: number) => x;\n',
      ).map((s) => '${s.kind}:${s.name}'),
      containsAll(['interface:Shape', 'function:draw', 'function:helper']),
    );
    expect(
      RepoMap.extractSymbols(
        'cmd/main.go',
        'package main\nfunc main() {}\ntype Server struct{}\n',
      ).map((s) => '${s.kind}:${s.name}'),
      ['function:main', 'type:Server'],
    );
    expect(
      RepoMap.extractSymbols(
        'src/lib.rs',
        'pub struct Config {}\npub async fn load() {}\ntrait Store {}\n',
      ).map((s) => '${s.kind}:${s.name}'),
      ['struct:Config', 'function:load', 'trait:Store'],
    );
  });

  test(
    'refresh is incremental, skips build/vendor dirs and persists',
    () async {
      final dir = Directory.systemTemp.createTempSync('agy-repomap-');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      File('${dir.path}/alpha.dart').writeAsStringSync(
        'class Alpha {}\nString beta() {\n  return "x";\n}\n',
      );
      File(
        '${dir.path}/beta.py',
      ).writeAsStringSync('def gamma():\n    return 1\n');
      Directory('${dir.path}/build').createSync();
      File(
        '${dir.path}/build/gen.dart',
      ).writeAsStringSync('class Ignored {}\n');
      Directory('${dir.path}/.git').createSync();
      File('${dir.path}/.git/hooks.dart').writeAsStringSync('class Nope {}\n');
      final fs = LocalWorkspaceFs(dir.path);
      final map = RepoMap();

      final first = await map.refresh(fs: fs);
      expect(first.files, 2);
      expect(first.parsedFiles, 2);
      expect(first.reusedFiles, 0);
      expect(first.symbols, greaterThanOrEqualTo(3));
      expect(map.files.keys, isNot(contains('build/gen.dart')));
      expect(map.files.keys, isNot(contains('.git/hooks.dart')));
      await map.save(fs);
      expect(
        File('${dir.path}/.antigravity/repo_map.json').existsSync(),
        isTrue,
      );

      final second = await map.refresh(fs: fs);
      expect(second.parsedFiles, 0);
      expect(second.reusedFiles, 2);

      File('${dir.path}/alpha.dart').writeAsStringSync(
        'class AlphaRenamed {}\nString beta() { return "x"; }\n',
      );
      final third = await map.refresh(fs: fs);
      expect(third.parsedFiles, 1);
      expect(third.reusedFiles, 1);
      expect(map.files['alpha.dart']!.symbols.first.name, 'AlphaRenamed');

      File('${dir.path}/beta.py').deleteSync();
      final fourth = await map.refresh(fs: fs);
      expect(fourth.removedFiles, 1);
      expect(map.files.keys, ['alpha.dart']);

      final reloaded = RepoMap()..loadJson(map.toJson());
      expect(reloaded.symbolCount, map.symbolCount);
    },
  );

  test('ranking prefers exact symbol names over paths and builds context', () {
    final map = RepoMap()
      ..loadJson({
        'files': {
          'lib/auth_service.dart': {
            'hash': 'a',
            'symbols': [
              {'name': 'AuthService', 'kind': 'class', 'line': 3},
              {'name': 'login', 'kind': 'function', 'line': 20},
            ],
          },
          'lib/billing.dart': {
            'hash': 'b',
            'symbols': [
              {'name': 'Invoice', 'kind': 'class', 'line': 1},
              {'name': 'login', 'kind': 'function', 'line': 40},
            ],
          },
        },
      });
    final matches = map.rank('AuthService');
    expect(matches, isNotEmpty);
    expect(matches.first.symbol.name, 'AuthService');
    expect(matches.first.path, 'lib/auth_service.dart');

    final login = map.rank('login');
    expect(login.map((m) => m.symbol.name), everyElement('login'));
    expect(map.contextFor('AuthService'), contains('auth_service.dart'));
    expect(map.contextFor('AuthService'), contains('AuthService@3'));
    expect(map.contextFor('nonexistentword'), isEmpty);
    expect(map.overview(), contains('billing.dart'));
  });

  test('repo_map tool and ranked context operate through AppState', () async {
    final workspace = Directory.systemTemp.createTempSync('agy-rm-ws-');
    final data = Directory.systemTemp.createTempSync('agy-rm-data-');
    File(
      '${workspace.path}/payments.dart',
    ).writeAsStringSync('class PaymentGateway {\n  void charge() {}\n}\n');
    File(
      '${workspace.path}/ui.py',
    ).writeAsStringSync('class Widget:\n    pass\ndef render():\n    pass\n');
    File('${data.path}/settings.json').writeAsStringSync(
      jsonEncode({
        'workspacePath': workspace.path,
        'automaticUpdates': false,
        'onboardingComplete': true,
      }),
    );
    final storage = Storage(directory: data, enforcePermissions: false);
    final client = PromptClient([
      [
        const LlmToolCall('r0', 'repo_map', {'query': 'PaymentGateway'}),
        const LlmDone('tool_calls'),
      ],
      [const LlmText('Found it.'), const LlmDone('stop')],
      [const LlmText('Plain answer.'), const LlmDone('stop')],
    ]);
    final state = AppState(
      SettingsStore(storage),
      ConversationStore(storage),
      clientOverride: () => client,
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
      ..autoApproveTools = true
      ..requireApprovalForDangerous = false
      ..resumeInterruptedRuns = false
      ..selfCheckOnFinish = false;
    state.sandboxMode = SandboxMode.off;
    state.mode = 'Plan';

    expect(isMutatingTool('repo_map'), isFalse);
    expect(planModeBlocks('repo_map'), isFalse);

    await state.send('Where is PaymentGateway defined?');
    expect(client.systemPrompts.first, contains('Repository map'));
    expect(client.systemPrompts.first, contains('PaymentGateway'));
    expect(client.systemPrompts.first, contains('payments.dart'));
    final toolText = state.current!.messages
        .where((m) => m.role == ChatRole.tool)
        .last
        .text;
    expect(toolText, contains('payments.dart'));
    expect(toolText, contains('PaymentGateway'));
    expect(toolText, isNot(contains('ui.py')));
    expect(
      File('${workspace.path}/.antigravity/repo_map.json').existsSync(),
      isTrue,
    );

    await state.send('Render the widget please');
    expect(client.systemPrompts.last, contains('Widget'));
    final json =
        jsonDecode(
              File(
                '${workspace.path}/.antigravity/repo_map.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    expect(
      (json['files'] as Map).keys,
      containsAll(['payments.dart', 'ui.py']),
    );
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/rules.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/search.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/services/tools.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

class CapturingClient implements LlmClient {
  final List<String> prompts = [];
  final List<List<LlmEvent>> turns;
  int calls = 0;

  CapturingClient(this.turns);

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    prompts.add(systemPrompt);
    final index = calls < turns.length ? calls : turns.length - 1;
    calls++;
    for (final event in turns[index]) {
      yield event;
    }
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => const [];
}

Directory _tree() {
  final dir = Directory.systemTemp.createTempSync('agy-multi-');
  Directory('${dir.path}/app/lib').createSync(recursive: true);
  Directory('${dir.path}/pkg/src').createSync(recursive: true);
  File(
    '${dir.path}/app/lib/main.dart',
  ).writeAsStringSync('void main() { print("needle primary"); }\n');
  File(
    '${dir.path}/app/AGENTS.md',
  ).writeAsStringSync('Primary rule: use tabs.\n');
  File(
    '${dir.path}/pkg/src/util.dart',
  ).writeAsStringSync('String util() => "needle package";\n');
  Directory('${dir.path}/pkg/rules').createSync();
  File('${dir.path}/pkg/rules/style.md').writeAsStringSync(
    '---\nmodel: $kFreeAiDefaultModelLabel\n---\nPackage rule: use spaces.\n',
  );
  return dir;
}

void main() {
  test('workspace roots survive settings round-trip', () {
    final settings = AppSettings(
      workspacePath: '/tmp/primary',
      extraWorkspaceRoots: [
        WorkspaceRoot(id: 'r1', name: 'pkg', path: '/tmp/pkg'),
      ],
    );
    final copy = AppSettings.fromJson(settings.toJson());
    expect(copy.extraWorkspaceRoots, hasLength(1));
    expect(copy.extraWorkspaceRoots.single.id, 'r1');
    expect(copy.extraWorkspaceRoots.single.name, 'pkg');
    expect(copy.extraWorkspaceRoots.single.path, '/tmp/pkg');
    expect(AppSettings.fromJson(const {}).extraWorkspaceRoots, isEmpty);
  });

  test('per-root rules load with root-qualified labels and pack ids', () async {
    final dir = _tree();
    addTearDown(() => dir.deleteSync(recursive: true));
    final rules = await loadProjectRules(
      '${dir.path}/app',
      'Global rule.',
      extraRoots: [
        RuleRoot(id: 'pkgroot', name: 'pkg', path: '${dir.path}/pkg'),
      ],
    );
    final labels = rules.files.map((f) => f.label).toList();
    expect(labels, contains('AGENTS.md (project)'));
    expect(labels, contains('pkg/rules/style.md'));
    final pack = rules.files.firstWhere((f) => f.label == 'pkg/rules/style.md');
    expect(pack.path, 'root:pkgroot/rules/style.md');
    expect(pack.rootPath, '${dir.path}/pkg/rules/style.md');
    expect(pack.model, kFreeAiDefaultModelLabel);
    expect(pack.isPack, isTrue);
    final composed = rules.compose();
    expect(composed, contains('Primary rule: use tabs.'));
    expect(composed, contains('Package rule: use spaces.'));
    expect(composed, contains('Global rule.'));

    final active = await loadProjectRules(
      '${dir.path}/app',
      '',
      active: pack.path,
      extraRoots: [
        RuleRoot(id: 'pkgroot', name: 'pkg', path: '${dir.path}/pkg'),
      ],
    );
    expect(active.activeFile?.label, 'pkg/rules/style.md');
    expect(active.compose(), contains('Package rule: use spaces.'));
    expect(active.compose(), isNot(contains('Primary rule: use tabs.')));
  });

  test(
    'multi-root search spans roots and honours the scope selector',
    () async {
      final dir = _tree();
      addTearDown(() => dir.deleteSync(recursive: true));
      final roots = [
        SearchRoot(id: 'primary', name: 'app', path: '${dir.path}/app'),
        SearchRoot(id: 'r-pkg', name: 'pkg', path: '${dir.path}/pkg'),
      ];

      final all = await searchWorkspaceRoots(roots, 'needle', qualify: true);
      expect(all.hits, hasLength(2));
      expect(
        all.hits.map((h) => h.path),
        containsAll(['app/lib/main.dart', 'pkg/src/util.dart']),
      );
      expect(
        all.hits.firstWhere((h) => h.rootId == 'r-pkg').relativePath,
        'src/util.dart',
      );
      expect(all.filesMatched, 2);

      final onlyPkg = await searchWorkspaceRoots(
        roots,
        'needle',
        scopeId: 'r-pkg',
        qualify: true,
      );
      expect(onlyPkg.hits, hasLength(1));
      expect(onlyPkg.hits.single.path, 'pkg/src/util.dart');
      expect(onlyPkg.hits.single.rootId, 'r-pkg');

      final onlyPrimary = await searchWorkspaceRoots(
        roots,
        'needle',
        scopeId: 'primary',
        qualify: true,
      );
      expect(onlyPrimary.hits.single.path, 'app/lib/main.dart');
      expect(
        (await searchWorkspaceRoots(roots, 'needle', scopeId: 'missing')).error,
        contains('not found'),
      );
    },
  );

  test('grep, find and list_dir search all roots or a selected root', () async {
    final dir = _tree();
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/app/only_primary.txt').writeAsStringSync('a\n');
    File('${dir.path}/pkg/only_package.txt').writeAsStringSync('b\n');
    final runner = ToolRunner(
      '${dir.path}/app',
      extraRoots: [
        WorkspaceRoot(id: 'r-pkg', name: 'pkg', path: '${dir.path}/pkg'),
      ],
    );

    final grepAll = await runner.run('grep', {'pattern': 'needle'});
    expect(grepAll.failed, isFalse);
    expect(grepAll.output, contains('## app (primary)'));
    expect(grepAll.output, contains('## pkg (r-pkg)'));
    expect(grepAll.output, contains('main.dart'));
    expect(grepAll.output, contains('util.dart'));

    final grepPkg = await runner.run('grep', {
      'pattern': 'needle',
      'root': 'pkg',
    });
    expect(grepPkg.output, contains('## pkg (r-pkg)'));
    expect(grepPkg.output, isNot(contains('main.dart')));

    final grepPkgPath = await runner.run('grep', {
      'pattern': 'needle',
      'root': 'r-pkg',
      'path': 'src',
    });
    expect(grepPkgPath.output, contains('## pkg (r-pkg)'));
    expect(grepPkgPath.output, contains('util.dart'));
    expect(grepPkgPath.output, isNot(contains('main.dart')));

    final findAll = await runner.run('find', {'pattern': 'only_*.txt'});
    expect(findAll.output, contains('app/only_primary.txt'));
    expect(findAll.output, contains('pkg/only_package.txt'));

    final findPkg = await runner.run('find', {
      'pattern': 'only_*.txt',
      'root': 'r-pkg',
    });
    expect(findPkg.output, contains('pkg/only_package.txt'));
    expect(findPkg.output, isNot(contains('only_primary.txt')));

    final listPkg = await runner.run('list_dir', {'path': '.', 'root': 'pkg'});
    expect(listPkg.output, contains('src/'));
    expect(listPkg.output, contains('only_package.txt'));
    expect(listPkg.output, isNot(contains('only_primary.txt')));

    final unknown = await runner.run('grep', {
      'pattern': 'needle',
      'root': 'nope',
    });
    expect(unknown.failed, isTrue);
    expect(unknown.output, contains('Unknown workspace root'));

    // Escaping the selected root is refused.
    final escape = await runner.run('grep', {
      'pattern': 'needle',
      'root': 'r-pkg',
      'path': '../app',
    });
    expect(escape.failed, isTrue);
    expect(escape.output, contains('escapes'));

    // Single-root runners keep their original unprefixed output.
    final legacy = ToolRunner('${dir.path}/app');
    final legacyGrep = await legacy.run('grep', {'pattern': 'needle'});
    expect(legacyGrep.output, isNot(contains('## ')));
  });

  test(
    'AppState loads per-root rules, scopes roots and reports errors',
    () async {
      final dir = _tree();
      final data = Directory.systemTemp.createTempSync('agy-multi-data-');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
          data.deleteSync(recursive: true);
        } catch (_) {}
      });
      File('${data.path}/settings.json').writeAsStringSync(
        jsonEncode({
          'workspacePath': '${dir.path}/app',
          'automaticUpdates': false,
          'onboardingComplete': true,
        }),
      );
      final storage = Storage(directory: data, enforcePermissions: false);
      final client = CapturingClient([
        [const LlmText('Done.'), const LlmDone('stop')],
      ]);
      final state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
        clientOverride: () => client,
      );
      addTearDown(state.dispose);
      await state.init();
      state.settings
        ..autoApproveTools = true
        ..requireApprovalForDangerous = false
        ..resumeInterruptedRuns = false
        ..selfCheckOnFinish = false;
      state.sandboxMode = SandboxMode.off;

      expect(state.addWorkspaceRoot('${dir.path}/app'), contains('primary'));
      expect(
        state.addWorkspaceRoot('${dir.path}/missing'),
        contains('not found'),
      );
      expect(state.addWorkspaceRoot(''), contains('Enter a folder'));
      expect(state.addWorkspaceRoot('${dir.path}/pkg', name: 'pkg'), isEmpty);
      expect(state.addWorkspaceRoot('${dir.path}/pkg/'), contains('already'));
      expect(state.extraWorkspaceRoots, hasLength(1));
      final rootId = state.extraWorkspaceRoots.single.id;
      expect(state.workspaceSearchRoots.map((r) => r.name), ['app', 'pkg']);
      await state.reloadRules();
      expect(
        state.rules.files.any((f) => f.label == 'pkg/rules/style.md'),
        isTrue,
      );
      expect(
        state.rules.files.any((f) => f.path == 'root:$rootId/rules/style.md'),
        isTrue,
      );

      // The model-bound pack from the extra root is auto-adopted for the
      // selected model, so only that pack is injected.
      expect(state.settings.activeRulePack, 'root:$rootId/rules/style.md');
      await state.send('follow the package rules');
      expect(client.prompts.last, contains('## pkg/rules/style.md'));
      expect(client.prompts.last, contains('Package rule: use spaces.'));

      // Clearing the active pack injects every root's rules together.
      state.setActiveRulePack('');
      await state.reloadRules();
      await state.send('follow every rule');
      expect(client.prompts.last, contains('Primary rule: use tabs.'));
      expect(client.prompts.last, contains('Package rule: use spaces.'));
      expect(client.prompts.last, contains('Workspace roots'));
      expect(client.prompts.last, contains('pkg'));

      state.setActiveRulePack('root:$rootId/rules/style.md');
      state.removeWorkspaceRoot(rootId);
      await state.reloadRules();
      expect(state.extraWorkspaceRoots, isEmpty);
      expect(state.settings.activeRulePack, isEmpty);
      expect(
        state.rules.files.any((f) => f.label == 'pkg/rules/style.md'),
        isFalse,
      );
    },
  );
}

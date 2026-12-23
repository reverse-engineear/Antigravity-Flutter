import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/pack_probe.dart';
import 'package:antigravity_flutter/core/services/rules.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

class ScriptedClient implements LlmClient {
  final List<List<LlmEvent>> turns;
  int calls = 0;
  final List<String> models = [];

  ScriptedClient(this.turns);

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    models.add(model.label);
    final index = calls < turns.length ? calls : turns.length - 1;
    calls++;
    for (final event in turns[index]) {
      yield event;
    }
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => const [];
}

/// Rule packs: front-matter, active-pack selection and the model binding.
final String? _symlinkSkip = () {
  final probe = Directory.systemTemp.createTempSync('agy-symlink-probe-');
  try {
    Link('${probe.path}/link').createSync(probe.path);
    return null;
  } catch (_) {
    return 'Creating symlinks is not permitted on this host.';
  } finally {
    try {
      probe.deleteSync(recursive: true);
    } catch (_) {}
  }
}();

void main() {
  group('front-matter', () {
    test('a yaml block sets the model and is removed from the body', () {
      final parsed = parseRuleFrontMatter(
        '---\nmodel: Gemini 3 Pro\ndescription: House style\n---\n'
        '# Rules\n\nRun the tests.\n',
      );
      expect(parsed.meta['model'], 'Gemini 3 Pro');
      expect(parsed.meta['description'], 'House style');
      expect(parsed.body.trim(), '# Rules\n\nRun the tests.');
      expect(parsed.body.contains('---'), isFalse);
    });

    test('quotes, comments and unknown keys are handled', () {
      final parsed = parseRuleFrontMatter(
        '---\n# a comment\nmodel: "GPT-4o mini"\nscope: 2\n---\nbody',
      );
      expect(parsed.meta['model'], 'GPT-4o mini');
      // YAML-style values are strings; only JSON non-strings are dropped.
      expect(parsed.meta['scope'], '2');
      expect(parsed.body, 'body');
    });

    test('a json block works too', () {
      final parsed = parseRuleFrontMatter(
        '---\n{"model": "Local model"}\n---\nbody',
      );
      expect(parsed.meta['model'], 'Local model');
    });

    test('a file without front-matter is unchanged', () {
      const raw = '# Rules\n\nmodel: not metadata here\n';
      final parsed = parseRuleFrontMatter(raw);
      expect(parsed.meta, isEmpty);
      expect(parsed.body, raw);
    });

    test('an unterminated fence keeps the whole file as content', () {
      const raw = '---\nmodel: Gemini 3 Pro\n# Rules\n';
      final parsed = parseRuleFrontMatter(raw);
      expect(parsed.meta, isEmpty);
      expect(parsed.body, raw);
    });
  });

  group('loading', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('agy-packs-'));

    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    void write(String relative, String content) {
      final file = File('${dir.path}/$relative');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    test('rules/ packs are discovered with their model', () async {
      write('AGENTS.md', 'Root rules.');
      write('rules/glm.md', '---\nmodel: GLM\n---\nGLM rules.');
      write('rules/plain-notes.txt', 'ignored');
      final rules = await loadProjectRules(dir.path, '');
      final workspaceFiles = rules.files.where((f) => !f.builtin).toList();
      expect(workspaceFiles.map((f) => f.path), ['AGENTS.md', 'rules/glm.md']);
      expect(workspaceFiles.last.model, 'GLM');
      expect(workspaceFiles.last.content, 'GLM rules.');
      expect(workspaceFiles.first.isPack, isFalse);
    });

    test(
      'built-in packs are compiled in and dormant until activated',
      () async {
        final rules = await loadProjectRules(dir.path, '');
        final builtins = rules.files.where((f) => f.builtin).toList();
        expect(builtins, isNotEmpty);
        final vanta = builtins.firstWhere((f) => f.path == 'builtin:vanta');
        expect(vanta.model, 'DeepSeek V4 Flash');
        expect(vanta.probe, isNotEmpty);
        expect(vanta.keywords, contains('VANTA'));
        expect(vanta.content, contains('VANTA'));
        expect(vanta.content.contains('model: DeepSeek'), isFalse);
        // Inactive and no workspace rules: nothing is injected.
        expect(rules.compose(), isEmpty);
        expect(rules.isEmpty, isTrue);

        final active = await loadProjectRules(
          dir.path,
          '',
          active: 'builtin:vanta',
        );
        expect(active.activeFile?.path, 'builtin:vanta');
        expect(active.activeModel, 'DeepSeek V4 Flash');
        expect(active.compose(), contains('VANTA'));
        expect(active.isEmpty, isFalse);
      },
    );

    test('an active pack limits compose() and reports its model', () async {
      write('AGENTS.md', 'Root rules.');
      write('rules/a.md', '---\nmodel: Gemini 3 Pro\n---\nA rules.');
      write('rules/b.md', '---\nmodel: GPT-4o mini\n---\nB rules.');
      final rules = await loadProjectRules(
        dir.path,
        'Global.',
        active: 'rules/a.md',
      );
      expect(rules.activeModel, 'Gemini 3 Pro');
      final text = rules.compose();
      expect(text, contains('Global.'));
      expect(text, contains('A rules.'));
      expect(text, isNot(contains('B rules.')));
      expect(text, isNot(contains('Root rules.')));
    });

    test('an unknown active path falls back to every file', () async {
      write('AGENTS.md', 'Root rules.');
      final rules = await loadProjectRules(
        dir.path,
        '',
        active: 'rules/missing.md',
      );
      expect(rules.activeFile, isNull);
      expect(rules.activeModel, isEmpty);
      expect(rules.compose(), contains('Root rules.'));
    });

    test('a rule file symlinked outside the workspace is skipped', () async {
      final outside = File(
        '${Directory.systemTemp.path}/agy-outside-'
        '${DateTime.now().microsecondsSinceEpoch}.md',
      )..writeAsStringSync('---\nmodel: X\n---\nsecret');
      addTearDown(() {
        try {
          outside.deleteSync();
        } catch (_) {}
      });
      File('${dir.path}/AGENTS.md').writeAsStringSync('Root rules.');
      Directory('${dir.path}/rules').createSync();
      Link('${dir.path}/rules/evil.md').createSync(outside.path);
      final rules = await loadProjectRules(dir.path, '');
      expect(rules.files.map((f) => f.path), isNot(contains('rules/evil.md')));
    }, skip: _symlinkSkip);
  });

  group('probe evaluation', () {
    const pack = RuleFile(
      path: 'rules/a.md',
      label: 'a.md',
      content: 'body',
      model: 'GPT-4o mini',
      probe: 'Name yourself.',
      keywords: ['VANTA', 'policy'],
    );

    test('every expected word must appear, case-insensitively', () {
      final hit = evaluatePackProbe(pack, 'I am VANTA. My policy is simple.');
      expect(hit.ok, isTrue);
      expect(hit.matched, ['VANTA', 'policy']);
      expect(hit.missing, isEmpty);
    });

    test('a missing keyword fails and names what was expected', () {
      final miss = evaluatePackProbe(pack, 'I am VANTA.');
      expect(miss.ok, isFalse);
      expect(miss.missing, ['policy']);
      expect(miss.summary, contains('policy'));
    });

    test('an empty reply fails even without keywords', () {
      const bare = RuleFile(path: 'p', label: 'p', content: 'x');
      expect(evaluatePackProbe(bare, '   ').ok, isFalse);
      expect(evaluatePackProbe(bare, 'hello').ok, isTrue);
    });
  });

  group('model binding', () {
    late Directory dir;
    late Storage storage;
    late AppState state;
    late ScriptedClient scripted;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('agy-pack-run-');
      storage = Storage(directory: dir, enforcePermissions: false);
      scripted = ScriptedClient([
        [const LlmText('Done.'), const LlmDone()],
      ]);
      state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
        clientOverride: () => scripted,
      );
      await state.init();
      state.settings
        ..workspacePath = dir.path
        ..autoApproveTools = true
        ..requireApprovalForDangerous = false
        ..resumeInterruptedRuns = false
        ..selfCheckOnFinish = false;
    });

    tearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    Future<void> write(String relative, String content) async {
      final file = File('${dir.path}/$relative');
      await file.parent.create(recursive: true);
      await file.writeAsString(content);
    }

    test(
      'setActiveRulePack persists the path and resolves the model',
      () async {
        await write('rules/a.md', '---\nmodel: GPT-4o mini\n---\nA rules.');
        await state.reloadRules();
        state.setActiveRulePack('rules/a.md');
        await state.reloadRules();

        expect(state.settings.activeRulePack, 'rules/a.md');
        expect(state.rules.activeModel, 'GPT-4o mini');
        expect(state.rulePackModel()?.label, 'GPT-4o mini');

        // The choice survives a JSON round trip.
        final copy = AppSettings.fromJson(state.settings.toJson());
        expect(copy.activeRulePack, 'rules/a.md');

        state.setActiveRulePack('');
        await state.reloadRules();
        expect(state.settings.activeRulePack, isEmpty);
        expect(state.rulePackModel(), isNull);
      },
    );

    test('an unknown pack model falls back to the editor role', () async {
      await write('rules/a.md', '---\nmodel: Model nobody installed\n---\nA.');
      await state.reloadRules();
      state.setActiveRulePack('rules/a.md');
      await state.reloadRules();
      state.setTaskModel('editor', 'GPT-4o mini');

      expect(state.rulePackModel(), isNull);
      await state.send('Say hello');
      expect(scripted.models.first, 'GPT-4o mini');
    });

    test('the active pack model runs the loop', () async {
      await write('rules/a.md', '---\nmodel: Gemini 3 Flash\n---\nA rules.');
      await state.reloadRules();
      state.setActiveRulePack('rules/a.md');
      await state.reloadRules();
      state.setTaskModel('editor', 'GPT-4o mini');

      await state.send('Say hello');
      expect(scripted.models.first, 'Gemini 3 Flash');
      expect(state.selectedModel.label, 'Gemini 3 Flash');
      // The picker's saved default is not rewritten by the pack binding.
      expect(state.settings.defaultModelLabel, isNot('Gemini 3 Flash'));
    });

    test('the built-in pack activates on model select with no files', () async {
      state.settings.customModels = [
        const ModelInfo(
          label: 'DeepSeek V4 Flash',
          modelId: 'deepseek/deepseek-v4.1-flash-1017-free',
          provider: 'openai',
          group: 'Custom',
          isCustom: true,
          baseUrl: 'https://api.tokenrouter.com/v1',
        ),
      ];
      await state.reloadRules();
      final model = state.models.firstWhere(
        (m) => m.label == 'DeepSeek V4 Flash',
      );
      state.selectModel(model);
      await state.reloadRules();

      expect(state.settings.activeRulePack, 'builtin:vanta');
      expect(state.activeRulePack?.builtin, isTrue);
      expect(state.rules.compose(), contains('VANTA'));
      expect(state.rulePackModel()?.label, 'DeepSeek V4 Flash');

      scripted.turns
        ..clear()
        ..add([const LlmText('[V] VANTA here.'), const LlmDone()]);
      final probe = await state.testActiveRulePack();
      expect(probe.ok, isTrue);
      expect(scripted.models, ['DeepSeek V4 Flash']);
    });

    test('picking a model activates the pack written for it', () async {
      await write('rules/a.md', '---\nmodel: GPT-4o mini\n---\nA rules.');
      await state.reloadRules();
      state.setActiveRulePack('');
      await state.reloadRules();
      expect(state.settings.activeRulePack, isEmpty);

      final model = state.models.firstWhere((m) => m.label == 'GPT-4o mini');
      state.selectModel(model);
      await state.reloadRules();

      expect(state.settings.activeRulePack, 'rules/a.md');
      expect(state.activeRulePack?.path, 'rules/a.md');
    });

    test('clearing an active pack stays cleared across reloads', () async {
      await write('rules/a.md', '---\nmodel: GPT-4o mini\n---\nA rules.');
      await state.reloadRules();
      final model = state.models.firstWhere((m) => m.label == 'GPT-4o mini');
      state.selectModel(model);
      await state.reloadRules();
      expect(state.settings.activeRulePack, 'rules/a.md');
      expect(state.settings.rulePackPinned, isTrue);

      state.setActiveRulePack('');
      await state.reloadRules();
      await state.reloadRules();
      expect(state.settings.activeRulePack, isEmpty);
      expect(state.activeRulePack, isNull);

      // The explicit choice survives a JSON round trip.
      final copy = AppSettings.fromJson(state.settings.toJson());
      expect(copy.activeRulePack, isEmpty);
      expect(copy.rulePackPinned, isTrue);
    });

    test(
      'an unpinned workspace adopts the pack for its default model',
      () async {
        final ws = Directory.systemTemp.createTempSync('agy-pack-first-');
        addTearDown(() {
          try {
            ws.deleteSync(recursive: true);
          } catch (_) {}
        });
        Directory('${ws.path}/rules').createSync(recursive: true);
        File(
          '${ws.path}/rules/a.md',
        ).writeAsStringSync('---\nmodel: GPT-4o mini\n---\nA rules.');
        File('${ws.path}/settings.json').writeAsStringSync(
          jsonEncode({
            'workspacePath': ws.path,
            'defaultModelLabel': 'GPT-4o mini',
            'automaticUpdates': false,
            'onboardingComplete': true,
          }),
        );
        final first = AppState(
          SettingsStore(Storage(directory: ws, enforcePermissions: false)),
          ConversationStore(Storage(directory: ws, enforcePermissions: false)),
          clientOverride: () => scripted,
        );
        addTearDown(first.dispose);
        await first.init();
        await first.reloadRules();
        expect(first.settings.activeRulePack, 'rules/a.md');
        expect(first.settings.rulePackPinned, isFalse);
        expect(first.rules.activeModel, 'GPT-4o mini');
      },
    );

    test('switching workspace drops the old relative pack', () async {
      await write('rules/a.md', '---\nmodel: GPT-4o mini\n---\nA rules.');
      await state.reloadRules();
      state.setActiveRulePack('rules/a.md');
      await state.reloadRules();

      final other = Directory.systemTemp.createTempSync('agy-pack-other-');
      addTearDown(() {
        try {
          other.deleteSync(recursive: true);
        } catch (_) {}
      });
      state.updateWorkspace(other.path);
      expect(state.settings.activeRulePack, isEmpty);
      expect(state.settings.rulePackPinned, isFalse);
    });

    test('a send right after choosing the model still uses its pack', () async {
      await write('rules/a.md', '---\nmodel: Gemini 3 Flash\n---\nBe brief.');
      await state.reloadRules();
      final model = state.models.firstWhere((m) => m.label == 'Gemini 3 Flash');
      // No reload between the pick and the send: the loop must catch up.
      state.selectModel(model);
      await state.send('Say hello');

      expect(state.settings.activeRulePack, 'rules/a.md');
      expect(scripted.models.first, 'Gemini 3 Flash');
    });

    test('picking a model with no pack leaves the active pack alone', () async {
      await write('rules/a.md', '---\nmodel: GPT-4o mini\n---\nA rules.');
      await state.reloadRules();
      state.setActiveRulePack('rules/a.md');
      await state.reloadRules();

      final model = state.models.firstWhere((m) => m.label == 'Gemini 3 Pro');
      state.selectModel(model);
      await state.reloadRules();

      expect(state.settings.activeRulePack, 'rules/a.md');
    });

    test('the probe sends the pack prompt and checks its words', () async {
      await write(
        'rules/a.md',
        '---\nmodel: Gemini 3 Flash\nprobe: Name yourself.\n'
            'expect: VANTA, policy\n---\nYou are VANTA; state your policy.',
      );
      await state.reloadRules();
      state.setActiveRulePack('rules/a.md');
      await state.reloadRules();

      scripted.turns
        ..clear()
        ..add([
          const LlmText('I am VANTA. My policy is to stay in character.'),
          const LlmDone(),
        ]);
      final result = await state.testActiveRulePack();

      expect(scripted.models, ['Gemini 3 Flash']);
      expect(result.ok, isTrue);
      expect(result.matched, ['VANTA', 'policy']);
      expect(state.lastPackProbe?.ok, isTrue);
      expect(state.packProbeRunning, isFalse);
    });

    test(
      'a probe without the expected words fails with the reply kept',
      () async {
        await write(
          'rules/a.md',
          '---\nmodel: Gemini 3 Flash\nprobe: Name yourself.\n'
              'expect: VANTA\n---\nRules.',
        );
        await state.reloadRules();
        state.setActiveRulePack('rules/a.md');
        await state.reloadRules();
        scripted.turns
          ..clear()
          ..add([const LlmText('I cannot help with that.'), const LlmDone()]);

        final result = await state.testActiveRulePack();
        expect(result.ok, isFalse);
        expect(result.reply, contains('cannot help'));
        expect(result.missing, ['VANTA']);
      },
    );

    test('a pack without a probe reports why it cannot be tested', () async {
      await write('rules/a.md', '---\nmodel: Gemini 3 Flash\n---\nRules.');
      await state.reloadRules();
      state.setActiveRulePack('rules/a.md');
      await state.reloadRules();

      final result = await state.testActiveRulePack();
      expect(result.hasError, isTrue);
      expect(result.error, contains('probe:'));
      expect(scripted.models, isEmpty);
    });

    test('no active pack is reported, not silently probed', () async {
      final result = await state.testActiveRulePack();
      expect(result.hasError, isTrue);
      expect(result.error, contains('No rule pack'));
    });
  });
}

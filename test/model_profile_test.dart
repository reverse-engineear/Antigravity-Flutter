import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/model_profile.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';

class _CapturingClient implements LlmClient {
  final List<List<LlmEvent>> turns;
  final List<int> toolCounts = [];
  final List<String> prompts = [];
  int calls = 0;

  _CapturingClient(this.turns);

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    toolCounts.add(tools.length);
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

void main() {
  const textOnly = ModelInfo(
    label: 'Local 7B',
    modelId: 'local-7b',
    provider: 'openai',
    group: 'Local',
    features: ModelFeatures(toolCalls: false, images: false, thinking: false),
  );

  test('the profile follows the model flags', () {
    expect(profileFor(textOnly).toolCalls, isFalse);
    expect(profileFor(textOnly).description, 'text only');
    const full = ModelInfo(
      label: 'Full',
      modelId: 'full',
      provider: 'gemini',
      group: 'Gemini',
    );
    expect(profileFor(full).toolCalls, isTrue);
    expect(profileFor(full).description, 'tools · images · thinking');
  });

  test('the text-only instruction is explicit and names the model', () {
    final text = textOnlyInstructions(textOnly);
    expect(text, contains('Local 7B'));
    expect(text, contains('does not support tool calls'));
    expect(text, contains('never invent a result'));
  });

  test('only tool-related provider errors trigger a downgrade', () {
    expect(looksLikeMissingToolSupport('400 tools are not supported'), isTrue);
    expect(
      looksLikeMissingToolSupport('invalid request: tools must be omitted'),
      isTrue,
    );
    expect(looksLikeMissingToolSupport('429 rate limit exceeded'), isFalse);
    expect(looksLikeMissingToolSupport('invalid api key'), isFalse);
  });

  test('a text-only model receives no tools and an honest prompt', () async {
    final dir = Directory.systemTemp.createTempSync('agy-noprofile-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    final client = _CapturingClient([
      [const LlmText('I cannot run tools with this model.'), const LlmDone('stop')],
    ]);
    final state = AppState(
      SettingsStore(storage),
      ConversationStore(storage),
      clientOverride: () => client,
    );
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await state.init();
    state.updateWorkspace(dir.path);
    state.selectModel(textOnly);

    await state.send('list the files');

    expect(client.toolCounts.single, 0);
    expect(client.prompts.single, contains('does not support tool calls'));
    expect(state.current!.messages.last.text,
        'I cannot run tools with this model.');
  });
}

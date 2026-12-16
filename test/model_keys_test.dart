import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const openaiModel = ModelInfo(
    label: 'DeepSeek V4 Flash',
    modelId: 'deepseek/deepseek-v4.1-flash',
    provider: 'openai',
    group: 'Custom',
    baseUrl: 'https://api.tokenrouter.com/v1',
    isCustom: true,
  );

  const geminiModel = ModelInfo(
    label: 'Gemini 3 Pro',
    modelId: 'gemini-3-pro',
    provider: 'gemini',
    group: 'Gemini',
  );

  test('per-model key wins over the provider key', () {
    final settings = AppSettings(
      openaiApiKey: 'sk-global',
      modelApiKeys: {'DeepSeek V4 Flash': 'sk-model'},
    );
    final llm = LlmService(settings);
    expect(llm.keyFor(openaiModel), 'sk-model');
    expect(llm.keyFor(geminiModel), '');

    settings.modelApiKeys.remove('DeepSeek V4 Flash');
    expect(llm.keyFor(openaiModel), 'sk-global');
  });

  test('gemini models fall back to the gemini key, not the openai one', () {
    final settings = AppSettings(
      geminiApiKey: 'AIza-global',
      openaiApiKey: 'sk-global',
      modelApiKeys: {'Gemini 3 Pro': 'AIza-model'},
    );
    final llm = LlmService(settings);
    expect(llm.keyFor(geminiModel), 'AIza-model');
    settings.modelApiKeys.remove('Gemini 3 Pro');
    expect(llm.keyFor(geminiModel), 'AIza-global');
    expect(llm.keyFor(openaiModel), 'sk-global');
  });

  test('modelApiKeys survive a settings round trip and stay mutable', () {
    final decoded = AppSettings.fromJson(const {});
    expect(decoded.modelApiKeys, isEmpty);
    // A const map here would throw "Cannot modify unmodifiable map".
    decoded.modelApiKeys['x'] = 'y';
    expect(decoded.modelApiKeys['x'], 'y');

    final original = AppSettings(modelApiKeys: {'a': '1', 'b': '2'});
    final restored = AppSettings.fromJson(original.toJson());
    expect(restored.modelApiKeys, {'a': '1', 'b': '2'});
    restored.modelApiKeys['c'] = '3';
    expect(restored.modelApiKeys.length, 3);
  });
}

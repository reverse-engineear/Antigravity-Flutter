/// What a model can actually do, as configured by the user.
///
/// A local model (Ollama, llama.cpp, LM Studio) frequently exposes an
/// OpenAI-compatible chat endpoint but no function calling. Sending tools to it
/// yields an error or silent text; the profile makes the difference explicit so
/// the loop degrades to text instead of pretending a write happened.
library;

import '../models/models.dart';

class ModelProfile {
  final bool toolCalls;
  final bool images;
  final bool thinking;

  const ModelProfile({
    required this.toolCalls,
    required this.images,
    required this.thinking,
  });

  /// A short capability line for the status bar and Settings > Models.
  String get description {
    final parts = <String>[
      toolCalls ? 'tools' : 'text only',
      if (images) 'images',
      if (thinking) 'thinking',
    ];
    return parts.join(' · ');
  }
}

ModelProfile profileFor(ModelInfo model) => ModelProfile(
      toolCalls: model.features.toolCalls,
      images: model.features.images,
      thinking: model.features.thinking,
    );

/// System-prompt section used when the model cannot call tools. It must be
/// explicit that the agent cannot act, otherwise the model narrates actions it
/// never took.
String textOnlyInstructions(ModelInfo model) => '''
The selected model (${model.label}) does not support tool calls. Answer in
text only. Do not claim to read, write, run or browse anything. When an action
is required, describe the tool name and arguments the user would need, and say
that a tool-capable model must perform it; never invent a result.
''';

/// Whether a provider error means "this model ignored or rejected tools" and
/// the profile should be degraded for the rest of the session. Kept narrow so a
/// normal 429/quota error does not flip the model.
bool looksLikeMissingToolSupport(String message) {
  final lower = message.toLowerCase();
  const signals = [
    'does not support tools',
    'tool calling is not supported',
    'tool_choice',
    'tools are not supported',
    'function calling is not supported',
    'invalid request: tools',
  ];
  return signals.any(lower.contains);
}

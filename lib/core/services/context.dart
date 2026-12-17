import '../models/models.dart';
import './llm.dart';

/// Context-window management for a long conversation. The shipped IDE keeps a
/// running summary of the oldest turns instead of deleting them outright, so
/// the agent still remembers what it already tried after a compaction.

/// Rough size of a message list, in tokens (four characters per token).
int estimateHistoryTokens(List<ChatMessage> messages) {
  var chars = 0;
  for (final message in messages) {
    chars += message.text.length + (message.thinking?.length ?? 0);
    for (final call in message.toolCalls) {
      chars += call.output?.length ?? 0;
      chars += call.summary.length;
    }
  }
  return (chars / 4).round();
}

/// Which messages a compaction should fold into a summary.
class CompactionPlan {
  /// Index of the first message to summarise.
  final int start;

  /// How many messages to summarise; zero means nothing to do.
  final int count;

  /// Messages kept untouched at the end of the conversation.
  final int retained;

  const CompactionPlan({
    required this.start,
    required this.count,
    this.retained = 0,
  });

  bool get isEmpty => count <= 0;

  static const CompactionPlan none =
      CompactionPlan(start: 0, count: 0);

  @override
  String toString() =>
      'CompactionPlan(start: $start, count: $count, retained: $retained)';
}

/// Chooses the oldest messages to summarise. The first message (usually the
/// task itself) and the last [keepTail] messages stay verbatim so the model
/// still sees the live state of the task.
CompactionPlan planCompaction(
  List<ChatMessage> messages,
  int budget, {
  int keepTail = 6,
  int minimumToCompact = 2,
}) {
  if (budget <= 0) return CompactionPlan.none;
  if (estimateHistoryTokens(messages) <= budget) return CompactionPlan.none;
  final anchor = messages.isEmpty || messages.first.role != ChatRole.user
      ? 0
      : 1;
  final tail = keepTail < 0 ? 0 : keepTail;
  final end = messages.length - tail;
  if (end - anchor < minimumToCompact) return CompactionPlan.none;
  return CompactionPlan(
    start: anchor,
    count: end - anchor,
    retained: messages.length - end,
  );
}

/// Instruction sent to the model when producing a running summary.
const String kCompactionPrompt = '''
You compress an agent conversation to free context window space. Write a dense
summary that keeps, in this order: the user's goal and constraints; every file
created or edited with its full workspace path; commands run and the parts of
their output that matter (errors, test results, versions); errors and how they
were fixed; decisions, rejected approaches and why; and anything still to do.
Preserve tool output facts even when they are verbose; drop greetings,
restatements and other chatter. Never invent a path, command or result.
Answer with the summary only, at most 400 words.
''';

/// A single assistant message carrying a folded-in summary, so every provider
/// can send it without special handling.
ChatMessage summaryMessage(String summary, {String? modelLabel}) => ChatMessage(
      id: uniqueId(),
      role: ChatRole.assistant,
      text: '[Earlier context, compacted]\n${summary.trim()}',
      modelLabel: modelLabel,
    );

/// Removes `[start, start + count)` and inserts [summary] in its place.
void applyCompaction(
  List<ChatMessage> messages,
  CompactionPlan plan,
  ChatMessage summary,
) {
  if (plan.isEmpty) return;
  final start = plan.start.clamp(0, messages.length);
  final end = (start + plan.count).clamp(start, messages.length);
  messages.replaceRange(start, end, [summary]);
}

/// Asks the current model for a summary of [slice]. Returns `null` when the
/// provider fails or produces nothing, so the caller can fall back to dropping
/// messages instead of losing the run.
Future<String?> summarizeHistory(
  LlmClient client,
  ModelInfo model,
  List<ChatMessage> slice, {
  Duration timeout = const Duration(seconds: 45),
}) async {
  if (slice.isEmpty) return null;
  final history = <ChatMessage>[];
  for (final message in slice) {
    final text = message.text.trim();
    if (text.isEmpty && message.toolCalls.isEmpty) continue;
    // Keep the parts that carry state: user instructions and tool output.
    // Assistant narration is the first thing that can go.
    final budget = message.role == ChatRole.assistant ? 600 : 2000;
    final buffer = StringBuffer(_clip(text, budget));
    for (final call in message.toolCalls) {
      buffer.write('\n[tool ${call.name} -> ${call.status.name}] ');
      if (call.summary.isNotEmpty) buffer.write(call.summary);
      final output = call.output;
      if (output != null && output.isNotEmpty) {
        buffer.write(' output: ${_clip(output, 2000)}');
      }
      if (call.exitCode != null && call.exitCode != 0) {
        buffer.write(' exit: ${call.exitCode}');
      }
    }
    history.add(
      ChatMessage(
        id: message.id,
        role: message.role == ChatRole.assistant
            ? ChatRole.assistant
            : ChatRole.user,
        text: buffer.toString(),
      ),
    );
  }
  if (history.isEmpty) return null;
  final collected = StringBuffer();
  try {
    await for (final event in client
        .stream(
          model: model,
          history: history,
          systemPrompt: kCompactionPrompt,
          tools: const [],
        )
        .timeout(timeout)) {
      switch (event) {
        case LlmText(:final text):
          collected.write(text);
        case LlmThinking():
        case LlmToolCall():
        case LlmUsage():
        case LlmDone():
        case LlmFailure():
          continue;
      }
    }
  } catch (_) {
    return null;
  }
  final summary = collected.toString().trim();
  if (summary.isEmpty) return null;
  final digest = compactionDigest(slice);
  return digest.isEmpty ? summary : '$summary$digest';
}

/// Deterministic facts from a slice that a model summary can silently drop:
/// the paths it wrote and the commands it ran. The model still explains *why*;
/// this block guarantees the *where*, so the next turn can keep editing.
String compactionDigest(
  List<ChatMessage> slice, {
  int maxFiles = 12,
  int maxCommands = 8,
  int maxChars = 1600,
}) {
  final files = <String>[];
  final commands = <String>[];
  void addOnce(List<String> target, String value) {
    if (value.isEmpty || target.contains(value)) return;
    target.add(value);
  }

  for (final message in slice) {
    for (final call in message.toolCalls) {
      final path = call.args['path']?.toString().trim() ?? '';
      if (call.name == 'write_file' ||
          call.name == 'edit_file' ||
          call.name == 'apply_patch' ||
          call.name == 'notebook_edit') {
        addOnce(files, path);
      }
      if (call.name == 'run_command') {
        final raw = call.args['CommandLine']?.toString() ??
            call.args['command']?.toString() ??
            '';
        addOnce(commands, _clip(raw.replaceAll(RegExp(r'\s+'), ' '), 160));
      }
    }
  }
  if (files.isEmpty && commands.isEmpty) return '';
  final shownFiles = files.length > maxFiles
      ? files.sublist(files.length - maxFiles)
      : files;
  final shownCommands = commands.length > maxCommands
      ? commands.sublist(commands.length - maxCommands)
      : commands;
  final buffer = StringBuffer('\n\n[Compacted facts]');
  if (shownFiles.isNotEmpty) {
    buffer.write('\nFiles touched: ${shownFiles.join(', ')}');
  }
  if (shownCommands.isNotEmpty) {
    buffer.write('\nCommands run: ${shownCommands.join(' | ')}');
  }
  if (files.length > shownFiles.length) {
    buffer.write('\n(${files.length - shownFiles.length} older files '
        'omitted)');
  }
  final text = buffer.toString();
  return text.length <= maxChars ? text : '${text.substring(0, maxChars)}…';
}

String _clip(String text, int limit) =>
    text.length <= limit ? text : '${text.substring(0, limit)}…';

/// Drops the oldest messages (after the anchor) until the list fits [budget],
/// never shrinking below [floor] messages.
void dropOldestUntilFit(
  List<ChatMessage> messages,
  int budget, {
  int floor = 4,
}) {
  if (budget <= 0) return;
  while (estimateHistoryTokens(messages) > budget && messages.length > floor) {
    messages.removeAt(1);
  }
}

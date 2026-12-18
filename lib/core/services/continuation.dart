import '../models/models.dart';

String _normalizeWorkspace(String workspace) {
  var value = workspace.trim();
  while (value.length > 1 && value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

/// Picks the most recently updated conversation in [workspace] that actually
/// has a user message. Used by "continue what you were doing" so the digest
/// comes from real work in this project, not another folder.
Conversation? findContinuationSource(
  List<Conversation> conversations,
  String workspace, {
  String? excludeId,
}) {
  final target = _normalizeWorkspace(workspace);
  Conversation? best;
  for (final conversation in conversations) {
    if (excludeId != null && conversation.id == excludeId) continue;
    final conversationWorkspace = _normalizeWorkspace(conversation.workspace);
    // A conversation from before workspaces were recorded (empty) still
    // belongs to whatever project is open.
    if (target.isNotEmpty &&
        conversationWorkspace.isNotEmpty &&
        conversationWorkspace != target) {
      continue;
    }
    final hasUser = conversation.messages.any(
      (message) =>
          message.role == ChatRole.user && message.text.trim().isNotEmpty,
    );
    if (!hasUser) continue;
    if (best == null || conversation.updatedAt.isAfter(best.updatedAt)) {
      best = conversation;
    }
  }
  return best;
}

String _clip(String text, [int limit = 700]) {
  final trimmed = text.trim();
  if (trimmed.length <= limit) return trimmed;
  return '${trimmed.substring(0, limit)}…';
}

/// Builds the seed message for a follow-up conversation. It contains no tool
/// payloads, only the title, open tasks and the last text turns, so the new
/// context stays small and free of stale tool-call pairing requirements.
String buildContinuationPrompt(
  Conversation source, {
  int maxMessages = 8,
  DateTime? now,
}) {
  final buffer = StringBuffer(
    'Continue the work from a previous conversation in this project.\n',
  );
  buffer.writeln(
    'Previous conversation: "${source.title}" '
    '(updated ${source.updatedAt.toIso8601String()}).',
  );
  final openTasks = source.tasks
      .where((task) => task.status != TaskStatus.completed)
      .toList();
  if (openTasks.isNotEmpty) {
    buffer.writeln('\nOpen tasks:');
    for (final task in openTasks) {
      final mark = task.status == TaskStatus.inProgress ? '[-]' : '[ ]';
      buffer.writeln('- $mark ${task.title}');
    }
  }
  final textMessages = source.messages
      .where(
        (message) =>
            (message.role == ChatRole.user ||
                message.role == ChatRole.assistant) &&
            message.text.trim().isNotEmpty,
      )
      .toList();
  if (textMessages.isNotEmpty) {
    final start = textMessages.length > maxMessages
        ? textMessages.length - maxMessages
        : 0;
    buffer.writeln('\nRecent exchange:');
    for (final message in textMessages.sublist(start)) {
      final who = message.role == ChatRole.user ? 'User' : 'Assistant';
      buffer.writeln('$who: ${_clip(message.text)}');
    }
  }
  buffer.writeln(
    '\nPick up from this state. Check the workspace before changing files, '
    'finish the open work, and say what remains if anything is blocked.',
  );
  return buffer.toString().trim();
}

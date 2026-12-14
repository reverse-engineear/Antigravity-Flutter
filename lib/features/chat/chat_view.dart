import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../main.dart';
import '../../core/models/models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

class ChatView extends StatefulWidget {
  const ChatView({super.key});

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final ScrollController _controller = ScrollController();
  int _lastMessageCount = 0;
  int _lastTextLength = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _maybeAutoScroll(AppState state) {
    final conversation = state.current;
    if (conversation == null) return;
    final length = conversation.messages.fold<int>(
      0,
      (sum, m) => sum + m.text.length + (m.thinking?.length ?? 0),
    );
    final changed = conversation.messages.length != _lastMessageCount ||
        length != _lastTextLength;
    _lastMessageCount = conversation.messages.length;
    _lastTextLength = length;
    if (!changed || !_controller.hasClients) return;
    final position = _controller.position;
    if (position.maxScrollExtent - position.pixels > 400) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_controller.hasClients) return;
      _controller.animateTo(
        _controller.position.maxScrollExtent,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final conversation = state.current;
    _maybeAutoScroll(state);

    if (conversation == null || conversation.messages.isEmpty) {
      return _EmptyState(state: state);
    }

    final messages = conversation.messages;
    final taskCount = state.tasks.isEmpty ? 0 : 1;
    return ListView.builder(
      controller: _controller,
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
      itemCount: messages.length + taskCount,
      itemBuilder: (context, index) {
        if (index >= messages.length) {
          return _TaskBoard(tasks: state.tasks, state: state);
        }
        final message = messages[index];
        final isLast = index == messages.length - 1;
        if (message.role == ChatRole.user) {
          return _UserMessage(message: message);
        }
        if (message.role == ChatRole.tool) {
          return const SizedBox.shrink();
        }
        return _AssistantMessage(
          message: message,
          isLast: isLast,
          streaming: state.streaming,
        );
      },
    );
  }
}

class _EmptyState extends StatelessWidget {
  final AppState state;

  const _EmptyState({required this.state});

  @override
  Widget build(BuildContext context) {
    final suggestions = <String>[
      'Explain the architecture of this workspace',
      'Add a dark mode toggle and wire it to settings',
      'Find the failing test and fix it',
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const GradientAvatar(size: 42),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Antigravity',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text('Agentic coding, in Flutter.', style: dim(12.5)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 26),
            Text(
              'What are we building?',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w500,
                color: AgColors.text.withValues(alpha: 0.9),
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final suggestion in suggestions)
                  _SuggestionChip(
                    label: suggestion,
                    onTap: () => state.send(suggestion),
                  ),
              ],
            ),
            const SizedBox(height: 30),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AgColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AgColors.border),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.model_training,
                    size: 16,
                    color: AgColors.textDim,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Model: ${state.selectedModel.label} · '
                      '${state.settings.workspacePath.isEmpty ? "no workspace (tools use the app directory)" : state.settings.workspacePath}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AgColors.textDim,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SuggestionChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _SuggestionChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: hovered ? AgColors.surfaceHi : AgColors.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: hovered ? AgColors.borderHi : AgColors.border,
            ),
          ),
          child: Text(label, style: const TextStyle(fontSize: 12)),
        ),
      ),
    );
  }
}

class _UserMessage extends StatelessWidget {
  final ChatMessage message;

  const _UserMessage({required this.message});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 26, left: 96),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: AgColors.surfaceHi,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(12),
              topRight: Radius.circular(12),
              bottomLeft: Radius.circular(12),
              bottomRight: Radius.circular(4),
            ),
            border: Border.all(color: AgColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (message.attachments.isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final attachment in message.attachments)
                      _UserAttachment(attachment: attachment),
                  ],
                ),
                if (message.text.trim().isNotEmpty) const SizedBox(height: 8),
              ],
              SelectableText(
                message.text,
                style: const TextStyle(fontSize: 13.5, height: 1.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UserAttachment extends StatelessWidget {
  final Attachment attachment;

  const _UserAttachment({required this.attachment});

  bool get _isImage => attachment.mime.startsWith('image/');

  @override
  Widget build(BuildContext context) {
    if (!_isImage) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: AgColors.surface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AgColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.insert_drive_file_outlined,
              size: 12,
              color: AgColors.textDim,
            ),
            const SizedBox(width: 5),
            Text(
              attachment.name,
              style: const TextStyle(fontSize: 11, color: AgColors.textDim),
            ),
          ],
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.file(
        File(attachment.path),
        width: 200,
        height: 120,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) => Container(
          width: 200,
          height: 120,
          alignment: Alignment.center,
          color: AgColors.surface,
          child: Text(
            attachment.name,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, color: AgColors.textFaint),
          ),
        ),
      ),
    );
  }
}

class _TaskBoard extends StatelessWidget {
  final List<TaskItem> tasks;
  final AppState state;

  const _TaskBoard({required this.tasks, required this.state});

  @override
  Widget build(BuildContext context) {
    final done =
        tasks.where((task) => task.status == TaskStatus.completed).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18, right: 48),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 560),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: AgColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AgColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.checklist,
                    size: 13,
                    color: AgColors.textDim,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'Task list',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$done/${tasks.length}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AgColors.textFaint,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final task in tasks)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        switch (task.status) {
                          TaskStatus.completed => Icons.check_circle_outline,
                          TaskStatus.inProgress => Icons.play_circle_outline,
                          TaskStatus.pending => Icons.radio_button_unchecked,
                        },
                        size: 12,
                        color: switch (task.status) {
                          TaskStatus.completed => AgColors.green,
                          TaskStatus.inProgress => AgColors.accent,
                          TaskStatus.pending => AgColors.textFaint,
                        },
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          task.title,
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.4,
                            color: task.status == TaskStatus.completed
                                ? AgColors.textFaint
                                : AgColors.textDim,
                            decoration: task.status == TaskStatus.completed
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AssistantMessage extends StatelessWidget {
  final ChatMessage message;
  final bool isLast;
  final bool streaming;

  const _AssistantMessage({
    required this.message,
    required this.isLast,
    required this.streaming,
  });

  @override
  Widget build(BuildContext context) {
    final showCursor = streaming && isLast;
    final hasContent = message.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: GradientAvatar(size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      message.modelLabel ?? 'Antigravity',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _formatTime(message.createdAt),
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AgColors.textFaint,
                      ),
                    ),
                    if (message.isError) ...[
                      const SizedBox(width: 8),
                      const StatusPill('error', AgColors.red),
                    ],
                  ],
                ),
                if (message.thinking != null &&
                    message.thinking!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _ThinkingBlock(text: message.thinking!, live: showCursor),
                ],
                const SizedBox(height: 8),
                if (hasContent)
                  _Markdown(text: message.text, showCursor: showCursor)
                else if (showCursor)
                  const _LiveLine(text: 'Thinking'),
                for (final call in message.toolCalls) ...[
                  const SizedBox(height: 10),
                  ToolCallCard(call: call),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _formatTime(DateTime time) {
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

class _Markdown extends StatelessWidget {
  final String text;
  final bool showCursor;

  const _Markdown({required this.text, this.showCursor = false});

  @override
  Widget build(BuildContext context) {
    return MarkdownBody(
      data: showCursor ? '$text ▍' : text,
      selectable: true,
      styleSheet: MarkdownStyleSheet(
        p: const TextStyle(fontSize: 13.5, height: 1.62, color: AgColors.text),
        h1: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          height: 1.4,
        ),
        h2: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          height: 1.4,
        ),
        h3: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          height: 1.4,
        ),
        listBullet: const TextStyle(fontSize: 13.5, height: 1.62),
        code: kMono.copyWith(
          color: const Color(0xFFB9C6E6),
          backgroundColor: const Color(0xFF181B21),
          fontSize: 12,
        ),
        codeblockDecoration: BoxDecoration(
          color: const Color(0xFF0D0E11),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AgColors.border),
        ),
        codeblockPadding: const EdgeInsets.all(12),
        blockquoteDecoration: const BoxDecoration(
          border: Border(left: BorderSide(color: AgColors.borderHi, width: 3)),
        ),
        blockquotePadding: const EdgeInsets.only(left: 12),
        a: const TextStyle(
          color: AgColors.accent,
          decoration: TextDecoration.underline,
        ),
        tableBorder: TableBorder.all(color: AgColors.border),
        blockSpacing: 10,
      ),
      onTapLink: (text, href, title) {},
    );
  }
}

class _ThinkingBlock extends StatefulWidget {
  final String text;
  final bool live;

  const _ThinkingBlock({required this.text, required this.live});

  @override
  State<_ThinkingBlock> createState() => _ThinkingBlockState();
}

class _ThinkingBlockState extends State<_ThinkingBlock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_down
                      : Icons.keyboard_arrow_right,
                  size: 14,
                  color: AgColors.textFaint,
                ),
                const SizedBox(width: 4),
                Text(
                  widget.live ? 'Thinking…' : 'Thought',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AgColors.textFaint,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${widget.text.length} chars',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: AgColors.textFaint.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 2),
            child: Text(
              widget.text,
              style: kMono.copyWith(
                fontStyle: FontStyle.italic,
                color: AgColors.textDim,
              ),
            ),
          ),
      ],
    );
  }
}

class _LiveLine extends StatefulWidget {
  final String text;

  const _LiveLine({required this.text});

  @override
  State<_LiveLine> createState() => _LiveLineState();
}

class _LiveLineState extends State<_LiveLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final dots = '.' * (1 + (_controller.value * 4).floor() % 3);
        return Text(
          '${widget.text}$dots',
          style: const TextStyle(fontSize: 12.5, color: AgColors.textDim),
        );
      },
    );
  }
}

class ToolCallCard extends StatefulWidget {
  final ToolCallRecord call;

  const ToolCallCard({super.key, required this.call});

  @override
  State<ToolCallCard> createState() => _ToolCallCardState();
}

class _ToolCallCardState extends State<ToolCallCard> {
  bool _expanded = true;

  ({Color color, String label}) get _status {
    switch (widget.call.status) {
      case ToolStatus.proposed:
        return (color: AgColors.amber, label: 'needs approval');
      case ToolStatus.running:
        return (color: AgColors.accent, label: 'running');
      case ToolStatus.done:
        return (color: AgColors.green, label: 'done');
      case ToolStatus.denied:
        return (color: AgColors.textFaint, label: 'denied');
      case ToolStatus.failed:
        return (color: AgColors.red, label: 'failed');
    }
  }

  IconData get _icon {
    switch (widget.call.name) {
      case 'spawn_subagent':
        return Icons.account_tree_outlined;
      case 'run_command':
        return Icons.terminal;
      case 'read_file':
      case 'write_file':
      case 'edit_file':
        return Icons.description_outlined;
      case 'list_dir':
        return Icons.folder_open;
      case 'grep':
        return Icons.search;
      case 'web_fetch':
        return Icons.public;
      case 'browser_open':
      case 'browser_snapshot':
      case 'browser_eval':
      case 'browser_console':
        return Icons.language;
      case 'browser_click':
        return Icons.ads_click;
      case 'browser_type':
      case 'browser_press':
        return Icons.keyboard_outlined;
      case 'browser_screenshot':
        return Icons.photo_camera_outlined;
      default:
        if (widget.call.name.startsWith('mcp__')) {
          return Icons.extension_outlined;
        }
        return Icons.build_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final call = widget.call;
    final status = _status;
    final pending = state.pendingApproval?.toolId == call.id;
    final output = call.output ?? '';

    return Container(
      decoration: BoxDecoration(
        color: AgColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: pending
              ? AgColors.amber.withValues(alpha: 0.45)
              : AgColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
              child: Row(
                children: [
                  Icon(_icon, size: 15, color: AgColors.textDim),
                  const SizedBox(width: 9),
                  Text(
                    call.name,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      call.summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        color: AgColors.textDim,
                      ),
                    ),
                  ),
                  if (call.duration != null) ...[
                    Text(
                      '${call.duration!.inMilliseconds}ms',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AgColors.textFaint,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  StatusPill(status.label, status.color),
                  const SizedBox(width: 4),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    size: 15,
                    color: AgColors.textFaint,
                  ),
                ],
              ),
            ),
          ),
          if (pending)
            Padding(
              padding: const EdgeInsets.fromLTRB(11, 0, 11, 9),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'The agent wants to run this tool in your workspace.',
                      style: const TextStyle(
                          fontSize: 11.5, color: AgColors.textDim),
                    ),
                  ),
                  TextButton(
                    onPressed: () => state.resolveApproval(false),
                    style: TextButton.styleFrom(
                      foregroundColor: AgColors.textDim,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Deny', style: TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 4),
                  FilledButton(
                    onPressed: () => state.resolveApproval(true),
                    style: FilledButton.styleFrom(
                      backgroundColor: AgColors.accent,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Allow'),
                  ),
                ],
              ),
            ),
          if (_expanded && (output.isNotEmpty || call.diff != null))
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (call.diff != null)
                    _DiffView(diff: call.diff!)
                  else
                    CodeBlock(output),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DiffView extends StatelessWidget {
  final String diff;

  const _DiffView({required this.diff});

  @override
  Widget build(BuildContext context) {
    final lines = diff.split('\n');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF0D0E11),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AgColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            if (line.isNotEmpty)
              Text(
                line,
                style: kMono.copyWith(
                  fontSize: 11.5,
                  color: line.startsWith('+')
                      ? const Color(0xFF7FD1A0)
                      : line.startsWith('-')
                          ? const Color(0xFFE2838A)
                          : line.startsWith('@@')
                              ? AgColors.textFaint
                              : AgColors.textDim,
                ),
              ),
        ],
      ),
    );
  }
}

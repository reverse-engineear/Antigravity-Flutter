import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/services/attachments.dart';
import '../../core/services/commands.dart';
import '../../core/services/workspace_fs.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';
import '../models/model_picker.dart';
import '../settings/settings_dialog.dart';

class Composer extends StatefulWidget {
  final AppState state;

  const Composer({super.key, required this.state});

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  final List<Attachment> _attachments = [];
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (mounted) setState(() => _focused = _focus.hasFocus);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _send() {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    final slash = parseSlashCommand(text);
    if (slash != null) {
      if (!slash.known) {
        _snack('Unknown command /${slash.name}. Type /help for the list.');
        return;
      }
      _controller.clear();
      setState(() {});
      _runSlash(slash);
      return;
    }
    if (widget.state.streaming) {
      // The agent is mid-run: queue the message for the next safe boundary
      // instead of dropping it or interrupting a tool batch.
      final attachments = List<Attachment>.from(_attachments);
      if (!widget.state.steer(text, attachments: attachments)) return;
      _controller.clear();
      _attachments.clear();
      setState(() {});
      _snack('Queued: the agent will see this at the next step.');
      return;
    }
    final attachments = List<Attachment>.from(_attachments);
    _controller.clear();
    _attachments.clear();
    setState(() {});
    widget.state.send(text, attachments: attachments);
  }

  void _runSlash(SlashCommandMatch slash) {
    final state = widget.state;
    switch (slash.name) {
      case 'new':
        state.newConversation();
      case 'clear':
        state.clearConversation();
        _snack('Cleared this conversation.');
      case 'model':
        showModelPicker(context, state);
      case 'settings':
        showSettingsDialog(context, state);
      case 'editor':
        state.toggleEditor();
      case 'terminal':
        state.toggleTerminal();
      case 'panel':
        state.toggleRightPanel();
      case 'rules':
        state.reloadRules();
        _snack('Reloaded workspace rules.');
      case 'mcp':
        state.refreshMcp();
        _snack('Reconnecting MCP servers…');
      case 'help':
        _showCommands();
      default:
        _snack('Unknown command /${slash.name}.');
    }
  }

  void _showCommands() {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: AgColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: AgColors.border),
        ),
        child: SizedBox(
          width: 420,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Composer commands',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Type a command at the start of the message. @ mentions a '
                  'workspace file.',
                  style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
                ),
                const SizedBox(height: 10),
                for (final spec in kSlashCommands)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 88,
                          child: Text(
                            '/${spec.name}',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              color: AgColors.accent,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            spec.hint,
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
        ),
      ),
    );
  }

  /// Opens the `@` picker and inserts the chosen workspace path at the cursor.
  /// When [trigger] is present the `@` that opened the dialog is replaced.
  Future<void> _mention({int? trigger}) async {
    final path = await showDialog<String>(
      context: context,
      builder: (context) => _MentionDialog(
        workspace: widget.state.settings.workspacePath,
        fs: widget.state.fs,
      ),
    );
    if (path == null || path.isEmpty || !mounted) return;
    final insert = '@$path ';
    final base = _controller.text;
    final selection = _controller.selection;
    if (trigger != null && trigger <= base.length) {
      final end = selection.isValid ? selection.end : trigger + 1;
      final start = trigger;
      _controller.text = base.replaceRange(start, end, insert);
      _controller.selection = TextSelection.collapsed(
        offset: start + insert.length,
      );
    } else if (selection.isValid) {
      _controller.text =
          base.replaceRange(selection.start, selection.end, insert);
      _controller.selection = TextSelection.collapsed(
        offset: selection.start + insert.length,
      );
    } else {
      _controller.text = '$base$insert';
      _controller.selection = TextSelection.collapsed(
        offset: _controller.text.length,
      );
    }
    setState(() {});
    _focus.requestFocus();
  }

  void _onChanged(String value) {
    setState(() {});
    final selection = _controller.selection;
    if (!selection.isValid || !selection.isCollapsed) return;
    final cursor = selection.start;
    if (cursor <= 0 || cursor > value.length) return;
    if (value[cursor - 1] == '@') {
      _mention(trigger: cursor - 1);
    }
  }

  /// Attaches a workspace file by path: the contents are inlined into the
  /// prompt as a fenced block so the model sees them without a tool round-trip.
  Future<void> _attach() async {
    final path = await showDialog<String>(
      context: context,
      builder: (context) => const _AttachDialog(),
    );
    if (path == null || path.trim().isEmpty) return;
    final trimmed = path.trim();
    final root = widget.state.settings.workspacePath;
    final file = File(root.isEmpty ? trimmed : '$root/$trimmed');
    try {
      final content = await file.readAsString();
      final clipped = content.length > 20000
          ? '${content.substring(0, 20000)}\n… truncated'
          : content;
      _controller.text =
          '${_controller.text}\n\nFile: $trimmed\n```\n$clipped\n```\n';
      if (mounted) setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not read $trimmed: $e'),
          backgroundColor: AgColors.surfaceHi,
        ),
      );
    }
  }

  /// Attaches an image by path. Images are sent as provider-native image
  /// parts, so the model can actually see them (screenshots, diagrams).
  Future<void> _attachImage() async {
    final path = await showDialog<String>(
      context: context,
      builder: (context) => const _AttachDialog(
        title: 'Attach an image',
        hint: 'screenshots/home.png',
        description:
            'Path relative to the workspace. PNG, JPEG, GIF or WebP up to 8 MB.',
      ),
    );
    if (path == null || path.trim().isEmpty) return;
    final result = await loadAttachment(
      widget.state.settings.workspacePath,
      path.trim(),
    );
    if (!mounted) return;
    if (result.attachment == null) {
      _snack(result.error ?? 'Could not attach that file.');
      return;
    }
    if (!result.attachment!.mime.startsWith('image/')) {
      _snack('That file is not an image.');
      return;
    }
    setState(() => _attachments.add(result.attachment!));
  }

  void _snack(String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final percent =
        ((state.estimatedTokens / state.selectedModel.contextTokens) * 100)
            .clamp(0, 100)
            .toStringAsFixed(1);

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 0, 28, 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (state.pendingApproval != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AgColors.amber.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AgColors.amber.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.lock_clock,
                        size: 14,
                        color: AgColors.amber,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'A tool call is waiting for your approval above.',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AgColors.amber,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_attachments.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var i = 0; i < _attachments.length; i++)
                        Container(
                          padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
                          decoration: BoxDecoration(
                            color: AgColors.surface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AgColors.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.image_outlined,
                                size: 13,
                                color: AgColors.accent,
                              ),
                              const SizedBox(width: 6),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 220),
                                child: Text(
                                  _attachments[i].name,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AgColors.textDim,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              IconButton(
                                onPressed: () =>
                                    setState(() => _attachments.removeAt(i)),
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints.tightFor(
                                  width: 22,
                                  height: 22,
                                ),
                                icon: const Icon(
                                  Icons.close,
                                  size: 12,
                                  color: AgColors.textFaint,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              Container(
                decoration: BoxDecoration(
                  color: AgColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _focused ? AgColors.borderHi : AgColors.border,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x33000000),
                      blurRadius: 24,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Shortcuts(
                      shortcuts: const {
                        SingleActivator(LogicalKeyboardKey.enter):
                            SendMessageIntent(),
                      },
                      child: Actions(
                        actions: {
                          SendMessageIntent: CallbackAction<SendMessageIntent>(
                            onInvoke: (_) {
                              _send();
                              return null;
                            },
                          ),
                        },
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 14, 2),
                          child: TextField(
                            controller: _controller,
                            focusNode: _focus,
                            minLines: 1,
                            maxLines: 8,
                            autofocus: true,
                            style: const TextStyle(fontSize: 13.5, height: 1.5),
                            decoration: const InputDecoration(
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              hintText: 'Describe a task…',
                              contentPadding: EdgeInsets.zero,
                            ),
                            onChanged: _onChanged,
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
                      child: Row(
                        children: [
                          _ModeChip(state: state),
                          const SizedBox(width: 4),
                          _ModelChip(state: state),
                          const SizedBox(width: 6),
                          IconSquareButton(
                            icon: Icons.alternate_email,
                            tooltip: 'Mention a workspace file (@)',
                            onPressed: _mention,
                          ),
                          IconSquareButton(
                            icon: Icons.image_outlined,
                            tooltip: 'Attach an image',
                            active: _attachments.isNotEmpty,
                            onPressed: _attachImage,
                          ),
                          IconSquareButton(
                            icon: Icons.attach_file,
                            tooltip: 'Attach a workspace file by path',
                            onPressed: _attach,
                          ),
                          const Spacer(),
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Text(
                              '~$percent% context',
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: AgColors.textFaint,
                              ),
                            ),
                          ),
                          if (state.streaming)
                            _SendButton(
                              icon: Icons.stop_rounded,
                              color: AgColors.surfaceHi,
                              iconColor: AgColors.text,
                              onTap: state.stop,
                              tooltip: 'Stop',
                            )
                          else
                            _SendButton(
                              icon: Icons.arrow_upward_rounded,
                              color: _controller.text.trim().isEmpty
                                  ? AgColors.surfaceHi
                                  : AgColors.accent,
                              iconColor: _controller.text.trim().isEmpty
                                  ? AgColors.textFaint
                                  : Colors.white,
                              onTap: _send,
                              tooltip: 'Send (Enter)',
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    'Enter to send · Shift+Enter for a new line',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: AgColors.textFaint.withValues(alpha: 0.9),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'tools run in ${state.settings.workspacePath.isEmpty ? "the app directory" : "your workspace"}',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: AgColors.textFaint.withValues(alpha: 0.9),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SendMessageIntent extends Intent {
  const SendMessageIntent();
}

class _AttachDialog extends StatefulWidget {
  final String title;
  final String hint;
  final String description;

  const _AttachDialog({
    this.title = 'Attach a file',
    this.hint = 'lib/main.dart',
    this.description =
        'Path relative to the workspace. The contents are added to your prompt.',
  });

  @override
  State<_AttachDialog> createState() => _AttachDialogState();
}

class _AttachDialogState extends State<_AttachDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AgColors.border),
      ),
      child: SizedBox(
        width: 460,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.description,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AgColors.textFaint,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _controller,
                autofocus: true,
                style: const TextStyle(fontSize: 13),
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(hintText: widget.hint),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AgColors.textDim,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: AgColors.accent,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 9,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Attach'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelChip extends StatelessWidget {
  final AppState state;

  const _ModelChip({required this.state});

  @override
  Widget build(BuildContext context) {
    return HoverBuilder(
      builder: (context, hovered) => InkWell(
        onTap: () => showModelPicker(context, state),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          decoration: BoxDecoration(
            color: hovered ? AgColors.surfaceHi : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.auto_awesome, size: 13, color: AgColors.violet),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(
                  state.selectedModel.label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AgColors.textDim,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              const Icon(
                Icons.expand_less,
                size: 14,
                color: AgColors.textFaint,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  final AppState state;

  const _ModeChip({required this.state});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Agent mode',
      onSelected: state.setMode,
      color: AgColors.surfaceHi,
      itemBuilder: (context) => [
        for (final mode in ['Agent', 'Plan', 'Accept-edits'])
          PopupMenuItem(
            value: mode,
            height: 34,
            child: Row(
              children: [
                Icon(
                  mode == 'Agent'
                      ? Icons.auto_awesome
                      : mode == 'Plan'
                          ? Icons.checklist
                          : Icons.task_alt,
                  size: 14,
                  color: AgColors.textDim,
                ),
                const SizedBox(width: 8),
                Text(mode, style: const TextStyle(fontSize: 12)),
                const Spacer(),
                if (state.mode == mode)
                  const Icon(Icons.check, size: 14, color: AgColors.accent),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.bolt, size: 13, color: AgColors.textDim),
            const SizedBox(width: 5),
            Text(
              state.mode,
              style: const TextStyle(fontSize: 11.5, color: AgColors.textDim),
            ),
            const Icon(Icons.expand_less, size: 14, color: AgColors.textFaint),
          ],
        ),
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color iconColor;
  final VoidCallback onTap;
  final String tooltip;

  const _SendButton({
    required this.icon,
    required this.color,
    required this.iconColor,
    required this.onTap,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 17, color: iconColor),
        ),
      ),
    );
  }
}

class _MentionDialog extends StatefulWidget {
  final String workspace;
  final WorkspaceFs fs;

  const _MentionDialog({required this.workspace, required this.fs});

  @override
  State<_MentionDialog> createState() => _MentionDialogState();
}

class _MentionDialogState extends State<_MentionDialog> {
  final TextEditingController _query = TextEditingController();
  late final Future<List<String>> _files = widget.fs.files();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AgColors.border),
      ),
      child: SizedBox(
        width: 520,
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
              child: Row(
                children: [
                  const Icon(
                    Icons.alternate_email,
                    size: 15,
                    color: AgColors.textDim,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _query,
                      autofocus: true,
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        isDense: true,
                        hintText: 'Mention a workspace file…',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 1, color: AgColors.border),
            Expanded(
              child: FutureBuilder<List<String>>(
                future: _files,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    );
                  }
                  final query = _query.text.trim().toLowerCase();
                  final files = (snapshot.data ?? const <String>[])
                      .where(
                        (path) =>
                            query.isEmpty || path.toLowerCase().contains(query),
                      )
                      .take(200)
                      .toList();
                  if (files.isEmpty) {
                    return const Center(
                      child: Text(
                        'No matching files. Set a workspace in Settings.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AgColors.textFaint,
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    itemCount: files.length,
                    itemBuilder: (context, index) {
                      final path = files[index];
                      return InkWell(
                        onTap: () => Navigator.of(context).pop(path),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.insert_drive_file_outlined,
                                size: 13,
                                color: AgColors.textFaint,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  path,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11.5,
                                    color: AgColors.textDim,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:markdown/markdown.dart' as md;

import '../../core/models/models.dart';
import '../../core/services/diagnostics.dart';
import '../../core/services/locale.dart';
import '../../core/services/native_dialog.dart';
import '../../core/services/startup.dart';
import '../../core/state/app_state.dart';
import '../../core/ui/common.dart';
import 'hub_error.dart';
import 'hub_ui.dart';
import 'syntax.dart';

/// Slash actions exposed by the shipped hub's composer menu.
const _slashCommands = <(String, String, String)>[
  ('debug', 'Investigate and fix a failing test or error.', 'bug_report'),
  ('deploy', 'Ship the current changes to production.', 'rocket_launch'),
  ('teamwork-preview', 'Preview the multi-agent teamwork workflow.', 'groups'),
  (
    'review-code',
    'Request an automated review of your changes.',
    'rate_review',
  ),
  (
    'call-hierarchy',
    'Show pinned hierarchy panels for a symbol.',
    'account_tree',
  ),
  ('cider-lsp', 'Navigate a symbol graph with CiderLSP.', 'hub'),
  (
    'profiler',
    'Attach a profiler to debug slow frames and memory churn.',
    'speed',
  ),
  (
    'flamegraph',
    'Draw event bars under graphs to spot slow spans.',
    'local_fire_department',
  ),
];

class HubHome extends StatelessWidget {
  final AppState state;
  final bool conversationMode;

  /// Opens the settings modal on a tab; used by the composer's model menu.
  final void Function(int tab)? onOpenSettings;

  const HubHome({
    super.key,
    required this.state,
    required this.conversationMode,
    this.onOpenSettings,
  });

  @override
  Widget build(BuildContext context) {
    final conversation = state.current;
    final hasMessages =
        conversation != null && conversation.messages.isNotEmpty;
    // A conversation that has already had turns but was undone/cleared keeps
    // its thread canvas instead of falling back to the welcome greeting, like
    // the desktop app after Confirm Undo.
    final blankConversation =
        !hasMessages &&
        conversation != null &&
        conversation.title.trim().isNotEmpty &&
        conversation.title.trim() != 'New conversation';
    return Column(
      children: [
        Expanded(
          child: AnimatedSwitcher(
            duration: hubMotion(context, 200),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) {
              final curved = CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
              );
              return FadeTransition(
                opacity: curved,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.015),
                    end: Offset.zero,
                  ).animate(curved),
                  child: child,
                ),
              );
            },
            child: hasMessages
                ? _Thread(key: const ValueKey('thread'), state: state)
                : blankConversation
                ? const SizedBox.expand(key: ValueKey('blank-thread'))
                : _EmptyState(
                    key: const ValueKey('empty-home'),
                    state: state,
                    conversationMode: conversationMode,
                  ),
          ),
        ),
        if (state.interruptedRun != null) _RecoveryBar(state: state),
        if (state.pendingCrash != null) _CrashBar(state: state),
        if (state.pendingApproval != null) _ApprovalBar(state: state),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 772),
              child: HubComposer(
                state: state,
                showProjectChip: !hasMessages,
                onOpenSettings: onOpenSettings,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shown when a crash left a run unfinished. Recovery is user-controlled, and
/// the resume path never re-executes a command that was in flight.
class _RecoveryBar extends StatelessWidget {
  final AppState state;

  const _RecoveryBar({required this.state});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 772),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
            decoration: BoxDecoration(
              color: HubColors.card,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: HubColors.borderHi),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.restore, size: 15, color: HubColors.textDim),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'An agent run was interrupted',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: HubColors.textBody,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.only(left: 23),
                  child: Text(
                    state.interruptedSummary,
                    style: TextStyle(fontSize: 11.5, color: HubColors.textDim),
                  ),
                ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: 6,
                  children: [
                    TextButton(
                      onPressed: state.resumeInterruptedRun,
                      child: const Text('Resume'),
                    ),
                    TextButton(
                      onPressed: state.retryInterruptedRun,
                      child: Text(appL10n(context).retry),
                    ),
                    TextButton(
                      onPressed: state.discardInterruptedRun,
                      child: Text(appL10n(context).discard),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown after a restart when the previous process left a crash report. The
/// report is local and scrubbed; copying it or bundling it is an explicit act.
class _CrashBar extends StatelessWidget {
  final AppState state;

  const _CrashBar({required this.state});

  Future<String?> _review(BuildContext context) {
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: HubColors.card,
        title: Text(
          'Crash report',
          style: TextStyle(fontSize: 14, color: HubColors.textBody),
        ),
        content: SizedBox(
          width: 620,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'The app closed unexpectedly. This report stayed on this '
                'machine; API keys and your home path are scrubbed. Nothing is '
                'uploaded unless you copy it or bundle it.',
                style: TextStyle(fontSize: 12, color: HubColors.textDim),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                height: 300,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: HubColors.input,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: HubColors.borderHi),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    state.crashPreview(),
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      height: 1.4,
                      color: HubColors.textBody,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: Text(appL10n(context).discard),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'copy'),
            child: Text(appL10n(context).copyReport),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'bundle'),
            child: Text(appL10n(context).saveBundle),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(appL10n(context).close),
          ),
        ],
      ),
    );
  }

  Future<void> _open(BuildContext context) async {
    final choice = await _review(context);
    if (!context.mounted) return;
    switch (choice) {
      case 'discard':
        state.discardCrash();
      case 'copy':
        await Clipboard.setData(ClipboardData(text: state.crashPreview()));
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(appL10n(context).crashReportCopied)),
        );
        state.discardCrash();
      case 'bundle':
        final result = await state.createSupportBundle();
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Diagnostics saved to ${result.path}')),
        );
        state.discardCrash();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 772),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
            decoration: BoxDecoration(
              color: HubColors.amber.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: HubColors.amber.withValues(alpha: 0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.bug_report_outlined,
                      size: 15,
                      color: HubColors.amber,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'The app closed unexpectedly',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: HubColors.textBody,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: EdgeInsets.only(left: 23),
                  child: Text(
                    'A scrubbed crash report is stored locally. Review it before '
                    'sharing anything.',
                    style: TextStyle(fontSize: 11.5, color: HubColors.textDim),
                  ),
                ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: 6,
                  children: [
                    TextButton(
                      onPressed: () => _open(context),
                      child: Text(appL10n(context).review),
                    ),
                    TextButton(
                      onPressed: () => state.discardCrash(),
                      child: Text(appL10n(context).discard),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Approve/deny strip for a tool call the agent is blocked on. Without it a
/// gated tool waits forever, because the agent loop resolves its completer only
/// from the UI.
class _ApprovalBar extends StatelessWidget {
  final AppState state;

  const _ApprovalBar({required this.state});

  String _toolName() {
    final label = state.pendingApproval?.label ?? '';
    if (label.isNotEmpty) return label;
    final id = state.pendingApproval?.toolId;
    if (id == null) return 'A tool call';
    for (final message in state.current?.messages ?? const <ChatMessage>[]) {
      for (final call in message.toolCalls) {
        if (call.id == id) return call.name;
      }
    }
    return 'A tool call';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 772),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            decoration: BoxDecoration(
              color: HubColors.amber.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: HubColors.amber.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.lock_clock, size: 15, color: HubColors.amber),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    appL10n(context).waitingApproval(_toolName()),
                    style: hubText(12.5, color: HubColors.amber),
                  ),
                ),
                HubGhostButton(
                  label: appL10n(context).deny,
                  onTap: () => state.resolveApproval(false),
                ),
                const SizedBox(width: 6),
                HubPrimaryButton(
                  label: appL10n(context).approve,
                  onTap: () => state.resolveApproval(true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final AppState state;
  final bool conversationMode;

  const _EmptyState({
    super.key,
    required this.state,
    required this.conversationMode,
  });

  @override
  Widget build(BuildContext context) {
    final user = hubUser();
    final first = user.name.split(' ').first;
    final returning =
        conversationMode &&
        state.conversations.any((c) => c.messages.isNotEmpty);
    final l10n = appL10n(context);
    final greeting = returning
        ? l10n.emptyGreetingReturning(first)
        : l10n.emptyGreeting(first);
    return Stack(
      children: [
        const Positioned.fill(child: StarField()),
        Align(
          alignment: const Alignment(0, -0.04),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              HubMark(
                size: 80,
                color: HubColors.textFaint.withValues(alpha: 0.35),
              ),
              const SizedBox(height: 43),
              Text(
                greeting,
                textAlign: TextAlign.center,
                style: hubText(25, color: HubColors.text, letterSpacing: -0.2),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Thread extends StatefulWidget {
  final AppState state;

  const _Thread({super.key, required this.state});

  @override
  State<_Thread> createState() => _ThreadState();
}

class _ThreadState extends State<_Thread> {
  final _scroll = ScrollController();
  int _lastCount = 0;
  String _lastTail = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _jump());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _jump() {
    if (!_scroll.hasClients) return;
    _scroll.jumpTo(_scroll.position.maxScrollExtent);
  }

  Future<void> _confirmUndo(int messageIndex) async {
    final state = widget.state;
    if (state.streaming) return;
    final preview = await state.previewUndoToMessage(messageIndex);
    if (!mounted) return;
    final l10n = appL10n(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (context) => _ConfirmUndoDialog(preview: preview),
    );
    if (confirmed != true) return;
    final result = await state.undoToMessage(messageIndex);
    messenger?.hideCurrentSnackBar();
    final detail =
        result.ok && result.filesChanged && result.fileSummary.isNotEmpty
        ? ' \u00b7 ${result.fileSummary}'
        : '';
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          result.ok ? '${l10n.undoComplete}$detail' : result.message,
          style: const TextStyle(fontSize: 12),
        ),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.state.current?.messages ?? const <ChatMessage>[];
    // Tool results are duplicated onto the call record, which renders them in
    // the tool card; showing the raw transcript row as a message reads like the
    // assistant is pasting command output into the chat.
    final indexed = <(int, ChatMessage)>[];
    for (var i = 0; i < all.length; i++) {
      if (all[i].role != ChatRole.tool) indexed.add((i, all[i]));
    }
    final messages = [for (final entry in indexed) entry.$2];
    final tail = all.isEmpty ? '' : all.last.text;
    if (messages.length != _lastCount || tail != _lastTail) {
      _lastCount = messages.length;
      _lastTail = tail;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        }
      });
    }
    // Actions belong under the newest reply that actually has text; a trailing
    // empty message (the turn's closing placeholder) should not own them.
    final lastText = messages.lastIndexWhere(
      (message) =>
          message.text.trim().isNotEmpty ||
          message.toolCalls.any((call) => call.name == 'finish'),
    );
    // One centered thread column: every turn starts at the same left edge, so a
    // message that is only a tool chip lines up with the replies instead of
    // floating in the middle of the pane.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView.builder(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(0, 22, 0, 6),
            itemCount: messages.length + (widget.state.streaming ? 1 : 0),
            itemBuilder: (context, index) {
              if (index >= messages.length) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: _ThinkingRow(),
                );
              }
              final entry = indexed[index];
              final message = entry.$2;
              if (message.role == ChatRole.user) {
                return _UserMessageView(
                  key: ValueKey('user-message-${entry.$1}'),
                  message: message,
                  messageIndex: entry.$1,
                  state: widget.state,
                  onUndo: () => _confirmUndo(entry.$1),
                );
              }
              return _MessageView(
                message: message,
                verbose: false,
                isLast:
                    index == (lastText < 0 ? messages.length - 1 : lastText),
                workspace: widget.state.settings.workspacePath,
                logsPath:
                    widget.state.settingsStore.storage.directoryPath ?? '',
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A right-aligned user bubble with hover actions and a context menu, matching
/// the desktop app's Copy Message / Undo to Here options.
class _UserMessageView extends StatefulWidget {
  final ChatMessage message;
  final int messageIndex;
  final AppState state;
  final VoidCallback onUndo;

  const _UserMessageView({
    super.key,
    required this.message,
    required this.messageIndex,
    required this.state,
    required this.onUndo,
  });

  @override
  State<_UserMessageView> createState() => _UserMessageViewState();
}

class _UserMessageViewState extends State<_UserMessageView> {
  bool _hover = false;
  bool _menuOpen = false;

  void _copy() {
    Clipboard.setData(ClipboardData(text: widget.message.text));
  }

  Widget _menuRow(IconData icon, String label) {
    return Row(
      children: [
        Icon(icon, size: 14, color: HubColors.textDim),
        const SizedBox(width: 10),
        Text(label, style: hubText(12.5)),
      ],
    );
  }

  Future<void> _showMenu(BuildContext context, Offset globalPosition) async {
    final l10n = appL10n(context);
    final canUndo = !widget.state.streaming;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    setState(() => _menuOpen = true);
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        globalPosition & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      color: HubColors.menu,
      elevation: 14,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: HubColors.borderHi),
      ),
      items: [
        PopupMenuItem<String>(
          value: 'copy',
          height: 34,
          child: _menuRow(Icons.content_copy, l10n.copyMessage),
        ),
        PopupMenuItem<String>(
          value: 'undo',
          key: const ValueKey('undo-to-here-menu-item'),
          height: 34,
          enabled: canUndo,
          child: Opacity(
            opacity: canUndo ? 1 : 0.45,
            child: _menuRow(Icons.undo, l10n.undoToHere),
          ),
        ),
      ],
    );
    if (!mounted) return;
    setState(() => _menuOpen = false);
    if (selected == 'copy') {
      _copy();
    } else if (selected == 'undo' && canUndo) {
      widget.onUndo();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = appL10n(context);
    final canUndo = !widget.state.streaming;
    final showActions = _hover || _menuOpen;
    final timeLabel = _relativeTime(widget.message.createdAt);
    return _MessageEntrance(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 32, top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              GestureDetector(
                onSecondaryTapDown: (details) =>
                    _showMenu(context, details.globalPosition),
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 520),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: HubColors.bubble,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: HubColors.border),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x33000000),
                        blurRadius: 16,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Text(
                    widget.message.text,
                    style: hubText(
                      14,
                      color: HubColors.bubbleText,
                      height: 1.45,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              AnimatedOpacity(
                opacity: showActions ? 1 : 0,
                duration: hubMotion(context, 140),
                curve: Curves.easeOut,
                child: IgnorePointer(
                  ignoring: !showActions,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        timeLabel,
                        style: hubText(12, color: HubColors.textDim),
                      ),
                      const SizedBox(width: 4),
                      HubIconButton(
                        key: const ValueKey('user-message-copy-button'),
                        icon: Icons.content_copy,
                        size: 13,
                        box: 24,
                        tooltip: l10n.copyMessage,
                        onTap: _copy,
                      ),
                      const SizedBox(width: 2),
                      Opacity(
                        opacity: canUndo ? 1 : 0.45,
                        child: HubIconButton(
                          key: const ValueKey('user-message-undo-button'),
                          icon: Icons.undo,
                          size: 14,
                          box: 24,
                          tooltip: canUndo
                              ? l10n.undoToThisPoint
                              : l10n.undoCannotSending,
                          onTap: canUndo ? widget.onUndo : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _relativeTime(DateTime createdAt) {
  final diff = DateTime.now().difference(createdAt);
  if (diff.inSeconds < 45) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}

/// Confirmation modal shown before reverting a message's conversation turn and
/// the workspace changes made since then.
class _ConfirmUndoDialog extends StatelessWidget {
  final ChatUndoPreview preview;

  const _ConfirmUndoDialog({required this.preview});

  @override
  Widget build(BuildContext context) {
    final l10n = appL10n(context);
    final files = preview.files;
    return HubDialog(
      key: const ValueKey('confirm-undo-dialog'),
      title: l10n.confirmUndo,
      width: 520,
      onClose: () => Navigator.of(context).pop(false),
      children: [
        Text(
          files.isEmpty ? l10n.undoNoCodeChanges : l10n.undoWillChangeFiles,
          style: hubText(13, color: HubColors.textDim, height: 1.45),
        ),
        if (files.isNotEmpty) ...[
          const SizedBox(height: 10),
          ConstrainedBox(
            key: const ValueKey('undo-file-list'),
            constraints: const BoxConstraints(maxHeight: 216),
            child: ListView.separated(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(vertical: 2),
              itemCount: files.length,
              separatorBuilder: (context, index) => Divider(
                height: 1,
                thickness: 1,
                color: HubColors.border.withValues(alpha: 0.6),
              ),
              itemBuilder: (context, index) => _UndoFileRow(file: files[index]),
            ),
          ),
        ],
      ],
      actions: [
        HubGhostButton(
          key: const ValueKey('confirm-undo-cancel'),
          label: l10n.cancel,
          onTap: () => Navigator.of(context).pop(false),
        ),
        HubPrimaryButton(
          key: const ValueKey('confirm-undo-confirm'),
          label: l10n.confirm,
          trailing: const Icon(
            Icons.keyboard_return,
            size: 13,
            color: Colors.white70,
          ),
          onTap: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

class _UndoFileRow extends StatelessWidget {
  final UndoFilePreview file;

  const _UndoFileRow({required this.file});

  @override
  Widget build(BuildContext context) {
    final l10n = appL10n(context);
    final (label, color) = switch (file.action) {
      UndoFileAction.create => (l10n.create, HubColors.green),
      UndoFileAction.delete => (l10n.delete, HubColors.red),
      UndoFileAction.modified => (l10n.modified, HubColors.amber),
    };
    return Tooltip(
      message: file.path,
      waitDuration: const Duration(milliseconds: 600),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Icon(
              Icons.insert_drive_file_outlined,
              size: 14,
              color: HubColors.textDim,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                file.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: hubText(12.5, color: HubColors.text),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              label,
              style: hubText(11.5, color: color, weight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThinkingRow extends StatefulWidget {
  const _ThinkingRow();

  @override
  State<_ThinkingRow> createState() => _ThinkingRowState();
}

class _ThinkingRowState extends State<_ThinkingRow> {
  int _dot = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 420), (_) {
      if (mounted && AppActivity.active) {
        setState(() => _dot = (_dot + 1) % 3);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          appL10n(context).working,
          style: hubText(13.5, color: HubColors.textDim),
        ),
        Text('.' * (_dot + 1), style: hubText(13.5, color: HubColors.textDim)),
      ],
    );
  }
}

class _MessageView extends StatefulWidget {
  final ChatMessage message;
  final bool verbose;
  final bool isLast;
  final String workspace;
  final String logsPath;

  const _MessageView({
    required this.message,
    required this.verbose,
    required this.isLast,
    this.workspace = '',
    this.logsPath = '',
  });

  @override
  State<_MessageView> createState() => _MessageViewState();
}

class _MessageViewState extends State<_MessageView> {
  bool _hover = false;

  void _setHover(bool value) {
    if (_hover == value) return;
    setState(() => _hover = value);
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    if (message.role == ChatRole.user) {
      return _MessageEntrance(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 32, top: 4),
          child: Align(
            alignment: Alignment.centerRight,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 520),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: HubColors.bubble,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: HubColors.border),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Text(
                message.text,
                style: hubText(14, color: HubColors.bubbleText, height: 1.45),
              ),
            ),
          ),
        ),
      );
    }
    // A turn that ends with the finish tool carries the answer in that call's
    // summary; showing it as the reply is what makes the last message readable
    // (and copyable) instead of leaving it folded inside a tool chip.
    var bodyText = message.text;
    final finish = message.toolCalls.where((call) => call.name == 'finish');
    final finished = finish.isNotEmpty;
    if (bodyText.trim().isEmpty && finished) {
      bodyText = (finish.first.args['summary'] ?? '').toString().trim();
    }
    final calls = finished && bodyText != message.text
        ? message.toolCalls.where((call) => call.name != 'finish').toList()
        : message.toolCalls;
    // Like the desktop app: the reply actions live under the newest message and
    // only appear on hover for older ones, instead of repeating on every turn.
    final showActions = bodyText.trim().isNotEmpty && (widget.isLast || _hover);
    return _MessageEntrance(
      child: MouseRegion(
        onEnter: (_) => _setHover(true),
        onExit: (_) => _setHover(false),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (calls.isNotEmpty)
                for (final call in calls)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _ToolChip(
                      call: call,
                      verbose: widget.verbose,
                      workspace: widget.workspace,
                    ),
                  ),
              if (bodyText.trim().isNotEmpty)
                if (message.isError)
                  HubErrorCard(
                    error: ActionableError.fromMessage(
                      bodyText,
                      context: 'conversation',
                    ),
                    logsPath: widget.logsPath,
                    contextLabel: 'conversation',
                    compact: true,
                  )
                else
                  _HubMarkdown(text: bodyText, color: HubColors.textBody),
              if (showActions) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    HubIconButton(
                      icon: Icons.content_copy,
                      size: 13,
                      box: 24,
                      tooltip: appL10n(context).copy,
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: bodyText));
                      },
                    ),
                    HubIconButton(
                      icon: Icons.thumb_up_alt_outlined,
                      size: 13,
                      box: 24,
                      tooltip: appL10n(context).goodResponse,
                    ),
                    HubIconButton(
                      icon: Icons.thumb_down_alt_outlined,
                      size: 13,
                      box: 24,
                      tooltip: appL10n(context).badResponse,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MessageEntrance extends StatelessWidget {
  final Widget child;

  const _MessageEntrance({required this.child});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: hubMotion(context, 180),
      curve: Curves.easeOutCubic,
      builder: (context, value, animatedChild) => Opacity(
        opacity: value,
        child: Transform.translate(
          offset: Offset(0, 8 * (1 - value)),
          child: animatedChild,
        ),
      ),
      child: child,
    );
  }
}

TextStyle _mono = TextStyle(
  fontFamily: 'Liberation Mono',
  fontSize: 11.5,
  height: 1.5,
  color: HubColors.textDim,
);

/// Code shown in cards and fences: same mono face, editor text colour so the
/// token colours sit on the background they were chosen for.
TextStyle _code = TextStyle(
  fontFamily: 'Liberation Mono',
  fontSize: 11.5,
  height: 1.5,
  color: SyntaxColors.text,
);

/// Model replies are markdown; rendering it keeps lists, code fences and bold
/// readable instead of dumping asterisks into the thread.
class _HubMarkdown extends StatelessWidget {
  final String text;
  final Color color;

  const _HubMarkdown({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return MarkdownBody(
      data: text,
      selectable: true,
      builders: {'pre': _CodeFenceBuilder()},
      styleSheet: MarkdownStyleSheet(
        p: hubText(14, color: color, height: 1.6),
        h1: hubText(21, weight: FontWeight.w600, height: 1.4),
        h2: hubText(18, weight: FontWeight.w600, height: 1.4),
        h3: hubText(15.5, weight: FontWeight.w600, height: 1.4),
        strong: hubText(14, color: HubColors.text, weight: FontWeight.w600),
        em: hubText(
          14,
          color: color,
          height: 1.6,
        ).copyWith(fontStyle: FontStyle.italic),
        listBullet: hubText(14, color: color, height: 1.6),
        code: TextStyle(
          fontFamily: 'Liberation Mono',
          fontSize: 12.5,
          height: 1.5,
          color: HubColors.textBody,
          backgroundColor: HubColors.input,
        ),
        codeblockDecoration: BoxDecoration(
          color: HubColors.input,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: HubColors.border),
        ),
        codeblockPadding: const EdgeInsets.all(12),
        blockquoteDecoration: BoxDecoration(
          border: Border(left: BorderSide(color: HubColors.borderHi, width: 2)),
        ),
        blockquotePadding: const EdgeInsets.only(left: 12),
        tableBorder: TableBorder.all(color: HubColors.border),
        tableCellsPadding: const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: 5,
        ),
        tableHead: hubText(12.5, weight: FontWeight.w600),
        tableBody: hubText(12.5, color: HubColors.textBody),
        horizontalRuleDecoration: BoxDecoration(
          border: Border(top: BorderSide(color: HubColors.border)),
        ),
      ),
    );
  }
}

class _ToolChip extends StatefulWidget {
  final ToolCallRecord call;
  final bool verbose;
  final String workspace;

  const _ToolChip({
    required this.call,
    required this.verbose,
    this.workspace = '',
  });

  @override
  State<_ToolChip> createState() => _ToolChipState();
}

class _ToolChipState extends State<_ToolChip> {
  bool _open = false;

  String? _abs(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('/')) return trimmed;
    if (widget.workspace.trim().isEmpty) return null;
    return '${widget.workspace.replaceAll(RegExp(r'/+$'), '')}/$trimmed';
  }

  /// What the call produced, when the text alone isn't enough: a screenshot
  /// artifact renders as an image and a written file renders as source.
  Widget? get _preview {
    final output = widget.call.output ?? '';
    final artifact = RegExp(
      r'Artifact: (\S+\.(?:png|jpg|jpeg|gif))',
    ).firstMatch(output);
    if (artifact != null) {
      final path = _abs(artifact.group(1)!);
      final file = path == null ? null : File(path);
      if (file != null && file.existsSync()) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.file(file, width: 420, fit: BoxFit.contain),
        );
      }
    }
    const writeTools = {
      'write_file',
      'edit_file',
      'replace_file',
      'apply_patch',
    };
    if (!writeTools.contains(widget.call.name)) return null;
    final raw = (widget.call.args['path'] ?? widget.call.args['file'])
        ?.toString();
    if (raw == null) return null;
    final path = _abs(raw);
    final file = path == null ? null : File(path);
    if (file == null || !file.existsSync()) return null;
    final source = file.readAsStringSync();
    final lines = source.split('\n');
    final head = lines.take(160).join('\n');
    // Plain files come back from the tokenizer as a single span without
    // children; fall back to uncoloured text so the preview is never empty.
    final highlighted = highlightCode(
      head,
      syntaxLanguageForPath(raw),
      base: _code,
    );
    final body =
        highlighted.children ??
        <InlineSpan>[TextSpan(text: head, style: _code)];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: HubColors.input,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: HubColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$raw · ${lines.length} lines',
            style: hubText(11, color: HubColors.textFaint),
          ),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: SingleChildScrollView(
              child: SelectableText.rich(
                TextSpan(
                  style: _code,
                  children: [
                    ...body,
                    if (lines.length > 160)
                      TextSpan(
                        text: '\n… truncated',
                        style: _mono.copyWith(color: HubColors.textFaint),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final call = widget.call;
    final color = switch (call.status) {
      ToolStatus.done => HubColors.green,
      ToolStatus.failed || ToolStatus.denied => HubColors.red,
      ToolStatus.running => HubColors.amber,
      ToolStatus.proposed => HubColors.textFaint,
    };
    final icon = switch (call.name) {
      'run_command' || 'terminal' => Icons.terminal,
      'write_file' || 'replace_file' => Icons.edit_document,
      'read_file' => Icons.description_outlined,
      'search_web' => Icons.public,
      'spawn_subagent' => Icons.hub_outlined,
      'update_tasks' => Icons.checklist,
      _ => Icons.build_outlined,
    };
    // Numbers and flags are worth showing too: `a: 2` tells you more about an
    // MCP arithmetic call than an empty chip does.
    String text(Object? value) {
      if (value is String) return value.trim();
      if (value is num || value is bool) return '$value';
      return '';
    }

    final summary = call.args.entries
        .map((e) => (e.key, text(e.value)))
        .where((e) => e.$2.isNotEmpty)
        .take(1)
        .map((e) => '${e.$1}: ${e.$2}')
        .join(' ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The chip hugs its content, so the argument summary has to shrink
        // when the thread is narrowed by the side panel instead of overflowing.
        LayoutBuilder(
          builder: (context, constraints) {
            final cap = math.max(
              80.0,
              math.min(460.0, constraints.maxWidth - 210),
            );
            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () => setState(() => _open = !_open),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: HubColors.input,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: HubColors.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: 13, color: HubColors.textDim),
                      const SizedBox(width: 7),
                      Text(
                        call.name,
                        style: hubText(12, color: HubColors.textBody),
                      ),
                      if (summary.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: cap),
                          child: Text(
                            summary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: hubText(11.5, color: HubColors.textFaint),
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      // A row that only reacts to a click nobody knows about
                      // stays collapsed; the chevron is the affordance.
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: _open ? 0.5 : 0,
                        duration: const Duration(milliseconds: 140),
                        child: Icon(
                          Icons.keyboard_arrow_down,
                          size: 15,
                          color: HubColors.textDim,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        if (_open) _expanded(icon, color),
      ],
    );
  }

  String _statusLabel(ToolStatus status) => switch (status) {
    ToolStatus.done => 'completed',
    ToolStatus.failed => 'failed',
    ToolStatus.denied => 'denied',
    ToolStatus.running => 'running',
    ToolStatus.proposed => 'awaiting approval',
  };

  /// The call body, dressed the way an editor shows a shell session: a title
  /// bar with the tool name and status, then the command or arguments.
  Widget _expanded(IconData icon, Color color) {
    final call = widget.call;
    final output = (call.output ?? '').trim();
    return Container(
      margin: const EdgeInsets.only(top: 6, left: 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: HubColors.input,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: HubColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: HubColors.input,
            padding: const EdgeInsets.fromLTRB(10, 5, 5, 5),
            child: Row(
              children: [
                Icon(icon, size: 12, color: HubColors.textDim),
                const SizedBox(width: 6),
                Text(
                  call.name,
                  style: hubText(
                    11.5,
                    color: HubColors.textBody,
                    weight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _statusLabel(call.status),
                  style: hubText(11, color: color),
                ),
                const Spacer(),
                HubIconButton(
                  icon: Icons.content_copy,
                  size: 12,
                  box: 22,
                  tooltip: output.isEmpty
                      ? appL10n(context).copyArguments
                      : appL10n(context).copyOutput,
                  onTap: () {
                    final text = output.isEmpty
                        ? call.args.entries
                              .map((e) => '${e.key}: ${e.value}')
                              .join('\n')
                        : call.output!.trimRight();
                    Clipboard.setData(ClipboardData(text: text));
                  },
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _commandBlock(),
                if (_preview != null) ...[const SizedBox(height: 9), _preview!],
                if (output.isNotEmpty) ...[
                  const SizedBox(height: 9),
                  _outputBlock(),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The shell command with a prompt glyph, or the raw arguments for tools
  /// that are not shell runs.
  Widget _commandBlock() {
    final call = widget.call;
    final shell = call.name == 'run_command' || call.name == 'terminal';
    final command = call.args['CommandLine']?.toString() ?? '';
    final cwd = call.args['Cwd']?.toString() ?? '';
    // Edited text is source code; colour it as the file it belongs to.
    final path = (call.args['path'] ?? call.args['file'])?.toString() ?? '';
    final language = path.isEmpty
        ? SyntaxLanguage.plain
        : syntaxLanguageForPath(path);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: HubColors.input,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: HubColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (shell && command.trim().isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(r'$ ', style: _mono.copyWith(color: HubColors.green)),
                Expanded(
                  child: SelectableText.rich(
                    highlightCode(command, SyntaxLanguage.shell, base: _code),
                  ),
                ),
              ],
            )
          else
            for (final entry in call.args.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${entry.key}  ',
                        style: _mono.copyWith(color: HubColors.textFaint),
                      ),
                      highlightCode('${entry.value}', language, base: _code),
                    ],
                  ),
                ),
              ),
          if (shell && cwd.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                'cwd  $cwd',
                style: _mono.copyWith(color: HubColors.textFaint),
              ),
            ),
        ],
      ),
    );
  }

  Widget _outputBlock() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'OUTPUT',
          style: hubText(
            10,
            color: HubColors.textFaint,
            weight: FontWeight.w600,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: HubColors.input,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: HubColors.border),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: SingleChildScrollView(
              child: SelectableText(
                widget.call.output!.trimRight(),
                style: _mono.copyWith(
                  color:
                      widget.call.status == ToolStatus.failed ||
                          widget.call.status == ToolStatus.denied
                      ? HubColors.red
                      : HubColors.textBody,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class HubComposer extends StatefulWidget {
  final AppState state;
  final bool showProjectChip;
  final void Function(int tab)? onOpenSettings;

  const HubComposer({
    super.key,
    required this.state,
    required this.showProjectChip,
    this.onOpenSettings,
  });

  @override
  State<HubComposer> createState() => _HubComposerState();
}

class _HubComposerState extends State<HubComposer> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  bool _plusOpen = false;
  bool _modelOpen = false;
  bool _modelFocused = false;
  bool _projectFocused = false;
  final FocusNode _modelChipFocus = FocusNode(debugLabel: 'model-chip');
  bool _projectOpen = false;
  final GlobalKey _composerKey = GlobalKey();
  OverlayEntry? _menuEntry;
  final List<String> _attachedPaths = [];
  List<String> _mentionFiles = const [];
  bool _mentionFilesLoaded = false;
  bool _mentionFilesLoading = false;
  bool _mentionDismissed = false;
  String? _lastDialogDir;

  int _draftRevision = 0;

  @override
  void initState() {
    super.initState();
    _draftRevision = widget.state.pendingComposerRevision;
    widget.state.addListener(_onStateChanged);
    // Onboarding's sample task lands here once; it is a draft, not a sent
    // prompt, so the user still chooses when to run it.
    final seed = widget.state.takeSeededPrompt();
    if (seed.isNotEmpty) {
      _controller.text = seed;
      _controller.selection = TextSelection.collapsed(
        offset: _controller.text.length,
      );
    }
  }

  void _onStateChanged() => _syncPendingDraft();

  void _syncPendingDraft() {
    final state = widget.state;
    if (state.pendingComposerRevision == _draftRevision) return;
    _draftRevision = state.pendingComposerRevision;
    final text = state.pendingComposerText;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller.text = text;
      _controller.selection = TextSelection.collapsed(
        offset: _controller.text.length,
      );
      _focus.requestFocus();
      setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant HubComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPendingDraft();
  }

  @override
  void dispose() {
    _menuEntry?.remove();
    _menuEntry?.dispose();
    _menuEntry = null;
    widget.state.removeListener(_onStateChanged);
    _controller.dispose();
    _focus.dispose();
    _modelChipFocus.dispose();
    super.dispose();
  }

  bool get _slashOpen =>
      _controller.text.startsWith('/') && !_controller.text.contains(' ');

  bool get _mentionOpen {
    if (_mentionDismissed) return false;
    final text = _controller.text;
    if (text.isEmpty) return false;
    final at = text.lastIndexOf('@');
    if (at < 0) return false;
    return !text.substring(at).contains(' ') || text.endsWith('@');
  }

  String get _slashQuery =>
      _slashOpen ? _controller.text.substring(1).toLowerCase() : '';

  String get _mentionQuery {
    final at = _controller.text.lastIndexOf('@');
    return at < 0 ? '' : _controller.text.substring(at + 1).toLowerCase();
  }

  double get _menuBottom => 33;

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || widget.state.streaming) return;
    final attached = List<String>.from(_attachedPaths);
    _controller.clear();
    _attachedPaths.clear();
    setState(() {});
    final prompt = await _promptWithContext(text, attached);
    if (!mounted) return;
    unawaited(widget.state.send(prompt));
  }

  Future<String> _promptWithContext(String text, List<String> attached) async {
    if (attached.isEmpty) return text;
    final buffer = StringBuffer(text);
    final root = widget.state.settings.workspacePath.trim();
    for (final raw in attached) {
      final path = raw.trim();
      if (path.isEmpty) continue;
      try {
        if (widget.state.fs.isRemote) {
          final read = await widget.state.fs.read(path, maxBytes: 200000);
          final content = read.text;
          if (content == null) continue;
          buffer.write(
            '\n\nFile: $path\n```\n${_clipAttachment(content)}\n```',
          );
          continue;
        }
        final looksAbsolute =
            path.startsWith('/') ||
            path.startsWith(r'\\') ||
            RegExp(r'^[A-Za-z]:').hasMatch(path);
        final resolved = looksAbsolute || root.isEmpty ? path : '$root/$path';
        final file = File(resolved);
        if (await file.exists()) {
          final content = await file.readAsString();
          buffer.write(
            '\n\nFile: $path\n```\n${_clipAttachment(content)}\n```',
          );
          continue;
        }
        final dir = Directory(resolved);
        if (await dir.exists()) {
          final entries = <String>[];
          await for (final entity in dir.list().take(80)) {
            final name = entity.path
                .replaceAll('\\', '/')
                .split('/')
                .where((part) => part.isNotEmpty)
                .last;
            entries.add(entity is Directory ? '$name/' : name);
          }
          entries.sort();
          buffer.write(
            '\n\nFolder: $path\nFiles:\n'
            '${entries.map((e) => '- $e').join('\n')}',
          );
        }
      } catch (_) {
        // Unreadable context is skipped rather than blocking the prompt.
      }
    }
    return buffer.toString();
  }

  String _clipAttachment(String content) => content.length <= 20000
      ? content
      : '${content.substring(0, 20000)}\n... truncated';

  void _closeMenus() {
    setState(() {
      _plusOpen = false;
      _modelOpen = false;
      _projectOpen = false;
    });
  }

  String get _dialogStartDir {
    final candidates = <String>[
      if (_lastDialogDir != null) _lastDialogDir!,
      widget.state.settings.workspacePath.trim(),
      Platform.environment['USERPROFILE'] ?? '',
    ];
    for (final candidate in candidates) {
      if (candidate.isNotEmpty && Directory(candidate).existsSync()) {
        return candidate;
      }
    }
    return '';
  }

  Future<void> _pickFiles() async {
    _closeMenus();
    String? path;
    if (NativeDialog.supportsFilePicker) {
      path = await NativeDialog.pickFile(
        title: 'Open',
        initialDirectory: _dialogStartDir,
      );
    } else if (mounted) {
      path = await showDialog<String>(
        context: context,
        builder: (_) => _AttachDialog(state: widget.state),
      );
    }
    if (!mounted) return;
    final clean = path?.trim() ?? '';
    if (clean.isEmpty) return;
    final parent = File(clean).parent.path;
    if (Directory(parent).existsSync()) _lastDialogDir = parent;
    setState(() {
      if (!_attachedPaths.contains(clean)) _attachedPaths.add(clean);
    });
  }

  Future<void> _pickFolder() async {
    _closeMenus();
    String? folder;
    if (NativeDialog.supportsFolderPicker) {
      folder = await NativeDialog.pickFolder(
        title: 'Open workspace',
        initialDirectory: _dialogStartDir,
        confirmLabel: 'Select Folder',
      );
    } else if (mounted) {
      folder = await showDialog<String>(
        context: context,
        builder: (_) => const SizedBox.shrink(),
      );
    }
    if (!mounted) return;
    final clean = folder?.trim() ?? '';
    if (clean.isEmpty) return;
    final parts = clean
        .replaceAll('\\', '/')
        .split('/')
        .where((part) => part.isNotEmpty)
        .toList();
    final name = parts.isEmpty ? clean : parts.last;
    final text = _controller.text;
    final selection = _controller.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final insert = '@$name ';
    _controller.value = TextEditingValue(
      text: '${text.substring(0, start)}$insert${text.substring(end)}',
      selection: TextSelection.collapsed(offset: start + insert.length),
    );
    _focus.requestFocus();
    if (Directory(clean).existsSync()) _lastDialogDir = clean;
    setState(() {});
  }

  void _startMention() {
    final text = _controller.text;
    final selection = _controller.selection;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final next = '${text.substring(0, start)}@${text.substring(end)}';
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + 1),
    );
    _focus.requestFocus();
    _mentionDismissed = false;
    _closeMenus();
    setState(() {});
  }

  void _dismissMention() {
    if (!mounted) return;
    if (_mentionDismissed) return;
    setState(() => _mentionDismissed = true);
  }

  void _insertMention(String path) {
    final text = _controller.text;
    final selection = _controller.selection;
    final cursor = selection.isValid ? selection.start : text.length;
    final at = cursor > 0 ? text.lastIndexOf('@', cursor - 1) : -1;
    if (at < 0) return;
    final next = '${text.substring(0, at)}@$path ${text.substring(cursor)}';
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: at + path.length + 2),
    );
    _focus.requestFocus();
    _mentionDismissed = false;
    setState(() {});
  }

  void _ensureMentionFiles() {
    if (_mentionFilesLoaded || _mentionFilesLoading) return;
    if (widget.state.settings.workspacePath.trim().isEmpty) {
      _mentionFilesLoaded = true;
      return;
    }
    _mentionFilesLoading = true;
    widget.state.fs
        .files(limit: 200)
        .then(
          (files) {
            if (!mounted) return;
            setState(() {
              _mentionFiles = files;
              _mentionFilesLoaded = true;
              _mentionFilesLoading = false;
            });
          },
          onError: (_) {
            if (!mounted) return;
            setState(() {
              _mentionFilesLoaded = true;
              _mentionFilesLoading = false;
            });
          },
        );
  }

  void _insertCommand(String name) {
    _controller.text = '/$name ';
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
    _focus.requestFocus();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final inner = _inputBox(state);
    _scheduleMenuOverlaySync();
    if (_mentionOpen && !_mentionFilesLoaded && !_mentionFilesLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureMentionFiles();
      });
    }
    return Stack(
      key: _composerKey,
      clipBehavior: Clip.none,
      children: [
        widget.showProjectChip
            ? Container(
                padding: const EdgeInsets.fromLTRB(9, 15, 9, 4),
                decoration: BoxDecoration(
                  color: HubColors.input,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: HubColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(7, 0, 7, 14),
                      child: Row(
                        children: [
                          _projectChip(
                            _projectLabel(state),
                            icon: Icons.widgets_outlined,
                            onTap: () {
                              final open = !_projectOpen;
                              _closeMenus();
                              setState(() => _projectOpen = open);
                            },
                          ),
                        ],
                      ),
                    ),
                    inner,
                  ],
                ),
              )
            : inner,
      ],
    );
  }

  void _scheduleMenuOverlaySync() {
    final hasMenu =
        _plusOpen || _modelOpen || _projectOpen || _slashOpen || _mentionOpen;
    if (!hasMenu && _menuEntry == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final open =
          _plusOpen || _modelOpen || _projectOpen || _slashOpen || _mentionOpen;
      if (open) {
        if (_menuEntry == null) {
          _menuEntry = OverlayEntry(builder: _buildMenuOverlay);
          Overlay.of(context, rootOverlay: true).insert(_menuEntry!);
        } else {
          _menuEntry!.markNeedsBuild();
        }
      } else if (_menuEntry != null) {
        _menuEntry!.remove();
        _menuEntry!.dispose();
        _menuEntry = null;
      }
    });
  }

  Widget _buildMenuOverlay(BuildContext overlayContext) {
    final box = _composerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return const SizedBox.shrink();
    final overlay = Overlay.of(context, rootOverlay: true);
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    if (overlayBox == null || !overlayBox.hasSize) {
      return const SizedBox.shrink();
    }
    final origin = box.localToGlobal(Offset.zero, ancestor: overlayBox);
    final screen = overlayBox.size;
    final bottom = screen.height - (origin.dy + box.size.height) + _menuBottom;
    Widget? menu;
    double offset = 0;
    double width = box.size.width;
    var barrier = true;
    if (_projectOpen) {
      offset = 6;
      width = 272;
      menu = _projectMenu();
    } else if (_modelOpen) {
      offset = 34;
      width = 292;
      menu = _modelMenu();
    } else if (_plusOpen) {
      offset = 6;
      width = 158;
      menu = _plusMenu();
    } else if (_mentionOpen && !_slashOpen) {
      width = math.min(box.size.width, 380);
      menu = TapRegion(
        onTapOutside: (_) => _dismissMention(),
        child: _mentionMenu(),
      );
      barrier = false;
    } else if (_slashOpen) {
      width = box.size.width;
      menu = _slashMenu();
      barrier = false;
    }
    if (menu == null) return const SizedBox.shrink();
    return SizedBox(
      width: screen.width,
      height: screen.height,
      child: Stack(
        children: [
          if (barrier)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _closeMenus,
              ),
            ),
          Positioned(
            left: origin.dx + offset,
            bottom: bottom,
            width: width,
            child: Material(type: MaterialType.transparency, child: menu),
          ),
        ],
      ),
    );
  }

  String _projectLabel(AppState state) {
    final project = state.activeProject;
    if (project != null) return project.name;
    final path = state.settings.workspacePath.trim();
    if (path.isEmpty) return 'No Project';
    final clean = path.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    final slash = clean.lastIndexOf('/');
    return slash >= 0 && slash < clean.length - 1
        ? clean.substring(slash + 1)
        : clean;
  }

  Widget _inputBox(AppState state) {
    final text = _controller.text;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 10, 2, 6),
      decoration: BoxDecoration(
        color: HubColors.input,
        borderRadius: BorderRadius.circular(widget.showProjectChip ? 12 : 16),
        border: Border.all(color: HubColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_attachedPaths.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < _attachedPaths.length; i++)
                    _attachmentChip(_attachedPaths[i], i),
                ],
              ),
            ),
          Shortcuts(
            shortcuts: const {
              SingleActivator(LogicalKeyboardKey.enter): _SendIntent(),
            },
            child: Actions(
              actions: {
                _SendIntent: CallbackAction<_SendIntent>(
                  onInvoke: (_) {
                    _send();
                    return null;
                  },
                ),
              },
              child: Semantics(
                label: appL10n(context).messageToAgent,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 5, left: 2),
                      child: Icon(
                        Icons.auto_awesome,
                        size: 15,
                        color: HubColors.accent,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        focusNode: _focus,
                        maxLines: 8,
                        minLines: 1,
                        style: hubText(14, color: HubColors.textBody),
                        cursorColor: HubColors.text,
                        cursorWidth: 1.5,
                        onChanged: (_) {
                          applyArrowAutocorrect(_controller);
                          if (_mentionDismissed) _mentionDismissed = false;
                          setState(() {});
                        },
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: false,
                          hintText: appL10n(context).composerHint,
                          hintStyle: hubText(14, color: HubColors.textFaint),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              HubIconButton(
                icon: Icons.add,
                box: 24,
                size: 16,
                color: HubColors.textDim,
                tooltip: appL10n(context).addContext,
                onTap: () {
                  final open = !_plusOpen;
                  _closeMenus();
                  setState(() => _plusOpen = open);
                },
              ),
              const SizedBox(width: 2),
              _modelChip(state),
              const Spacer(),
              if (state.streaming)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: GestureDetector(
                    onTap: state.stop,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: HubColors.cardHi,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.stop,
                        size: 13,
                        color: HubColors.textBody,
                      ),
                    ),
                  ),
                )
              else
                GestureDetector(
                  onTap: _send,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: text.trim().isEmpty
                          ? HubColors.cardHi
                          : HubColors.accent,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.arrow_forward,
                      size: 15,
                      color: text.trim().isEmpty
                          ? HubColors.textFaint
                          : Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _attachmentChip(String path, int index) {
    final clean = path.replaceAll('\\', '/');
    final parts = clean.split('/').where((part) => part.isNotEmpty).toList();
    final base = parts.isEmpty ? clean : parts.last;
    final dot = base.lastIndexOf('.');
    final hasExt = dot > 0 && dot < base.length - 1;
    final ext = hasExt ? base.substring(dot + 1).toUpperCase() : 'FILE';
    final badge = ext.length > 3 ? ext.substring(0, 3) : ext;
    final name = hasExt ? base.substring(0, dot) : base;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          constraints: const BoxConstraints(maxWidth: 220),
          margin: const EdgeInsets.only(top: 4, right: 4),
          padding: const EdgeInsets.fromLTRB(5, 4, 10, 4),
          decoration: BoxDecoration(
            color: HubColors.cardHi,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: HubColors.borderHi),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: HubColors.selected,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  badge,
                  style: hubText(
                    9,
                    weight: FontWeight.w600,
                    color: HubColors.textBody,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: hubText(12.5, color: HubColors.textBody),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          top: 0,
          right: 0,
          child: GestureDetector(
            onTap: () => setState(() => _attachedPaths.removeAt(index)),
            child: Container(
              width: 16,
              height: 16,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: HubColors.menu,
                shape: BoxShape.circle,
                border: Border.all(color: HubColors.borderHi),
              ),
              child: Icon(Icons.close, size: 10, color: HubColors.textDim),
            ),
          ),
        ),
      ],
    );
  }

  Widget _projectChip(
    String label, {
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowFocusHighlight: (value) => setState(() => _projectFocused = value),
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            onTap();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        label: appL10n(context).projectSemantics(label),
        child: GestureDetector(
          onTap: onTap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: _projectFocused
                      ? HubColors.accent
                      : Colors.transparent,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 14, color: HubColors.textDim),
                    const SizedBox(width: 5),
                  ],
                  Text(label, style: hubText(13, color: HubColors.textBody)),
                  const SizedBox(width: 4),
                  Icon(Icons.expand_more, size: 14, color: HubColors.textDim),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _toggleModelMenu() {
    final open = !_modelOpen;
    _closeMenus();
    setState(() => _modelOpen = open);
  }

  Widget _modelChip(AppState state) {
    return FocusableActionDetector(
      key: const ValueKey('hub-model-chip'),
      focusNode: _modelChipFocus,
      mouseCursor: SystemMouseCursors.click,
      onShowFocusHighlight: (value) => setState(() => _modelFocused = value),
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _toggleModelMenu();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        label: appL10n(
          context,
        ).modelSemantics(modelQualifiedName(state.selectedModel)),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: _toggleModelMenu,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(4),
                border: Border.all(
                  color: _modelFocused ? HubColors.accent : Colors.transparent,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.auto_awesome, size: 14, color: HubColors.accent),
                  const SizedBox(width: 6),
                  Text(
                    '${modelProviderName(state.selectedModel)}/',
                    style: hubText(12, color: HubColors.textFaint),
                  ),
                  Flexible(
                    child: Text(
                      state.selectedModel.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hubText(13, color: HubColors.textDim),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Icon(Icons.expand_more, size: 14, color: HubColors.textFaint),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _menuItem(
    IconData? icon,
    String label,
    VoidCallback onTap, {
    Widget? trailing,
    bool selected = false,
    bool disabled = false,
    Color? color,
  }) {
    return HubRow(
      icon: icon,
      label: label,
      height: 32,
      disabled: disabled,
      color: color,
      selected: selected,
      onTap: disabled ? null : onTap,
      trailingWidget: trailing,
    );
  }

  Widget _slashMenu() {
    final items = _slashCommands
        .where(
          (c) =>
              _slashQuery.isEmpty ||
              c.$1.contains(_slashQuery) ||
              c.$2.toLowerCase().contains(_slashQuery),
        )
        .toList();
    if (items.isEmpty) return const SizedBox.shrink();
    return HubMenu(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 292),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: [
            for (final item in items)
              _menuItem(
                _iconFor(item.$3),
                item.$1,
                () => _insertCommand(item.$1),
                trailing: Text(
                  item.$2,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: hubText(12, color: HubColors.textFaint),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _mentionMenu() {
    final query = _mentionQuery;
    final files = _mentionFiles
        .where((path) => query.isEmpty || path.toLowerCase().contains(query))
        .take(10)
        .toList();
    final hasWorkspace = widget.state.settings.workspacePath.trim().isNotEmpty;
    return HubMenu(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 196),
        child: files.isEmpty
            ? Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Text(
                  hasWorkspace
                      ? 'No matching workspace files.'
                      : 'Set a workspace to mention files.',
                  style: hubText(12, color: HubColors.textFaint),
                ),
              )
            : ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  for (final path in files)
                    _menuItem(
                      Icons.insert_drive_file_outlined,
                      path,
                      () => _insertMention(path),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _plusMenu() {
    return HubMenu(
      width: 158,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          HubMenuHeader(appL10n(context).addContextMenu),
          _menuItem(Icons.attach_file, appL10n(context).filesLabel, _pickFiles),
          _menuItem(
            Icons.folder_outlined,
            appL10n(context).folderLabel,
            _pickFolder,
          ),
          _menuItem(
            Icons.alternate_email,
            appL10n(context).mentionsLabel,
            _startMention,
          ),
          _menuItem(Icons.bolt_outlined, appL10n(context).actionsLabel, () {
            final text = _controller.text;
            final selection = _controller.selection;
            final start = selection.isValid ? selection.start : text.length;
            final end = selection.isValid ? selection.end : text.length;
            _controller.value = TextEditingValue(
              text: '${text.substring(0, start)}/${text.substring(end)}',
              selection: TextSelection.collapsed(offset: start + 1),
            );
            _focus.requestFocus();
            _closeMenus();
            setState(() {});
          }),
        ],
      ),
    );
  }

  Widget _modelMenu() {
    final state = widget.state;
    final models = state.models;
    return HubMenu(
      width: 292,
      child: StatefulBuilder(
        builder: (context, setMenu) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            HubMenuHeader(
              appL10n(context).modelLabel,
              trailing: HubIconButton(
                icon: Icons.refresh,
                size: 13,
                box: 22,
                tooltip: appL10n(context).refreshModels,
                onTap: () => state.refreshModels(),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  for (final model in models)
                    _ModelMenuRow(
                      model: model,
                      selected: state.selectedModel.label == model.label,
                      onTap: () {
                        state.selectModel(model);
                        setMenu(() {});
                        setState(() => _modelOpen = false);
                      },
                    ),
                ],
              ),
            ),
            const HubMenuDivider(),
            _menuItem(
              Icons.open_in_new,
              appL10n(context).viewUsage,
              () {
                setState(() => _modelOpen = false);
                widget.onOpenSettings?.call(3);
              },
              trailing: Icon(
                Icons.chevron_right,
                size: 14,
                color: HubColors.textFaint,
              ),
            ),
            _menuItem(
              Icons.key_outlined,
              appL10n(context).setApiKey,
              () {
                setState(() => _modelOpen = false);
                unawaited(_setApiKey());
              },
              trailing: _apiKeyMissing(state)
                  ? Text(
                      appL10n(context).missingLabel,
                      style: hubText(11, color: HubColors.red),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  bool _apiKeyMissing(AppState state) => !state.hasApiKey(state.selectedModel);

  Future<void> _setApiKey() async {
    final state = widget.state;
    final gemini = state.selectedModel.provider == 'gemini';
    final endpoint =
        state.selectedModel.baseUrl ?? state.settings.openaiBaseUrl;
    final value = await HubApiKeyDialog.show(
      context,
      title: gemini ? 'Gemini API key' : 'OpenAI-compatible API key',
      subtitle: gemini
          ? 'Used for ${state.selectedModel.label}. Saved for this model only.'
          : 'Used for ${state.selectedModel.label} at '
                '${endpoint.isEmpty ? 'the configured base URL' : endpoint}. '
                'Saved for this model only.',
      current: state.settings.modelApiKeys[state.selectedModel.label] ?? '',
    );
    if (value == null) return;
    state.setModelApiKey(state.selectedModel.label, value);
    unawaited(state.refreshModels());
  }

  Widget _projectMenu() {
    final state = widget.state;
    final project = state.activeProject;
    return HubMenu(
      width: 272,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          HubMenuHeader(appL10n(context).projectLabel),
          _menuItem(Icons.computer, appL10n(context).thisComputer, () {
            state.clearActiveProject();
            setState(() => _projectOpen = false);
          }, selected: project == null && state.settings.workspacePath.isEmpty),
          for (final item in state.projects)
            _menuItem(
              item.archived
                  ? Icons.inventory_2_outlined
                  : Icons.folder_outlined,
              item.name,
              () {
                state.selectProject(item.id);
                setState(() => _projectOpen = false);
              },
              selected: item.id == state.settings.activeProjectId,
            ),
          const HubMenuDivider(),
          _menuItem(Icons.add, appL10n(context).openFolderEllipsis, () async {
            setState(() => _projectOpen = false);
            final folder = await showDialog<String>(
              context: context,
              builder: (context) => _FolderDialog(state: state),
            );
            if (folder != null && folder.trim().isNotEmpty) {
              state.addProject('', folder.trim());
            }
          }),
        ],
      ),
    );
  }

  IconData _iconFor(String materialName) => switch (materialName) {
    'bug_report' => Icons.bug_report_outlined,
    'rocket_launch' => Icons.rocket_launch_outlined,
    'groups' => Icons.groups_outlined,
    'rate_review' => Icons.rate_review_outlined,
    'account_tree' => Icons.account_tree_outlined,
    'hub' => Icons.hub_outlined,
    'speed' => Icons.speed_outlined,
    'local_fire_department' => Icons.local_fire_department_outlined,
    _ => Icons.bolt_outlined,
  };
}

class _SendIntent extends Intent {
  const _SendIntent();
}

class _AttachDialog extends StatefulWidget {
  final AppState state;

  const _AttachDialog({required this.state});

  @override
  State<_AttachDialog> createState() => _AttachDialogState();
}

class _AttachDialogState extends State<_AttachDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return HubDialog(
      title: appL10n(context).addContext,
      subtitle: appL10n(context).addContextDialogSubtitle,
      children: [
        TextField(
          controller: _controller,
          autofocus: true,
          style: hubText(13),
          decoration: InputDecoration(
            hintText: appL10n(context).pathToFileHint,
            hintStyle: hubText(12.5, color: HubColors.textFaint),
            filled: true,
            fillColor: HubColors.input,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: HubColors.borderHi),
            ),
          ),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
      ],
      actions: [
        HubGhostButton(
          label: appL10n(context).cancel,
          onTap: () => Navigator.of(context).pop(),
        ),
        HubPrimaryButton(
          label: appL10n(context).addLabel,
          onTap: () => Navigator.of(context).pop(_controller.text),
        ),
      ],
    );
  }
}

class _FolderDialog extends StatefulWidget {
  final AppState state;

  const _FolderDialog({required this.state});

  @override
  State<_FolderDialog> createState() => _FolderDialogState();
}

class _FolderDialogState extends State<_FolderDialog> {
  final _controller = TextEditingController();
  String _cwd = '';
  List<String> _folders = const [];

  @override
  void initState() {
    super.initState();
    _cwd = widget.state.settings.workspacePath.trim();
    if (_cwd.isEmpty) _cwd = Directory.current.path;
    _controller.text = _cwd;
    _list();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _list() {
    final folders = <String>[];
    try {
      for (final entry in Directory(_cwd).listSync()) {
        if (entry is Directory) folders.add(entry.path.split('/').last);
      }
    } catch (_) {}
    folders.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    setState(() => _folders = folders);
  }

  Future<void> _open(String path) async {
    if (path.trim().isEmpty) return;
    setState(() {
      _cwd = path.trim();
      _controller.text = _cwd;
    });
    _list();
  }

  void _enter(String name) {
    final base = _cwd.endsWith('/') ? _cwd : '$_cwd/';
    _open('$base$name');
  }

  void _up() {
    final parent = Directory(_cwd).parent.path;
    if (parent != _cwd) _open(parent);
  }

  @override
  Widget build(BuildContext context) {
    return HubDialog(
      title: appL10n(context).openFolderTitle,
      subtitle: appL10n(context).openFolderSubtitle,
      width: 620,
      children: [
        TextField(
          controller: _controller,
          autofocus: true,
          style: hubText(13),
          decoration: InputDecoration(
            hintText: '/home/you/project',
            hintStyle: hubText(12.5, color: HubColors.textFaint),
            filled: true,
            fillColor: HubColors.input,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: HubColors.borderHi),
            ),
          ),
          onSubmitted: _open,
        ),
        const SizedBox(height: 10),
        Container(
          height: 214,
          decoration: BoxDecoration(
            color: HubColors.canvas,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: HubColors.border),
          ),
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 4),
            children: [
              _folderRow(Icons.arrow_upward, '..', _up),
              for (final folder in _folders)
                _folderRow(Icons.folder_outlined, folder, () => _enter(folder)),
            ],
          ),
        ),
      ],
      actions: [
        HubGhostButton(
          label: appL10n(context).cancel,
          onTap: () => Navigator.of(context).pop(),
        ),
        HubPrimaryButton(
          label: appL10n(context).openLabel,
          onTap: () => Navigator.of(context).pop(_controller.text.trim()),
        ),
      ],
    );
  }

  Widget _folderRow(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 14, color: HubColors.textDim),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: hubText(12.5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Renders a fenced or indented markdown code block with a language label, a
/// copy button and syntax colours, instead of one flat grey slab.
class _CodeFenceBuilder extends MarkdownElementBuilder {
  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? fallbackStyle,
  ) {
    String? className;
    for (final child in element.children ?? const <md.Node>[]) {
      if (child is md.Element && child.tag == 'code') {
        className = child.attributes['class'];
        break;
      }
    }
    final code = element.textContent.replaceFirst(RegExp(r'\n$'), '');
    if (code.trim().isEmpty) return null;
    return _CodeFence(
      code: code,
      language: className == null
          ? SyntaxLanguage.plain
          : syntaxLanguageForName(className),
    );
  }
}

class _CodeFence extends StatelessWidget {
  final String code;
  final SyntaxLanguage language;

  const _CodeFence({required this.code, required this.language});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: HubColors.input,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: HubColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: HubColors.input,
            padding: const EdgeInsets.fromLTRB(12, 3, 4, 3),
            child: Row(
              children: [
                Text(
                  language.label,
                  style: hubText(
                    10.5,
                    color: HubColors.textFaint,
                    letterSpacing: 0.6,
                  ),
                ),
                const Spacer(),
                HubIconButton(
                  icon: Icons.content_copy,
                  size: 12,
                  box: 22,
                  tooltip: appL10n(context).copyCode,
                  onTap: () => Clipboard.setData(ClipboardData(text: code)),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: SelectableText.rich(
              highlightCode(code, language, base: _code),
            ),
          ),
        ],
      ),
    );
  }
}

/// Model picker row with the provider name shown on the left as
/// `Provider/model`.
class _ModelMenuRow extends StatefulWidget {
  final ModelInfo model;
  final bool selected;
  final VoidCallback onTap;

  const _ModelMenuRow({
    required this.model,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_ModelMenuRow> createState() => _ModelMenuRowState();
}

class _ModelMenuRowState extends State<_ModelMenuRow> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final motion = hubMotion(context, 120);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        child: AnimatedContainer(
          duration: motion,
          curve: Curves.easeOut,
          height: 32,
          margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: _pressed || widget.selected
                ? HubColors.selected
                : (_hover ? HubColors.hover : Colors.transparent),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Text(
                '${modelProviderName(widget.model)}/',
                style: hubText(11.5, color: HubColors.textFaint),
              ),
              Expanded(
                child: Text(
                  widget.model.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: hubText(13.5, color: HubColors.textBody),
                ),
              ),
              if (widget.selected)
                Icon(Icons.check, size: 14, color: HubColors.textBody),
            ],
          ),
        ),
      ),
    );
  }
}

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
import '../../core/services/output_links.dart';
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

  /// Opens a file path from model output in the side-panel viewer.
  final ValueChanged<String>? onOpenFile;

  const HubHome({
    super.key,
    required this.state,
    required this.conversationMode,
    this.onOpenSettings,
    this.onOpenFile,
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
    final emptyHome = !hasMessages && !blankConversation;
    final content = Column(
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
                ? _Thread(
                    key: const ValueKey('thread'),
                    state: state,
                    onOpenFile: onOpenFile,
                  )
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
    if (!emptyHome) return content;
    return Stack(
      fit: StackFit.expand,
      children: [
        const Positioned.fill(child: StarField()),
        content,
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
    return Align(
      alignment: const Alignment(0, -0.28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          HubMark(size: 68, color: HubColors.textFaint.withValues(alpha: 0.35)),
          const SizedBox(height: 22),
          Text(
            greeting,
            textAlign: TextAlign.center,
            style: hubText(22, color: HubColors.text, letterSpacing: -0.2),
          ),
        ],
      ),
    );
  }
}

class _Thread extends StatefulWidget {
  final AppState state;
  final ValueChanged<String>? onOpenFile;

  const _Thread({super.key, required this.state, this.onOpenFile});

  @override
  State<_Thread> createState() => _ThreadState();
}

class _ThreadState extends State<_Thread> {
  final _scroll = ScrollController();
  int _lastCount = 0;
  String _lastTail = '';
  bool _canScrollUp = false;
  bool _canScrollDown = false;
  Timer? _holdTimer;
  int _holdDirection = 0;
  int _holdElapsedMs = 0;
  bool _holdReleased = false;
  static const int _holdMinMs = 400;
  static const int _holdTickMs = 16;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_syncScrollButtons);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jump();
      _syncScrollButtons();
    });
  }

  @override
  void dispose() {
    _stopHold();
    _scroll.removeListener(_syncScrollButtons);
    _scroll.dispose();
    super.dispose();
  }

  void _jump() {
    if (!_scroll.hasClients) return;
    _scroll.jumpTo(_scroll.position.maxScrollExtent);
    _syncScrollButtons();
  }

  void _syncScrollButtons() {
    if (!mounted) return;
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) {
      if (_canScrollUp || _canScrollDown) {
        setState(() {
          _canScrollUp = false;
          _canScrollDown = false;
        });
      }
      return;
    }
    final position = _scroll.position;
    final up = position.pixels > 0.5;
    final down = position.pixels < position.maxScrollExtent - 0.5;
    if (up != _canScrollUp || down != _canScrollDown) {
      setState(() {
        _canScrollUp = up;
        _canScrollDown = down;
      });
    }
  }

  /// Pressing an arrow starts a continuous scroll loop. Releasing early still
  /// glides for [_holdMinMs] so a quick click scrolls smoothly, while holding
  /// keeps moving (and accelerates) until release or the end of the thread.
  void _startHold(int direction) {
    _stopHold();
    if (!_scroll.hasClients) return;
    _holdDirection = direction;
    _holdElapsedMs = 0;
    _holdReleased = false;
    _holdTimer = Timer.periodic(
      const Duration(milliseconds: _holdTickMs),
      (_) => _holdTick(),
    );
  }

  void _holdTick() {
    if (!mounted || !_scroll.hasClients || _holdDirection == 0) {
      _stopHold();
      return;
    }
    _holdElapsedMs += _holdTickMs;
    if (_holdReleased && _holdElapsedMs >= _holdMinMs) {
      _stopHold();
      return;
    }
    final position = _scroll.position;
    if (!position.hasContentDimensions) return;
    final speed = _holdElapsedMs < 220 ? 320.0 : 520.0;
    final delta = speed * (_holdTickMs / 1000) * _holdDirection;
    final target = (position.pixels + delta).clamp(
      0.0,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < 0.01) {
      _stopHold();
      return;
    }
    _scroll.jumpTo(target);
    if (target <= 0.5 || target >= position.maxScrollExtent - 0.5) {
      _stopHold();
    }
  }

  void _endHold() {
    if (_holdDirection == 0) return;
    _holdReleased = true;
    if (_holdElapsedMs >= _holdMinMs) _stopHold();
  }

  void _stopHold() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _holdDirection = 0;
    _holdElapsedMs = 0;
    _holdReleased = false;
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
    // the step group; showing the raw transcript row as a message reads like
    // the assistant is pasting command output into the chat.
    final indexed = <(int, ChatMessage)>[];
    for (var i = 0; i < all.length; i++) {
      if (all[i].role != ChatRole.tool) indexed.add((i, all[i]));
    }
    // Collapse each agent turn into one activity block: intermediate rounds
    // (tool calls / thinking with no answer) plus the final answer belong to
    // the same "Worked for 12s" group in the original desktop UI.
    final items = <Object>[];
    for (var i = 0; i < indexed.length;) {
      final entry = indexed[i];
      final message = entry.$2;
      if (message.role == ChatRole.user) {
        items.add(entry);
        i++;
        continue;
      }
      if (message.role != ChatRole.assistant) {
        i++;
        continue;
      }
      final entries = <(int, ChatMessage)>[];
      while (i < indexed.length && indexed[i].$2.role == ChatRole.assistant) {
        final next = indexed[i];
        entries.add(next);
        i++;
        if (_assistantBody(next.$2).trim().isNotEmpty) break;
      }
      final turn = _AssistantTurn(entries);
      if (turn.hasContent) items.add(turn);
    }
    final streaming = widget.state.streaming;
    final tail = all.isEmpty ? '' : all.last.text;
    if (items.length != _lastCount || tail != _lastTail) {
      _lastCount = items.length;
      _lastTail = tail;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        }
        _syncScrollButtons();
      });
    }
    final lastText = items.lastIndexWhere(
      (item) => item is _AssistantTurn && item.body.trim().isNotEmpty,
    );
    // The scroll view spans the whole panel so the desktop scrollbar sits at
    // the far right edge; each turn is centered in the 760 px readable column.
    Widget column(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: SizedBox(width: double.infinity, child: child),
        ),
      ),
    );
    return Stack(
      children: [
        ListView.builder(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(0, 22, 0, 6),
          itemCount: items.length + (streaming ? 1 : 0),
          itemBuilder: (context, index) {
            if (index >= items.length) {
              return column(
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: _ThinkingRow(),
                ),
              );
            }
            final item = items[index];
            if (item is _AssistantTurn) {
              return column(
                _MessageView(
                  key: ValueKey('assistant-turn-${item.entries.first.$2.id}'),
                  turn: item,
                  verbose: false,
                  isLast: index == lastText,
                  active: streaming && index == items.length - 1,
                  workspace: widget.state.settings.workspacePath,
                  logsPath:
                      widget.state.settingsStore.storage.directoryPath ?? '',
                  onOpenFile: widget.onOpenFile,
                ),
              );
            }
            final (messageIndex, message) = item as (int, ChatMessage);
            return column(
              _UserMessageView(
                key: ValueKey('user-message-$messageIndex'),
                message: message,
                messageIndex: messageIndex,
                state: widget.state,
                onUndo: () => _confirmUndo(messageIndex),
              ),
            );
          },
        ),
        Positioned(
          top: 10,
          right: 16,
          child: _ScrollArrowButton(
            key: const ValueKey('scroll-up-button'),
            icon: Icons.keyboard_arrow_up_rounded,
            tooltip: 'Scroll up',
            onPressStart: _canScrollUp ? () => _startHold(-1) : null,
            onPressEnd: _canScrollUp ? _endHold : null,
          ),
        ),
        Positioned(
          bottom: 10,
          right: 16,
          child: _ScrollArrowButton(
            key: const ValueKey('scroll-down-button'),
            icon: Icons.keyboard_arrow_down_rounded,
            tooltip: 'Scroll down',
            onPressStart: _canScrollDown ? () => _startHold(1) : null,
            onPressEnd: _canScrollDown ? _endHold : null,
          ),
        ),
      ],
    );
  }
}

class _ScrollArrowButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressStart;
  final VoidCallback? onPressEnd;

  const _ScrollArrowButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressStart,
    required this.onPressEnd,
  });

  @override
  State<_ScrollArrowButton> createState() => _ScrollArrowButtonState();
}

class _ScrollArrowButtonState extends State<_ScrollArrowButton> {
  bool _hover = false;
  bool _pressed = false;

  void _down() {
    if (widget.onPressStart == null) return;
    setState(() => _pressed = true);
    widget.onPressStart!();
  }

  void _up() {
    if (!_pressed) return;
    setState(() => _pressed = false);
    widget.onPressEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressStart != null;
    final motion = hubMotion(context, 120);
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 420),
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.tooltip,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => _down(),
            onPointerUp: (_) => _up(),
            onPointerCancel: (_) => _up(),
            child: AnimatedScale(
              scale: _pressed ? 0.94 : 1,
              duration: hubMotion(context, 90),
              curve: Curves.easeOut,
              child: AnimatedContainer(
                duration: motion,
                curve: Curves.easeOut,
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: enabled
                      ? (_pressed
                            ? HubColors.selected
                            : _hover
                            ? HubColors.hover
                            : HubColors.card)
                      : HubColors.card.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: enabled && (_hover || _pressed)
                        ? HubColors.borderHi
                        : HubColors.border,
                  ),
                  boxShadow: enabled && (_hover || _pressed)
                      ? const [
                          BoxShadow(
                            color: Color(0x55000000),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ]
                      : null,
                ),
                child: Icon(
                  widget.icon,
                  size: 18,
                  color: enabled
                      ? (_hover || _pressed
                            ? HubColors.textBody
                            : HubColors.textDim)
                      : HubColors.textFaint.withValues(alpha: 0.45),
                ),
              ),
            ),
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
    final timeLabel = _relativeTime(widget.message.createdAt);
    return _MessageEntrance(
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
                  style: hubText(14, color: HubColors.bubbleText, height: 1.45),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(timeLabel, style: hubText(12, color: HubColors.textDim)),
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
          ],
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

String _assistantBody(ChatMessage message) {
  // A turn that ends with the finish tool carries the answer in that call's
  // summary; showing it as the reply is what makes the last message readable.
  if (message.text.trim().isEmpty) {
    for (final call in message.toolCalls) {
      if (call.name == 'finish') {
        return (call.args['summary'] ?? '').toString();
      }
    }
  }
  return message.text;
}

/// All assistant rounds that belong to one user request. The desktop app shows
/// them as one collapsible activity timeline followed by the final answer.
class _AssistantTurn {
  final List<(int, ChatMessage)> entries;

  _AssistantTurn(this.entries);

  String get body {
    final parts = <String>[];
    for (final (_, message) in entries) {
      final text = _assistantBody(message).trim();
      if (text.isNotEmpty) parts.add(text);
    }
    return parts.join('\n\n');
  }

  String get thinking {
    final parts = <String>[];
    for (final (_, message) in entries) {
      final text = (message.thinking ?? '').trim();
      if (text.isNotEmpty) parts.add(text);
    }
    return parts.join('\n\n');
  }

  List<ToolCallRecord> get calls => [
    for (final (_, message) in entries)
      for (final call in message.toolCalls)
        if (call.name != 'finish') call,
  ];

  bool get hasContent =>
      thinking.isNotEmpty || calls.isNotEmpty || body.isNotEmpty;

  int? get thinkingDurationMs {
    int? total;
    for (final (_, message) in entries) {
      final value = message.thinkingDurationMs;
      if (value != null) total = (total ?? 0) + value;
    }
    return total;
  }

  int? get durationMs {
    int? total;
    for (final (_, message) in entries) {
      var value = message.durationMs;
      if (value == null) {
        final callMs = message.toolCalls.fold<int>(
          0,
          (sum, call) => sum + (call.duration?.inMilliseconds ?? 0),
        );
        if (callMs > 0) value = callMs;
      }
      if (value != null) total = (total ?? 0) + value;
    }
    return total;
  }

  DateTime get startedAt => entries.first.$2.createdAt;

  bool get isError => entries.any((entry) => entry.$2.isError);
}

class _ChangedFileEntry {
  final String path;
  final int added;
  final int removed;
  final String diff;

  const _ChangedFileEntry({
    required this.path,
    required this.added,
    required this.removed,
    required this.diff,
  });
}

const _mutatingFileTools = {
  'write_file',
  'write_to_file',
  'edit_file',
  'replace_file',
  'apply_patch',
  'multi_replace_file_content',
};

String _displayChangedPath(String raw, String workspace) {
  var path = raw.trim();
  final root = workspace.trim().replaceAll(RegExp(r'[\\/]+$'), '');
  if (root.isNotEmpty && path.toLowerCase().startsWith(root.toLowerCase())) {
    final rest = path.substring(root.length);
    if (rest.startsWith('\\') || rest.startsWith('/')) {
      return rest.replaceAll(RegExp(r'^[\\/]+'), '').replaceAll('\\', '/');
    }
  }
  return path;
}

({int added, int removed}) _diffLineStats(String diff, String toolName) {
  var added = 0;
  var removed = 0;
  final removedLines = <String>[];
  for (final line in diff.split('\n')) {
    if (line.startsWith('+++') ||
        line.startsWith('---') ||
        line.startsWith('@@')) {
      continue;
    }
    if (line.startsWith('+')) {
      added++;
    } else if (line.startsWith('-')) {
      removed++;
      removedLines.add(line);
    }
  }
  // write_file uses an empty pre-image; the diff helper emits one blank
  // removed line for that case, which is not a real deletion.
  if (toolName == 'write_file' &&
      removed == 1 &&
      removedLines.length == 1 &&
      removedLines.first.trim() == '-') {
    removed = 0;
  }
  return (added: added, removed: removed);
}

List<_ChangedFileEntry> _changedFilesForTurn(
  _AssistantTurn turn,
  String workspace,
) {
  final order = <String>[];
  final added = <String, int>{};
  final removed = <String, int>{};
  final diffs = <String, String>{};
  for (final call in turn.calls) {
    if (!_mutatingFileTools.contains(call.name)) continue;
    if (call.status != ToolStatus.done) continue;
    final raw =
        (call.args['path'] ??
                call.args['file'] ??
                call.args['file_path'] ??
                call.args['TargetFile'] ??
                call.args['target_file'])
            ?.toString()
            .trim();
    if (raw == null || raw.isEmpty) continue;
    final display = _displayChangedPath(raw, workspace);
    if (display.isEmpty) continue;
    final diff = call.diff ?? '';
    final stats = _diffLineStats(diff, call.name);
    if (!added.containsKey(display)) order.add(display);
    added[display] = (added[display] ?? 0) + stats.added;
    removed[display] = (removed[display] ?? 0) + stats.removed;
    if (diff.trim().isNotEmpty) diffs[display] = diff;
  }
  return [
    for (final path in order)
      _ChangedFileEntry(
        path: path,
        added: added[path] ?? 0,
        removed: removed[path] ?? 0,
        diff: diffs[path] ?? '',
      ),
  ];
}

class _MessageView extends StatefulWidget {
  final _AssistantTurn turn;
  final bool verbose;
  final bool isLast;
  final bool active;
  final String workspace;
  final String logsPath;
  final ValueChanged<String>? onOpenFile;

  const _MessageView({
    super.key,
    required this.turn,
    required this.verbose,
    required this.isLast,
    this.active = false,
    this.workspace = '',
    this.logsPath = '',
    this.onOpenFile,
  });

  @override
  State<_MessageView> createState() => _MessageViewState();
}

class _MessageViewState extends State<_MessageView> {
  @override
  Widget build(BuildContext context) {
    final turn = widget.turn;
    final body = turn.body;
    final calls = turn.calls;
    final thinking = turn.thinking;
    final activeThinking =
        widget.active && thinking.isNotEmpty && calls.isEmpty && body.isEmpty;
    final activeTools = widget.active && calls.isNotEmpty && body.isEmpty;
    final showActions = body.trim().isNotEmpty;
    return _MessageEntrance(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (thinking.isNotEmpty)
              Padding(
                padding: EdgeInsets.only(
                  bottom: calls.isNotEmpty || body.trim().isNotEmpty ? 4 : 0,
                ),
                child: _ThinkingBlock(
                  text: thinking,
                  active: activeThinking,
                  durationMs: turn.thinkingDurationMs,
                  startedAt: turn.startedAt,
                  workspace: widget.workspace,
                  onOpenFile: widget.onOpenFile,
                ),
              ),
            if (calls.isNotEmpty)
              _ToolGroup(
                calls: calls,
                active: activeTools,
                startedAt: turn.startedAt,
                completedMs: turn.durationMs,
                workspace: widget.workspace,
                verbose: widget.verbose,
              ),
            if (body.trim().isNotEmpty) ...[
              if (thinking.isNotEmpty || calls.isNotEmpty)
                const SizedBox(height: 8),
              if (turn.isError)
                HubErrorCard(
                  error: ActionableError.fromMessage(
                    body,
                    context: 'conversation',
                  ),
                  logsPath: widget.logsPath,
                  contextLabel: 'conversation',
                  compact: true,
                )
              else
                _HubMarkdown(
                  text: body,
                  color: HubColors.textBody,
                  workspace: widget.workspace,
                  onOpenFile: widget.onOpenFile,
                ),
            ],
            Builder(
              builder: (context) {
                final changed = _changedFilesForTurn(turn, widget.workspace);
                if (changed.isEmpty || (body.trim().isEmpty && widget.active)) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: EdgeInsets.only(
                    top: body.trim().isNotEmpty || calls.isNotEmpty ? 14 : 0,
                  ),
                  child: _ChangedFilesSummary(
                    files: changed,
                    workspace: widget.workspace,
                    onOpenFile: widget.onOpenFile,
                  ),
                );
              },
            ),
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
                      Clipboard.setData(ClipboardData(text: body));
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
    );
  }
}

/// Language/file-type glyphs similar to OpenCode's changed-files list.
class _LanguageIcon extends StatelessWidget {
  final String path;
  final double size;

  const _LanguageIcon({required this.path, this.size = 16});

  String get _extension {
    final clean = path.replaceAll('\\', '/');
    final name = clean.split('/').last;
    final dot = name.lastIndexOf('.');
    if (dot <= 0 || dot == name.length - 1) {
      final lower = name.toLowerCase();
      if (lower == 'dockerfile') return 'docker';
      if (lower == 'makefile') return 'make';
      return '';
    }
    return name.substring(dot + 1).toLowerCase();
  }

  @override
  Widget build(BuildContext context) {
    final ext = _extension;
    Widget badge(String label, Color color, {Gradient? gradient}) =>
        _LanguageBadge(
          label: label,
          color: color,
          gradient: gradient,
          size: size,
        );

    switch (ext) {
      case 'rs':
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(painter: _RustIconPainter()),
        );
      case 'dart':
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(painter: _DartIconPainter()),
        );
      case 'js':
      case 'mjs':
      case 'cjs':
      case 'jsx':
        return badge('JS', const Color(0xFFF0DB4F), gradient: null);
      case 'ts':
      case 'tsx':
        return badge('TS', const Color(0xFF3178C6));
      case 'html':
      case 'htm':
        return Icon(Icons.html, size: size, color: const Color(0xFFE2724A));
      case 'css':
      case 'scss':
      case 'sass':
      case 'less':
        return Icon(Icons.css, size: size, color: const Color(0xFF4C9AFF));
      case 'py':
      case 'pyi':
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(painter: _PythonIconPainter()),
        );
      case 'go':
        return badge('GO', const Color(0xFF00ADD8));
      case 'java':
      case 'class':
        return Icon(Icons.coffee, size: size, color: const Color(0xFFE76F00));
      case 'kt':
      case 'kts':
        return badge(
          'K',
          const Color(0xFF7F52FF),
          gradient: const LinearGradient(
            colors: [Color(0xFF7F52FF), Color(0xFFC711E1), Color(0xFFE44857)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        );
      case 'swift':
        return badge('S', const Color(0xFFF05138));
      case 'c':
      case 'h':
        return badge('C', const Color(0xFF5C6BC0));
      case 'cpp':
      case 'cc':
      case 'cxx':
      case 'hpp':
      case 'hh':
        return badge('C++', const Color(0xFF00599C));
      case 'cs':
        return badge('C#', const Color(0xFF68217A));
      case 'php':
        return badge('PHP', const Color(0xFF777BB4));
      case 'rb':
        return badge('Rb', const Color(0xFFCC342D));
      case 'json':
        return Icon(
          Icons.data_object,
          size: size,
          color: const Color(0xFFE8C547),
        );
      case 'yaml':
      case 'yml':
      case 'toml':
        return Icon(Icons.tune, size: size, color: const Color(0xFFE8C547));
      case 'md':
      case 'mdx':
      case 'markdown':
        return Icon(
          Icons.article_outlined,
          size: size,
          color: const Color(0xFF7AA2F7),
        );
      case 'txt':
        return Icon(
          Icons.description_outlined,
          size: size,
          color: HubColors.textDim,
        );
      case 'sh':
      case 'bash':
      case 'zsh':
      case 'fish':
      case 'ps1':
      case 'bat':
      case 'cmd':
        return Icon(Icons.terminal, size: size, color: const Color(0xFF4EC9B0));
      case 'sql':
      case 'db':
      case 'sqlite':
        return Icon(
          Icons.storage_outlined,
          size: size,
          color: const Color(0xFF4C9AFF),
        );
      case 'xml':
      case 'svg':
        return badge('<>', const Color(0xFFE2724A));
      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'gif':
      case 'webp':
      case 'bmp':
      case 'ico':
        return Icon(
          Icons.image_outlined,
          size: size,
          color: const Color(0xFFB58CFF),
        );
      case 'docker':
        return Icon(
          Icons.view_in_ar_outlined,
          size: size,
          color: const Color(0xFF2496ED),
        );
      case 'make':
        return Icon(Icons.build_outlined, size: size, color: HubColors.textDim);
      default:
        return Icon(
          Icons.description_outlined,
          size: size,
          color: HubColors.textDim,
        );
    }
  }
}

class _LanguageBadge extends StatelessWidget {
  final String label;
  final Color color;
  final Gradient? gradient;
  final double size;

  const _LanguageBadge({
    required this.label,
    required this.color,
    this.gradient,
    this.size = 16,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: gradient == null ? color : null,
        gradient: gradient,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Padding(
        padding: EdgeInsets.all(size * 0.11),
        child: FittedBox(
          fit: BoxFit.contain,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              color: color == const Color(0xFFF0DB4F)
                  ? const Color(0xFF1E1E1E)
                  : Colors.white,
              fontSize: size * 0.58,
              fontWeight: FontWeight.w800,
              height: 1,
              fontFamily: 'Liberation Sans',
            ),
          ),
        ),
      ),
    );
  }
}

class _RustIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final color = const Color(0xFFE06B3A);
    final ringPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.13
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, size.width * 0.27, ringPaint);
    final toothPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.16
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 8; i++) {
      final angle = (i * math.pi * 2) / 8;
      final inner = Offset(
        center.dx + (size.width * 0.32) * math.cos(angle),
        center.dy + (size.height * 0.32) * math.sin(angle),
      );
      final outer = Offset(
        center.dx + (size.width * 0.46) * math.cos(angle),
        center.dy + (size.height * 0.46) * math.sin(angle),
      );
      canvas.drawLine(inner, outer, toothPaint);
    }
    canvas.drawCircle(center, size.width * 0.1, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _DartIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final dark = Paint()..color = const Color(0xFF0175C2);
    final light = Paint()..color = const Color(0xFF13B9FD);
    final path = Path()
      ..moveTo(w * 0.16, h * 0.32)
      ..lineTo(w * 0.46, h * 0.14)
      ..lineTo(w * 0.84, h * 0.52)
      ..lineTo(w * 0.56, h * 0.82)
      ..lineTo(w * 0.16, h * 0.42)
      ..close();
    canvas.drawPath(path, light);
    final inner = Path()
      ..moveTo(w * 0.35, h * 0.48)
      ..lineTo(w * 0.66, h * 0.48)
      ..lineTo(w * 0.56, h * 0.82)
      ..lineTo(w * 0.16, h * 0.42)
      ..close();
    canvas.drawPath(inner, dark);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PythonIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final blue = Paint()..color = const Color(0xFF3776AB);
    final yellow = Paint()..color = const Color(0xFFFFD43B);
    final bluePath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.16, h * 0.12, w * 0.44, h * 0.4),
          Radius.circular(w * 0.18),
        ),
      )
      ..addRect(Rect.fromLTWH(w * 0.34, h * 0.42, w * 0.28, h * 0.24));
    final yellowPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w * 0.4, h * 0.48, w * 0.44, h * 0.4),
          Radius.circular(w * 0.18),
        ),
      )
      ..addRect(Rect.fromLTWH(w * 0.38, h * 0.34, w * 0.24, h * 0.24));
    canvas.drawPath(yellowPath, yellow);
    canvas.drawPath(bluePath, blue);
    canvas.drawCircle(
      Offset(w * 0.3, h * 0.3),
      w * 0.045,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      Offset(w * 0.7, h * 0.7),
      w * 0.045,
      Paint()..color = const Color(0xFF1E293B),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ChangedFilesSummary extends StatefulWidget {
  final List<_ChangedFileEntry> files;
  final String workspace;
  final ValueChanged<String>? onOpenFile;

  const _ChangedFilesSummary({
    required this.files,
    required this.workspace,
    this.onOpenFile,
  });

  @override
  State<_ChangedFilesSummary> createState() => _ChangedFilesSummaryState();
}

class _ChangedFilesSummaryState extends State<_ChangedFilesSummary> {
  static const int _collapsedLimit = 5;
  bool _showAll = false;
  final Set<String> _openDiffs = {};

  int get _added => widget.files.fold(0, (sum, file) => sum + file.added);

  int get _removed => widget.files.fold(0, (sum, file) => sum + file.removed);

  void _snack(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _open(BuildContext context, _ChangedFileEntry file) async {
    final resolved = OutputLinks.resolvePath(file.path, widget.workspace);
    final type = FileSystemEntity.typeSync(resolved);
    if (type == FileSystemEntityType.notFound) {
      _snack('File not found: $resolved');
      return;
    }
    if (type == FileSystemEntityType.directory) {
      final error = await OutputLinks.openFolder(resolved);
      if (error.isNotEmpty && mounted) _snack(error);
      return;
    }
    if (OutputLinks.canPreviewInPanel(resolved) && widget.onOpenFile != null) {
      widget.onOpenFile!(resolved);
      return;
    }
    final error = await OutputLinks.revealInFileManager(resolved);
    if (error.isNotEmpty && mounted) _snack(error);
  }

  Widget _pathText(String path) {
    final clean = path.replaceAll('\\', '/');
    final slash = clean.lastIndexOf('/');
    final dir = slash >= 0 ? clean.substring(0, slash + 1) : '';
    final name = slash >= 0 ? clean.substring(slash + 1) : clean;
    return Text.rich(
      TextSpan(
        children: [
          if (dir.isNotEmpty)
            TextSpan(
              text: dir,
              style: hubText(12.5, color: HubColors.textDim),
            ),
          TextSpan(
            text: name,
            style: hubText(
              12.5,
              color: HubColors.textBody,
              weight: FontWeight.w600,
            ),
          ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _diffPreview(_ChangedFileEntry file) {
    final lines = file.diff.split('\n');
    return Container(
      width: double.infinity,
      color: HubColors.input.withValues(alpha: 0.6),
      padding: const EdgeInsets.fromLTRB(34, 6, 10, 8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 160),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final line in lines)
                if (!line.startsWith('---') && !line.startsWith('+++'))
                  Text(
                    line,
                    style: _mono.copyWith(
                      color: line.startsWith('+')
                          ? HubColors.green
                          : line.startsWith('-')
                          ? HubColors.red
                          : HubColors.textFaint,
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showFileMenu(
    BuildContext context,
    Offset position,
    _ChangedFileEntry file,
  ) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      color: HubColors.menu,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: HubColors.borderHi),
      ),
      items: const [
        PopupMenuItem(value: 'open', height: 30, child: Text('Open file')),
        PopupMenuItem(value: 'copy', height: 30, child: Text('Copy path')),
        PopupMenuItem(
          value: 'reveal',
          height: 30,
          child: Text('Reveal in File Explorer'),
        ),
      ],
    );
    if (!mounted || selected == null) return;
    switch (selected) {
      case 'open':
        await _open(this.context, file);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: file.path));
        if (mounted) _snack('Copied path');
      case 'reveal':
        final resolved = OutputLinks.resolvePath(file.path, widget.workspace);
        final error = await OutputLinks.revealInFileManager(resolved);
        if (error.isNotEmpty && mounted) _snack(error);
    }
  }

  Widget _row(BuildContext context, _ChangedFileEntry file, bool last) {
    final diffOpen = _openDiffs.contains(file.path) && file.diff.isNotEmpty;
    return Column(
      key: ValueKey('changed-file-${file.path}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _open(context, file),
            hoverColor: HubColors.hover,
            child: SizedBox(
              height: 36,
              child: Padding(
                padding: const EdgeInsets.only(left: 10, right: 4),
                child: Row(
                  children: [
                    _LanguageIcon(path: file.path, size: 16),
                    const SizedBox(width: 8),
                    Expanded(child: _pathText(file.path)),
                    if (file.added > 0) ...[
                      const SizedBox(width: 6),
                      Text(
                        '+${file.added}',
                        style: hubText(
                          12,
                          color: HubColors.green,
                          weight: FontWeight.w500,
                        ),
                      ),
                    ],
                    if (file.removed > 0) ...[
                      const SizedBox(width: 6),
                      Text(
                        '-${file.removed}',
                        style: hubText(
                          12,
                          color: HubColors.red,
                          weight: FontWeight.w500,
                        ),
                      ),
                    ],
                    const SizedBox(width: 4),
                    HubIconButton(
                      icon: Icons.more_horiz,
                      size: 15,
                      box: 24,
                      tooltip: 'File actions',
                      onTap: () {
                        final box = context.findRenderObject() as RenderBox?;
                        final origin = box?.localToGlobal(Offset.zero);
                        unawaited(
                          _showFileMenu(
                            context,
                            (origin ?? Offset.zero) + const Offset(120, 28),
                            file,
                          ),
                        );
                      },
                    ),
                    HubIconButton(
                      icon: Icons.unfold_more,
                      size: 14,
                      box: 24,
                      tooltip: diffOpen ? 'Hide changes' : 'Show changes',
                      onTap: file.diff.isEmpty
                          ? null
                          : () => setState(() {
                              if (!_openDiffs.remove(file.path)) {
                                _openDiffs.add(file.path);
                              }
                            }),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: hubMotion(context, 150),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: diffOpen
              ? _diffPreview(file)
              : const SizedBox(width: double.infinity),
        ),
        if (!last) Divider(height: 1, thickness: 1, color: HubColors.border),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final files = widget.files;
    final visible = _showAll || files.length <= _collapsedLimit
        ? files
        : files.take(_collapsedLimit).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text:
                        '${files.length} Changed file${files.length == 1 ? '' : 's'}',
                    style: hubText(
                      13,
                      color: HubColors.textBody,
                      weight: FontWeight.w600,
                    ),
                  ),
                  if (_added > 0) ...[
                    const TextSpan(text: '  '),
                    TextSpan(
                      text: '+$_added',
                      style: hubText(
                        12.5,
                        color: HubColors.green,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ],
                  if (_removed > 0) ...[
                    const TextSpan(text: '  '),
                    TextSpan(
                      text: '-$_removed',
                      style: hubText(
                        12.5,
                        color: HubColors.red,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Spacer(),
            if (files.length > _collapsedLimit)
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => setState(() => _showAll = !_showAll),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  child: Text(
                    _showAll ? 'Show less' : 'Show all',
                    style: hubText(
                      12.5,
                      color: HubColors.accent,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: HubColors.canvas,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: HubColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < visible.length; i++)
                _row(context, visible[i], i == visible.length - 1),
            ],
          ),
        ),
      ],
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
  final String workspace;
  final ValueChanged<String>? onOpenFile;

  const _HubMarkdown({
    required this.text,
    required this.color,
    this.workspace = '',
    this.onOpenFile,
  });

  void _showMessage(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _openLink(BuildContext context, String? href) async {
    if (href == null || href.trim().isEmpty) return;
    final link = href.trim();
    if (OutputLinks.isExternalUrl(link)) {
      final error = await OutputLinks.openUrl(link);
      if (error.isNotEmpty && context.mounted) {
        _showMessage(context, error);
      }
      return;
    }
    final rawPath = OutputLinks.pathFromHref(link) ?? link;
    final resolved = OutputLinks.resolvePath(rawPath, workspace);
    final type = FileSystemEntity.typeSync(resolved);
    if (type == FileSystemEntityType.notFound) {
      if (context.mounted) _showMessage(context, 'File not found: $resolved');
      return;
    }
    if (type == FileSystemEntityType.directory) {
      final error = await OutputLinks.openFolder(resolved);
      if (error.isNotEmpty && context.mounted) {
        _showMessage(context, error);
      }
      return;
    }
    if (OutputLinks.canPreviewInPanel(resolved) && onOpenFile != null) {
      onOpenFile!(resolved);
      return;
    }
    final error = await OutputLinks.revealInFileManager(resolved);
    if (error.isNotEmpty && context.mounted) {
      _showMessage(context, error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MarkdownBody(
      data: OutputLinks.linkifyMarkdownOutput(text, workspace: workspace),
      selectable: true,
      onTapLink: (text, href, title) => unawaited(_openLink(context, href)),
      builders: {'pre': _CodeFenceBuilder()},
      styleSheet: MarkdownStyleSheet(
        a: hubText(14, color: HubColors.accent, height: 1.6).copyWith(
          decoration: TextDecoration.underline,
          decorationColor: HubColors.accent.withValues(alpha: 0.55),
        ),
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

String _formatStepDuration(int ms) {
  final total = math.max(0, ms ~/ 1000);
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final sec = total % 60;
  if (h > 0) return '${h}h ${m}m ${sec}s';
  if (m > 0) return '${m}m ${sec}s';
  return '${sec}s';
}

/// Real Antigravity 2.42 thinking block: a muted collapsible trigger
/// ("Thinking for 2s" while running, "Thought for 2s" when done) with the
/// reasoning text revealed underneath.
class _ThinkingBlock extends StatefulWidget {
  final String text;
  final bool active;
  final int? durationMs;
  final DateTime startedAt;
  final String workspace;
  final ValueChanged<String>? onOpenFile;

  const _ThinkingBlock({
    required this.text,
    required this.active,
    required this.durationMs,
    required this.startedAt,
    this.workspace = '',
    this.onOpenFile,
  });

  @override
  State<_ThinkingBlock> createState() => _ThinkingBlockState();
}

class _ThinkingBlockState extends State<_ThinkingBlock> {
  late bool _open;
  bool _hover = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _open = widget.active;
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _ThinkingBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      _open = widget.active;
      _syncTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _syncTimer() {
    if (widget.active) {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  String get _label {
    if (widget.active) {
      final secs = math.max(
        1,
        DateTime.now().difference(widget.startedAt).inSeconds,
      );
      return 'Thinking for ${secs}s';
    }
    final ms = widget.durationMs;
    if (ms == null) return 'Thought process';
    return 'Thought for ${math.max(1, ms ~/ 1000)}s';
  }

  @override
  Widget build(BuildContext context) {
    final motion = hubMotion(context, 150);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _open = !_open),
            child: AnimatedContainer(
              duration: hubMotion(context, 110),
              constraints: const BoxConstraints(minHeight: 32),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: _hover ? HubColors.hover : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      _label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hubText(
                        13.5,
                        color: HubColors.textDim,
                        weight: widget.active
                            ? FontWeight.w500
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                  const SizedBox(width: 3),
                  AnimatedRotation(
                    turns: _open ? 0.25 : 0,
                    duration: motion,
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.chevron_right,
                      size: 15,
                      color: HubColors.textDim,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: motion,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 8, 8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: SingleChildScrollView(
                      child: _HubMarkdown(
                        text: widget.text,
                        color: HubColors.textDim,
                        workspace: widget.workspace,
                        onOpenFile: widget.onOpenFile,
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// The desktop app's collapsible tool timeline: "Worked for 12s" when done,
/// or the active step ("Running command", "Working") with an elapsed timer.
class _ToolGroup extends StatefulWidget {
  final List<ToolCallRecord> calls;
  final bool active;
  final DateTime startedAt;
  final int? completedMs;
  final String workspace;
  final bool verbose;

  const _ToolGroup({
    required this.calls,
    required this.active,
    required this.startedAt,
    required this.completedMs,
    required this.workspace,
    required this.verbose,
  });

  @override
  State<_ToolGroup> createState() => _ToolGroupState();
}

class _ToolGroupState extends State<_ToolGroup> {
  late bool _open;
  bool _hover = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _open =
        widget.active ||
        widget.calls.any(
          (call) =>
              call.status == ToolStatus.running ||
              call.status == ToolStatus.proposed,
        );
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _ToolGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      _open = widget.active;
      _syncTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _syncTimer() {
    if (widget.active) {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  String get _activeLabel {
    final running = widget.calls
        .where((call) => call.status == ToolStatus.running)
        .toList();
    if (running.isEmpty) {
      if (widget.calls.any((call) => call.status == ToolStatus.proposed)) {
        return 'Waiting for approval';
      }
      return 'Working';
    }
    final call = running.last;
    switch (call.name) {
      case 'run_command' || 'terminal':
        return 'Running command';
      case 'write_file' || 'edit_file' || 'replace_file' || 'apply_patch':
        return 'Writing files';
      case 'read_file':
        return 'Reading files';
      default:
        return 'Working';
    }
  }

  String get _label {
    if (widget.active) return _activeLabel;
    final ms = widget.completedMs;
    if (ms == null) return 'Worked';
    return 'Worked for ${_formatStepDuration(ms)}';
  }

  int get _elapsedSeconds {
    final diff = DateTime.now().difference(widget.startedAt);
    return math.max(1, diff.inSeconds);
  }

  @override
  Widget build(BuildContext context) {
    final motion = hubMotion(context, 150);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _open = !_open),
            child: AnimatedContainer(
              duration: hubMotion(context, 110),
              constraints: const BoxConstraints(minHeight: 32),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: _hover ? HubColors.hover : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SizedBox(
                width: double.infinity,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: hubText(
                          13.5,
                          color: HubColors.textDim,
                          weight: widget.active
                              ? FontWeight.w500
                              : FontWeight.w400,
                        ),
                      ),
                      if (widget.active) ...[
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Text(
                            '${_elapsedSeconds}s',
                            style:
                                hubText(
                                  12,
                                  color: HubColors.textDim,
                                  weight: FontWeight.w500,
                                ).copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 3),
                      AnimatedRotation(
                        turns: _open ? 0.25 : 0,
                        duration: motion,
                        curve: Curves.easeOutCubic,
                        child: Icon(
                          Icons.chevron_right,
                          size: 15,
                          color: HubColors.textDim,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: motion,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(left: 1, top: 1, bottom: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final call in widget.calls)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 1),
                          child: _ToolChip(
                            call: call,
                            verbose: widget.verbose,
                            workspace: widget.workspace,
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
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
  bool _hover = false;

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
            '$raw \u00b7 ${lines.length} lines',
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
                        text: '\n\u2026 truncated',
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

  String _firstArg(List<String> keys) {
    for (final key in keys) {
      final value = widget.call.args[key];
      if (value == null) continue;
      final text = value.toString().trim();
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  (String, String) _title() {
    final call = widget.call;
    final failed = call.status == ToolStatus.failed;
    final denied = call.status == ToolStatus.denied;
    final prefix = switch (call.name) {
      'run_command' || 'terminal' => '',
      'write_file' => failed || denied ? 'Failed' : 'Created',
      'edit_file' ||
      'replace_file' ||
      'apply_patch' => failed || denied ? 'Failed' : 'Edited',
      'read_file' => failed || denied ? 'Failed' : 'Viewed',
      'list_dir' => failed || denied ? 'Failed' : 'Listed',
      'grep_search' ||
      'find_by_name' ||
      'search_files' ||
      'repo_map' => failed || denied ? 'Failed' : 'Searched',
      'search_web' ||
      'web_search' ||
      'web_fetch' => failed || denied ? 'Failed' : 'Searched web',
      'spawn_subagent' => failed || denied ? 'Failed' : 'Ran subagent',
      'update_tasks' => failed || denied ? 'Failed' : 'Updated plan',
      _ => failed || denied ? 'Failed' : 'Used tool',
    };
    final detail = switch (call.name) {
      'run_command' || 'terminal' => _firstArg(['CommandLine', 'command']),
      'write_file' ||
      'edit_file' ||
      'replace_file' ||
      'apply_patch' ||
      'read_file' => _firstArg(['path', 'file']),
      'list_dir' => _firstArg(['path', 'dir', 'directory']),
      'grep_search' || 'find_by_name' || 'search_files' => _firstArg([
        'Query',
        'query',
        'Pattern',
        'pattern',
        'path',
      ]),
      'search_web' ||
      'web_search' ||
      'web_fetch' => _firstArg(['query', 'Query', 'url', 'Url']),
      'update_tasks' => _firstArg(['summary', 'title']),
      _ =>
        _firstArg(['title', 'summary', 'description', 'query', 'path']) +
            (call.name == 'run_command' ? '' : ''),
    };
    final fallback = detail.isEmpty && prefix == 'Used tool'
        ? call.name
        : detail;
    return (prefix, fallback);
  }

  IconData _iconFor(String name) => switch (name) {
    'run_command' || 'terminal' => Icons.terminal_rounded,
    'write_file' || 'replace_file' => Icons.edit_document,
    'read_file' => Icons.description_outlined,
    'search_web' || 'web_search' || 'web_fetch' => Icons.public,
    'spawn_subagent' => Icons.hub_outlined,
    'update_tasks' => Icons.checklist,
    _ => Icons.build_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final call = widget.call;
    final shell = call.name == 'run_command' || call.name == 'terminal';
    final failed =
        call.status == ToolStatus.failed || call.status == ToolStatus.denied;
    final running =
        call.status == ToolStatus.running || call.status == ToolStatus.proposed;
    final (prefix, detail) = _title();
    final titleStyle = shell
        ? _mono.copyWith(
            fontSize: 12.5,
            color: failed ? HubColors.red : HubColors.textDim,
          )
        : hubText(
            13,
            color: failed ? HubColors.red : HubColors.textDim,
            weight: FontWeight.w500,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _open = !_open),
            child: AnimatedContainer(
              duration: hubMotion(context, 110),
              curve: Curves.easeOut,
              constraints: const BoxConstraints(minHeight: 32),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: _hover ? HubColors.hover : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    _iconFor(call.name),
                    size: 14,
                    color: failed ? HubColors.red : HubColors.textDim,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          if (prefix.isNotEmpty)
                            TextSpan(
                              text: '$prefix ',
                              style: hubText(
                                13,
                                color: failed
                                    ? HubColors.red
                                    : HubColors.textDim,
                              ),
                            ),
                          if (detail.isNotEmpty)
                            TextSpan(text: detail, style: titleStyle),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (running)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: SizedBox(
                        width: 10,
                        height: 10,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.4,
                          color: HubColors.textDim,
                        ),
                      ),
                    ),
                  const SizedBox(width: 4),
                  AnimatedRotation(
                    turns: _open ? 0.25 : 0,
                    duration: hubMotion(context, 150),
                    curve: Curves.easeOutCubic,
                    child: Icon(
                      Icons.chevron_right,
                      size: 14,
                      color: HubColors.textDim,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: hubMotion(context, 150),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(20, 2, 2, 6),
                  child: _expanded(context, titleStyle, failed),
                ),
        ),
      ],
    );
  }

  Widget _expanded(BuildContext context, TextStyle titleStyle, bool failed) {
    final call = widget.call;
    final output = (call.output ?? '').trim();
    final shell = call.name == 'run_command' || call.name == 'terminal';
    final copyText = output.isEmpty
        ? call.args.entries.map((e) => '${e.key}: ${e.value}').join('\n')
        : call.output!.trimRight();
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: HubColors.canvas,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: HubColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: shell ? _shellLine(titleStyle) : _argsBlock()),
                HubIconButton(
                  icon: Icons.content_copy,
                  size: 12,
                  box: 22,
                  tooltip: output.isEmpty ? 'Copy arguments' : 'Copy output',
                  onTap: () => Clipboard.setData(ClipboardData(text: copyText)),
                ),
              ],
            ),
          ),
          if (_preview != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 9),
              child: _preview!,
            ),
          if (output.isNotEmpty)
            Container(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: HubColors.border)),
              ),
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: _outputBlock(failed),
            ),
        ],
      ),
    );
  }

  Widget _shellLine(TextStyle titleStyle) {
    final call = widget.call;
    final command = call.args['CommandLine']?.toString() ?? '';
    final cwd = call.args['Cwd']?.toString() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (cwd.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              cwd,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _mono.copyWith(color: HubColors.textFaint, height: 1.35),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(r'$ ', style: titleStyle.copyWith(color: HubColors.textDim)),
            Expanded(
              child: SelectableText.rich(
                highlightCode(command, SyntaxLanguage.shell, base: _code),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _argsBlock() {
    final call = widget.call;
    final path = (call.args['path'] ?? call.args['file'])?.toString() ?? '';
    final language = path.isEmpty
        ? SyntaxLanguage.plain
        : syntaxLanguageForPath(path);
    if (call.args.isEmpty) {
      return Text(call.name, style: _mono.copyWith(color: HubColors.textBody));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
      ],
    );
  }

  Widget _outputBlock(bool failed) {
    final output = widget.call.output?.trimRight() ?? '';
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 240),
      child: SingleChildScrollView(
        child: SelectableText(
          output,
          style: _mono.copyWith(
            color: failed ? HubColors.red : HubColors.textBody,
          ),
        ),
      ),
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
  bool _permissionOpen = false;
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
      _permissionOpen = false;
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

  Future<String?> _pickWorkspaceFolder({required String title}) async {
    if (NativeDialog.supportsFolderPicker) {
      return NativeDialog.pickFolder(
        title: title,
        initialDirectory: _dialogStartDir,
        confirmLabel: 'Select Folder',
      );
    }
    if (!mounted) return null;
    return showDialog<String>(
      context: context,
      builder: (_) => _FolderDialog(state: widget.state),
    );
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
    if (!widget.showProjectChip) {
      return Stack(
        key: _composerKey,
        clipBehavior: Clip.none,
        children: [inner],
      );
    }
    final l10n = appL10n(context);
    final card = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0F0F13), Color(0xFF0C0C10)],
        ),
        border: Border.all(color: const Color(0xFF24242A)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: 30,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 5),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
                child: Row(
                  children: [
                    _projectChip(
                      l10n.thisComputer,
                      icon: Icons.computer,
                      color: HubColors.textDim,
                      onTap: _toggleProjectMenu,
                    ),
                    const SizedBox(width: 14),
                    Flexible(
                      child: _projectChip(
                        _projectLabel(state),
                        icon: Icons.folder_outlined,
                        onTap: _toggleProjectMenu,
                      ),
                    ),
                  ],
                ),
              ),
              inner,
            ],
          ),
          Positioned(
            top: 0,
            left: 18,
            right: 18,
            child: IgnorePointer(
              child: Container(
                height: 1.4,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(2),
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      Colors.white.withValues(alpha: 0.45),
                      const Color(0xFF9CC0FF).withValues(alpha: 0.8),
                      Colors.white.withValues(alpha: 0.45),
                      Colors.transparent,
                    ],
                    stops: const [0, 0.25, 0.5, 0.75, 1],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return Stack(
      key: _composerKey,
      clipBehavior: Clip.none,
      children: [
        Transform(
          alignment: Alignment.bottomCenter,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0011)
            ..rotateX(0.018),
          child: card,
        ),
      ],
    );
  }

  void _toggleProjectMenu() {
    final open = !_projectOpen;
    _closeMenus();
    setState(() => _projectOpen = open);
  }

  void _togglePermissionMenu() {
    final open = !_permissionOpen;
    _closeMenus();
    setState(() => _permissionOpen = open);
  }

  void _scheduleMenuOverlaySync() {
    final hasMenu =
        _plusOpen ||
        _modelOpen ||
        _projectOpen ||
        _permissionOpen ||
        _slashOpen ||
        _mentionOpen;
    if (!hasMenu && _menuEntry == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final open =
          _plusOpen ||
          _modelOpen ||
          _projectOpen ||
          _permissionOpen ||
          _slashOpen ||
          _mentionOpen;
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
    final menuBottom = _permissionOpen
        ? (widget.showProjectChip ? 48.0 : 40.0)
        : _menuBottom;
    final bottom = screen.height - (origin.dy + box.size.height) + menuBottom;
    final rightAligned = _permissionOpen;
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
    } else if (_permissionOpen) {
      width = 288;
      menu = _permissionMenu(widget.state);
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
            left: rightAligned
                ? origin.dx + box.size.width - width
                : origin.dx + offset,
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
    final embedded = widget.showProjectChip;
    final l10n = appL10n(context);
    final box = Container(
      padding: embedded
          ? const EdgeInsets.fromLTRB(6, 10, 4, 5)
          : const EdgeInsets.fromLTRB(6, 10, 2, 6),
      decoration: BoxDecoration(
        color: HubColors.input,
        borderRadius: BorderRadius.circular(embedded ? 12 : 16),
        border: Border.all(
          color: embedded ? const Color(0xFF27272D) : HubColors.border,
        ),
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
                label: l10n.messageToAgent,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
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
                      hintText: l10n.composerHint,
                      hintStyle: hubText(14, color: HubColors.textFaint),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(vertical: 5),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxWidth < 420;
              return Row(
                children: [
                  HubIconButton(
                    icon: Icons.add,
                    box: 26,
                    size: 16,
                    color: HubColors.textDim,
                    tooltip: l10n.addContext,
                    onTap: () {
                      final open = !_plusOpen;
                      _closeMenus();
                      setState(() => _plusOpen = open);
                    },
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _modelChip(state),
                    ),
                  ),
                  if (!compact) ...[
                    ContextUsageIndicator(state: state),
                    const SizedBox(width: 2),
                  ],
                  _permissionChip(state, compact: compact),
                  const SizedBox(width: 6),
                  _sendButton(state, text),
                ],
              );
            },
          ),
        ],
      ),
    );
    if (embedded) return box;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        box,
        Positioned(
          top: 0,
          left: 18,
          right: 18,
          child: IgnorePointer(
            child: Container(
              height: 1.4,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                gradient: LinearGradient(
                  colors: [
                    Colors.transparent,
                    Colors.white.withValues(alpha: 0.45),
                    const Color(0xFF9CC0FF).withValues(alpha: 0.8),
                    Colors.white.withValues(alpha: 0.45),
                    Colors.transparent,
                  ],
                  stops: const [0, 0.25, 0.5, 0.75, 1],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _sendButton(AppState state, String text) {
    final stop = state.streaming;
    final empty = text.trim().isEmpty;
    final icon = stop
        ? Icons.stop_rounded
        : (empty ? Icons.graphic_eq : Icons.arrow_upward_rounded);
    final label = stop ? 'Stop generating' : 'Send message';
    return Tooltip(
      message: label,
      waitDuration: const Duration(milliseconds: 420),
      child: Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: stop ? state.stop : _send,
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: AnimatedSwitcher(
              duration: hubMotion(context, 140),
              transitionBuilder: (child, animation) => ScaleTransition(
                scale: Tween<double>(begin: 0.72, end: 1).animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                  ),
                ),
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: Icon(
                icon,
                key: ValueKey('send-$icon'),
                size: stop ? 15 : (empty ? 16 : 16),
                color: const Color(0xFF141418),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _permissionTitle(String preset) {
    switch (preset) {
      case 'review':
        return 'Request Review';
      case 'default':
        return 'Default';
      case 'auto':
        return 'Auto';
      default:
        return 'Turbo';
    }
  }

  Widget _permissionChip(AppState state, {bool compact = false}) {
    final preset = state.permissionPreset;
    final title = _permissionTitle(preset);
    final icon = preset == 'review'
        ? Icons.lock_outline
        : Icons.shield_outlined;
    return Tooltip(
      message: 'Local Permissions',
      waitDuration: const Duration(milliseconds: 420),
      child: Semantics(
        button: true,
        label: 'Local Permissions: $title',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _togglePermissionMenu,
            child: AnimatedContainer(
              duration: hubMotion(context, 120),
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 4 : 6,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: _permissionOpen ? HubColors.hover : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 14, color: HubColors.textDim),
                  if (!compact) ...[
                    const SizedBox(width: 4),
                    Text(
                      title,
                      style: hubText(12.5, color: HubColors.textBody),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.expand_more,
                      size: 13,
                      color: HubColors.textFaint,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _permissionMenu(AppState state) {
    final preset = state.permissionPreset;
    return HubMenu(
      width: 288,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const HubMenuHeader('Local Permissions'),
          if (state.autoPermissionAvailable) ...[
            _PermOptionRow(
              icon: Icons.shield_outlined,
              title: 'Default',
              subtitle: 'Ask before sensitive operations.',
              selected: preset == 'default',
              onTap: () {
                _closeMenus();
                state.setPermissionPreset('default');
              },
            ),
            _PermOptionRow(
              icon: Icons.shield_outlined,
              title: 'Auto',
              subtitle: 'Automatically decide if commands run.',
              selected: preset == 'auto',
              onTap: () {
                _closeMenus();
                state.setPermissionPreset('auto');
              },
            ),
          ],
          _PermOptionRow(
            icon: Icons.shield_outlined,
            title: 'Turbo',
            subtitle: 'Run all commands without restrictions.',
            selected: preset == 'turbo',
            fromSettings: preset == 'turbo',
            onTap: () {
              _closeMenus();
              state.setPermissionPreset('turbo');
            },
          ),
          const HubMenuDivider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 2),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 14, color: HubColors.textDim),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    state.autoPermissionAvailable
                        ? 'Auto uses the terminal sandbox to decide which commands are safe.'
                        : "Auto needs the terminal sandbox, which isn't available on this host.",
                    style: hubText(
                      11.5,
                      color: HubColors.textDim,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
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
    Color? color,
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
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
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
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hubText(12.5, color: color ?? HubColors.textBody),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.expand_more, size: 13, color: HubColors.textFaint),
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
            behavior: HitTestBehavior.opaque,
            onTap: _toggleModelMenu,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(6),
                color: _modelOpen ? HubColors.hover : Colors.transparent,
                border: Border.all(
                  color: _modelFocused ? HubColors.accent : Colors.transparent,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ShaderMask(
                    shaderCallback: (bounds) => const LinearGradient(
                      colors: [
                        Color(0xFF60A5FA),
                        Color(0xFFC084FC),
                        Color(0xFFF472B6),
                      ],
                    ).createShader(bounds),
                    child: const Icon(
                      Icons.auto_awesome,
                      size: 15,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      state.selectedModel.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hubText(12.5, color: HubColors.textBody),
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(Icons.expand_more, size: 13, color: HubColors.textFaint),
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
            final folder = await _pickWorkspaceFolder(
              title: appL10n(context).openFolderTitle,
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

class _PermOptionRow extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final bool fromSettings;
  final VoidCallback onTap;

  const _PermOptionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.fromSettings = false,
  });

  @override
  State<_PermOptionRow> createState() => _PermOptionRowState();
}

class _PermOptionRowState extends State<_PermOptionRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: hubMotion(context, 110),
            curve: Curves.easeOut,
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            decoration: BoxDecoration(
              color: _hover ? HubColors.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    widget.icon,
                    size: 15,
                    color: _hover ? HubColors.textBody : HubColors.textDim,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: hubText(
                                12.5,
                                color: HubColors.textBody,
                                weight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (widget.fromSettings) ...[
                            const SizedBox(width: 8),
                            Text(
                              'From settings',
                              style: hubText(10.5, color: HubColors.textFaint),
                            ),
                            const SizedBox(width: 3),
                            Icon(
                              Icons.info_outline,
                              size: 11,
                              color: HubColors.textFaint,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle,
                        style: hubText(
                          11.5,
                          color: HubColors.textDim,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.selected)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      Icons.check,
                      size: 15,
                      color: HubColors.textBody,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Context-window usage readout for the selected model, shown next to the
/// send button in the composer (Antigravity 2.42 moved it out of the top bar).
class ContextUsageIndicator extends StatelessWidget {
  final AppState state;

  const ContextUsageIndicator({super.key, required this.state});

  static String _compact(int value) {
    if (value >= 1000000) {
      final m = value / 1000000;
      return '${m == m.roundToDouble() ? m.round() : m.toStringAsFixed(1)}M';
    }
    if (value >= 1000) {
      final k = value / 1000;
      final text = k >= 100 ? k.round().toString() : k.toStringAsFixed(1);
      return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text}k';
    }
    return value.toString();
  }

  @override
  Widget build(BuildContext context) {
    final used = state.estimatedTokens;
    final model = state.selectedModel;
    final max = model.contextTokens > 0 ? model.contextTokens : 0;
    final fraction = max <= 0 ? 0.0 : (used / max).clamp(0.0, 1.0);
    final percent = (fraction * 100).round();
    final color = fraction >= 0.9
        ? HubColors.red
        : (fraction >= 0.7 ? HubColors.amber : HubColors.accent);
    final text = max > 0
        ? '${_compact(used)} / ${_compact(max)}'
        : _compact(used);
    return Tooltip(
      message:
          'Context window $percent% full\n'
          'Context usage: $used / $max tokens ($percent%)\n'
          'Auto max context: ${model.label} (${_compact(max)} tokens)',
      decoration: BoxDecoration(
        color: HubColors.menu,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: HubColors.border),
      ),
      textStyle: hubText(11.5),
      child: Semantics(
        label: 'Context usage $percent percent, auto max $max tokens',
        child: Padding(
          key: const ValueKey('context-usage-indicator'),
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 16,
                height: 16,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: fraction),
                  duration: hubMotion(context, 220),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, _) => CircularProgressIndicator(
                    value: value,
                    strokeWidth: 2,
                    backgroundColor: HubColors.borderHi,
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                text,
                key: const ValueKey('context-usage-value'),
                style: hubText(10.5, color: HubColors.textFaint),
              ),
            ],
          ),
        ),
      ),
    );
  }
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

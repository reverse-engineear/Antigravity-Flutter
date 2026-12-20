import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

class TerminalPanel extends StatefulWidget {
  final AppState state;

  const TerminalPanel({super.key, required this.state});

  @override
  State<TerminalPanel> createState() => _TerminalPanelState();
}

class _TerminalPanelState extends State<TerminalPanel> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();
  final ScrollController _scroll = ScrollController();
  final List<String> _history = [];
  int _historyIndex = 0;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
    _input.addListener(_onInput);
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  int _lastLength = 0;

  void _onState() {
    final length = widget.state.terminalLog.length;
    if (length == _lastLength) return;
    _lastLength = length;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _onInput() {
    if (mounted) setState(() {});
  }

  void _submit() {
    final command = _input.text;
    if (command.trim().isEmpty) return;
    _input.clear();
    _history.add(command);
    _historyIndex = _history.length;
    widget.state.runTerminal(command);
  }

  void _recall(int delta) {
    if (_history.isEmpty) return;
    _historyIndex = (_historyIndex + delta).clamp(0, _history.length);
    _input.text = _historyIndex < _history.length
        ? _history[_historyIndex]
        : '';
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
  }

  String _profileName(String id) {
    if (id.isEmpty) return 'Default shell';
    return widget.state.terminalProfile(id)?.name ?? 'Missing profile';
  }

  Future<TerminalProfile?> _editProfile(TerminalProfile? existing) async {
    final name = TextEditingController(text: existing?.name ?? '');
    final shell = TextEditingController(text: existing?.shell ?? '');
    final cwd = TextEditingController(text: existing?.cwd ?? '');
    final env = TextEditingController(text: existing?.envText ?? '');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AgColors.surface,
        title: Text(existing == null ? 'New terminal profile' : 'Edit profile'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: name,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: shell,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Shell (optional)',
                    hintText: r'/bin/bash or /usr/bin/fish',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: cwd,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Starting directory',
                    hintText: 'empty = workspace, ~ or a relative path',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: env,
                  minLines: 3,
                  maxLines: 6,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                  decoration: const InputDecoration(
                    labelText: 'Environment (KEY=value per line)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final profile = saved == true
        ? TerminalProfile(
            id:
                existing?.id ??
                'term_profile_${DateTime.now().microsecondsSinceEpoch}',
            name: name.text.trim().isEmpty ? 'Profile' : name.text.trim(),
            shell: shell.text.trim(),
            cwd: cwd.text.trim(),
            env: TerminalProfile.parseEnv(env.text),
          )
        : null;
    name.dispose();
    shell.dispose();
    cwd.dispose();
    env.dispose();
    return profile;
  }

  Future<void> _manageProfiles() async {
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final profiles = widget.state.terminalProfiles;
          return AlertDialog(
            backgroundColor: AgColors.surface,
            title: const Text('Terminal profiles'),
            content: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'A profile chooses the shell, starting directory and '
                    'environment for a tab. The built-in shell is always '
                    'available.',
                    style: TextStyle(fontSize: 11.5, height: 1.45),
                  ),
                  const SizedBox(height: 8),
                  if (profiles.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'No custom profiles yet.',
                        style: TextStyle(fontSize: 12, color: AgColors.textDim),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final profile in profiles)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                profile.name,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              subtitle: Text(
                                [
                                  profile.shell.isEmpty
                                      ? 'default shell'
                                      : profile.shell,
                                  profile.cwd.isEmpty
                                      ? 'workspace'
                                      : profile.cwd,
                                  if (profile.env.isNotEmpty)
                                    '${profile.env.length} env var'
                                        '${profile.env.length == 1 ? '' : 's'}',
                                ].join(' · '),
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Edit',
                                    iconSize: 16,
                                    onPressed: () async {
                                      final updated = await _editProfile(
                                        profile,
                                      );
                                      if (updated == null) return;
                                      widget.state.saveTerminalProfile(updated);
                                      setDialogState(() {});
                                    },
                                    icon: const Icon(Icons.edit_outlined),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete',
                                    iconSize: 16,
                                    onPressed: () {
                                      widget.state.deleteTerminalProfile(
                                        profile.id,
                                      );
                                      setDialogState(() {});
                                    },
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  final created = await _editProfile(null);
                  if (created == null) return;
                  widget.state.saveTerminalProfile(created);
                  setDialogState(() {});
                },
                child: const Text('New profile'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _shareWithAgent() async {
    final transcript = widget.state.terminalTranscript();
    if (transcript.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This terminal has no output to share.')),
      );
      return;
    }
    final lines = transcript.split('\n');
    final preview = lines.length > 40
        ? '${lines.take(40).join('\n')}\n… ${lines.length - 40} more lines'
        : transcript;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AgColors.surface,
        title: const Text('Share terminal output with the agent?'),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'The last 200 lines of this tab (commands and output) are added '
                'to the conversation. Credential-shaped values are redacted. '
                'The agent will see them in your next message; nothing is sent '
                'to a provider until you send a prompt.',
                style: TextStyle(fontSize: 12, height: 1.5),
              ),
              const SizedBox(height: 10),
              Container(
                height: 180,
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AgColors.canvas,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AgColors.border),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    preview,
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: 'monospace',
                      height: 1.4,
                      color: AgColors.textDim,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Share'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final shared = widget.state.shareTerminalTranscript(maxLines: 200);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          shared == 0
              ? 'Nothing to share.'
              : 'Shared $shared terminal lines. Ask the agent about them.',
        ),
      ),
    );
  }

  Widget _profileMenu() {
    final tab = widget.state.terminalTab;
    final currentId = tab?.profileId ?? '';
    return PopupMenuButton<String>(
      tooltip: 'Terminal profile',
      onSelected: (value) {
        if (value == '__manage') {
          _manageProfiles();
        } else {
          widget.state.setTerminalProfile(value);
        }
      },
      itemBuilder: (context) => [
        CheckedPopupMenuItem(
          value: '',
          checked: currentId.isEmpty,
          child: const Text('Default shell', style: TextStyle(fontSize: 12)),
        ),
        for (final profile in widget.state.builtInTerminalProfiles)
          CheckedPopupMenuItem(
            value: profile.id,
            checked: currentId == profile.id,
            child: Text(profile.name, style: const TextStyle(fontSize: 12)),
          ),
        for (final profile in widget.state.terminalProfiles)
          CheckedPopupMenuItem(
            value: profile.id,
            checked: currentId == profile.id,
            child: Text(profile.name, style: const TextStyle(fontSize: 12)),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: '__manage',
          child: Text('Manage profiles…', style: TextStyle(fontSize: 12)),
        ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: AgColors.surfaceHi,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.account_tree_outlined,
              size: 12,
              color: AgColors.textDim,
            ),
            const SizedBox(width: 5),
            Text(
              _profileName(currentId),
              style: TextStyle(fontSize: 11, color: AgColors.textDim),
            ),
            Icon(Icons.arrow_drop_down, size: 14, color: AgColors.textDim),
          ],
        ),
      ),
    );
  }

  Widget _tabStrip() {
    final tabs = widget.state.terminalTabs;
    if (tabs.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 28,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          for (var index = 0; index < tabs.length; index++)
            _TerminalTabChip(
              label: tabs[index].title,
              active: index == widget.state.activeTerminal,
              onTap: () => widget.state.selectTerminal(index),
              onClose: tabs.length > 1
                  ? () => widget.state.closeTerminalTab(index)
                  : null,
            ),
        ],
      ),
    );
  }

  /// Empty and loading moments in the terminal use the same icon + title +
  /// explanation shape as the rest of the app, so the panel never looks dead.
  Widget _terminalState({
    required IconData icon,
    required String title,
    required String message,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 24, color: AgColors.textFaint),
              const SizedBox(height: 10),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: AgColors.textDim,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: AgColors.textFaint,
                ),
              ),
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 10),
                TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(
                    foregroundColor: AgColors.accent,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(
                    actionLabel,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 280,
      color: AgColors.canvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 50,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Icon(Icons.terminal, size: 15, color: AgColors.textDim),
                  const SizedBox(width: 8),
                  const Text(
                    'Terminal',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 10),
                  _profileMenu(),
                  const Spacer(),
                  IconSquareButton(
                    icon: Icons.upload_file_outlined,
                    tooltip: 'Share output with the agent',
                    onPressed: _shareWithAgent,
                  ),
                  IconSquareButton(
                    icon: Icons.add,
                    tooltip: 'New terminal',
                    onPressed: widget.state.newTerminal,
                  ),
                  IconSquareButton(
                    icon: Icons.delete_sweep_outlined,
                    tooltip: 'Clear terminal',
                    onPressed: widget.state.clearTerminal,
                  ),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Close terminal',
                    onPressed: widget.state.closeTerminal,
                  ),
                ],
              ),
            ),
          ),
          _tabStrip(),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            color: AgColors.amber.withValues(alpha: 0.08),
            child: Text(
              'Commands here run directly in your shell and bypass the agent '
              'sandbox, tool approvals and output redaction.',
              style: TextStyle(fontSize: 10.5, color: AgColors.amber),
            ),
          ),
          Divider(height: 1, thickness: 1, color: AgColors.border),
          Expanded(
            child: Container(
              color: AgColors.surface,
              child: widget.state.terminalTabs.isEmpty
                  ? _terminalState(
                      icon: Icons.terminal_outlined,
                      title: 'No terminal session',
                      message:
                          'Open a shell to run commands directly. This '
                          'bypasses the agent sandbox and approvals.',
                      actionLabel: 'New terminal',
                      onAction: () => widget.state.newTerminal(),
                    )
                  : widget.state.terminalLog.isEmpty
                  ? _terminalState(
                      icon: Icons.keyboard_outlined,
                      title: 'No output yet',
                      message:
                          'Run a command below. Output stays in this '
                          'session and is never sent to the agent unless '
                          'you share it.',
                    )
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.all(12),
                      itemCount: widget.state.terminalLog.length,
                      itemBuilder: (context, index) {
                        final line = widget.state.terminalLog[index];
                        final command = line.startsWith(r'$ ');
                        final exited = line.startsWith('[process exited');
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: SelectableText(
                            line,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              height: 1.45,
                              color: command
                                  ? AgColors.accent
                                  : exited
                                  ? AgColors.amber
                                  : AgColors.textDim,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
          Divider(height: 1, thickness: 1, color: AgColors.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
            child: Row(
              children: [
                Text(
                  '\$',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: AgColors.accent,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                          _recall(-1),
                      const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                          _recall(1),
                    },
                    child: TextField(
                      controller: _input,
                      focusNode: _focus,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        isDense: true,
                        hintText: 'Run a command…',
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _submit,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.keyboard_return,
                    size: 15,
                    color: AgColors.textDim,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TerminalTabChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback? onClose;

  const _TerminalTabChip({
    required this.label,
    required this.active,
    required this.onTap,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        margin: const EdgeInsets.only(right: 4),
        padding: const EdgeInsets.only(left: 9, right: 3),
        decoration: BoxDecoration(
          color: active ? AgColors.surfaceHi : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: active ? AgColors.text : AgColors.textFaint,
              ),
            ),
            if (onClose != null)
              IconButton(
                onPressed: onClose,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 18,
                  height: 18,
                ),
                icon: Icon(Icons.close, size: 11, color: AgColors.textFaint),
              )
            else
              const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}

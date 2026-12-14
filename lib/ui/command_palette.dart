import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'common.dart';
import 'agent_manager.dart';
import 'model_picker.dart';
import 'settings_dialog.dart';

class _PaletteAction {
  final String label;
  final String hint;
  final IconData icon;
  final Future<void> Function() run;

  const _PaletteAction({
    required this.label,
    required this.hint,
    required this.icon,
    required this.run,
  });
}

Future<void> showCommandPalette(BuildContext context, AppState state) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (context) => _CommandPalette(state: state),
  );
}

class _CommandPalette extends StatefulWidget {
  final AppState state;

  const _CommandPalette({required this.state});

  @override
  State<_CommandPalette> createState() => _CommandPaletteState();
}

class _CommandPaletteState extends State<_CommandPalette> {
  final TextEditingController _query = TextEditingController();
  final FocusNode _focus = FocusNode();
  int _selected = 0;

  late final List<_PaletteAction> _actions = [
    _PaletteAction(
      label: 'New conversation',
      hint: 'Start a fresh agent session',
      icon: Icons.add_comment_outlined,
      run: () async {
        Navigator.of(context).pop();
        widget.state.newConversation();
      },
    ),
    _PaletteAction(
      label: 'Agent manager',
      hint: 'Running and finished subagents across conversations',
      icon: Icons.hub_outlined,
      run: () async {
        Navigator.of(context).pop();
        await showAgentManager(context, widget.state);
      },
    ),
    _PaletteAction(
      label: 'Settings',
      hint: 'Workspace, keys, agents, MCP, rules',
      icon: Icons.tune,
      run: () async {
        Navigator.of(context).pop();
        await showSettingsDialog(context, widget.state);
      },
    ),
    _PaletteAction(
      label: 'Toggle agent panel',
      hint: 'Activity, subagents, artifacts, checkpoints',
      icon: Icons.view_sidebar_outlined,
      run: () async {
        Navigator.of(context).pop();
        widget.state.toggleRightPanel();
      },
    ),
    _PaletteAction(
      label: 'Toggle editor',
      hint: 'Workspace tree and code editor',
      icon: Icons.code,
      run: () async {
        Navigator.of(context).pop();
        widget.state.toggleEditor();
      },
    ),
    _PaletteAction(
      label: 'Toggle terminal',
      hint: 'Persistent shell in the workspace',
      icon: Icons.terminal,
      run: () async {
        Navigator.of(context).pop();
        await widget.state.toggleTerminal();
      },
    ),
    _PaletteAction(
      label: 'Switch model',
      hint: 'Open the model picker',
      icon: Icons.auto_awesome,
      run: () async {
        Navigator.of(context).pop();
        await showModelPicker(context, widget.state);
      },
    ),
    _PaletteAction(
      label: 'Reload rules',
      hint: 'Re-read AGENTS.md and .antigravity/rules.md',
      icon: Icons.rule,
      run: () async {
        Navigator.of(context).pop();
        await widget.state.reloadRules();
      },
    ),
    _PaletteAction(
      label: 'Reconnect MCP servers',
      hint: 'Refresh every configured server',
      icon: Icons.extension_outlined,
      run: () async {
        Navigator.of(context).pop();
        await widget.state.refreshMcp();
      },
    ),
  ];

  @override
  void dispose() {
    _query.dispose();
    _focus.dispose();
    super.dispose();
  }

  List<
      ({
        String label,
        String hint,
        IconData icon,
        Future<void> Function() run
      })> get _entries {
    final query = _query.text.trim().toLowerCase();
    final entries = <({
      String label,
      String hint,
      IconData icon,
      Future<void> Function() run
    })>[
      for (final action in _actions)
        if (query.isEmpty ||
            action.label.toLowerCase().contains(query) ||
            action.hint.toLowerCase().contains(query))
          (
            label: action.label,
            hint: action.hint,
            icon: action.icon,
            run: action.run,
          ),
      for (final conversation in widget.state.conversations)
        if (query.isNotEmpty &&
            (conversation.title.toLowerCase().contains(query) ||
                conversation.messages.any(
                  (message) => message.text.toLowerCase().contains(query),
                )))
          (
            label: conversation.title,
            hint:
                'Open conversation · ${conversation.messages.length} messages',
            icon: Icons.chat_bubble_outline,
            run: () async {
              Navigator.of(context).pop();
              widget.state.selectConversation(conversation.id);
            },
          ),
    ];
    return entries;
  }

  void _move(int delta) {
    final count = _entries.length;
    if (count == 0) return;
    setState(() => _selected = (_selected + delta).clamp(0, count - 1));
  }

  void _runSelected() {
    final entries = _entries;
    if (entries.isEmpty) return;
    final index = _selected.clamp(0, entries.length - 1);
    entries[index].run();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    if (_selected >= entries.length) _selected = 0;
    return Dialog(
      alignment: Alignment.topCenter,
      backgroundColor: AgColors.surface,
      insetPadding: const EdgeInsets.only(top: 120, left: 80, right: 80),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AgColors.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                    _move(1),
                const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                    _move(-1),
              },
              child: Focus(
                autofocus: true,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                  child: Row(
                    children: [
                      const Icon(Icons.search,
                          size: 16, color: AgColors.textDim),
                      const SizedBox(width: 9),
                      Expanded(
                        child: TextField(
                          controller: _query,
                          focusNode: _focus,
                          autofocus: true,
                          style: const TextStyle(fontSize: 13),
                          decoration: const InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            hintText: 'Search actions and conversations…',
                          ),
                          onChanged: (_) => setState(() => _selected = 0),
                          onSubmitted: (_) => _runSelected(),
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
              ),
            ),
            const Divider(height: 1, thickness: 1, color: AgColors.border),
            Flexible(
              child: entries.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No matching actions.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AgColors.textFaint,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      itemCount: entries.length,
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final active = index == _selected;
                        return InkWell(
                          onTap: () {
                            setState(() => _selected = index);
                            entry.run();
                          },
                          child: Container(
                            color: active
                                ? AgColors.surfaceHi
                                : Colors.transparent,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  entry.icon,
                                  size: 15,
                                  color:
                                      active ? AgColors.text : AgColors.textDim,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        entry.label,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      Text(
                                        entry.hint,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          color: AgColors.textFaint,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            const Divider(height: 1, thickness: 1, color: AgColors.border),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              alignment: Alignment.centerLeft,
              child: const Text(
                '↑↓ to navigate · Enter to run · Esc to close',
                style: TextStyle(fontSize: 10, color: AgColors.textFaint),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Placeholder to keep the palette's imports honest if the picker signature
/// changes; the real picker is `showModelPicker`.
Future<void> openModelPickerFromPalette(
  BuildContext context,
  AppState state,
) =>
    showModelPicker(context, state);

/// Conversations are matched by title and message text; keep the helper here so
/// the palette and sidebar share the same rule.
bool conversationMatches(Conversation conversation, String query) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return true;
  if (conversation.title.toLowerCase().contains(normalized)) return true;
  for (final message in conversation.messages) {
    if (message.text.toLowerCase().contains(normalized)) return true;
  }
  return false;
}

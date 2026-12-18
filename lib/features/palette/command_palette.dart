import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';
import '../agents/agent_manager.dart';
import '../automation/automation_panels.dart';
import '../browser/browser_panel.dart';
import '../computer/computer_panel.dart';
import '../help/help_dialog.dart';
import '../search/search_panel.dart';
import '../models/model_picker.dart';
import '../settings/settings_dialog.dart';
import '../ssh/ssh_panel.dart';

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
      label: 'Continue last conversation',
      hint: 'Carry this project\'s latest work into a new chat',
      icon: Icons.playlist_play,
      run: () async {
        final messenger = ScaffoldMessenger.maybeOf(context);
        Navigator.of(context).pop();
        final error = await widget.state.continuePreviousConversation();
        if (error != null) {
          messenger?.showSnackBar(SnackBar(content: Text(error)));
        }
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
      label: 'Help',
      hint: 'Commands, tools and permission rules',
      icon: Icons.help_outline,
      run: () async {
        Navigator.of(context).pop();
        await showHelpDialog(context);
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
      label: 'Search workspace',
      hint: 'Find text across files, with regex and replace',
      icon: Icons.manage_search,
      run: () async {
        Navigator.of(context).pop();
        await showSearchPanel(context, widget.state);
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
    _PaletteAction(
      label: 'Automation center',
      hint: 'Inbox, schedules, permissions, memory, skills and agents',
      icon: Icons.inbox_outlined,
      run: () async {
        Navigator.of(context).pop();
        await showAutomationCenter(context, widget.state);
      },
    ),
    _PaletteAction(
      label: 'Model battle',
      hint: 'Compare 2-4 models on the same prompt',
      icon: Icons.compare_arrows,
      run: () async {
        Navigator.of(context).pop();
        await showBattleDialog(context, widget.state);
      },
    ),
    _PaletteAction(
      label: 'Browser',
      hint: 'Tabs, downloads and the shared Chromium session',
      icon: Icons.public,
      run: () async {
        Navigator.of(context).pop();
        await showBrowserPanel(context, widget.state);
      },
    ),
    _PaletteAction(
      label: 'Computer use',
      hint: 'Live desktop view, click-to-click and keyboard input',
      icon: Icons.desktop_windows_outlined,
      run: () async {
        Navigator.of(context).pop();
        await showComputerPanel(context, widget.state);
      },
    ),
    _PaletteAction(
      label: 'Remote (SSH)',
      hint: 'Run commands on hosts from ~/.ssh/config',
      icon: Icons.dns_outlined,
      run: () async {
        Navigator.of(context).pop();
        await showSshPanel(context, widget.state);
      },
    ),
    _PaletteAction(
      label: 'MCP resources',
      hint: 'List resources and prompt templates from connected servers',
      icon: Icons.folder_open_outlined,
      run: () async {
        Navigator.of(context).pop();
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: AgColors.surface,
            title: const Text('MCP resources'),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: SelectableText(
                  '${widget.state.mcp.describeResources()}\n\n'
                  '${widget.state.mcp.describePrompts()}',
                  style: const TextStyle(fontSize: 12, height: 1.5),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        );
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
    ({String label, String hint, IconData icon, Future<void> Function() run})
  >
  get _entries {
    final query = _query.text.trim().toLowerCase();
    final entries =
        <
          ({
            String label,
            String hint,
            IconData icon,
            Future<void> Function() run,
          })
        >[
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
        side: BorderSide(color: AgColors.border),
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
                      Icon(Icons.search, size: 16, color: AgColors.textDim),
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
            Divider(height: 1, thickness: 1, color: AgColors.border),
            Flexible(
              child: entries.isEmpty
                  ? Padding(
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
                                  color: active
                                      ? AgColors.text
                                      : AgColors.textDim,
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
                                        style: TextStyle(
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
            Divider(height: 1, thickness: 1, color: AgColors.border),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              alignment: Alignment.centerLeft,
              child: Text(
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
Future<void> openModelPickerFromPalette(BuildContext context, AppState state) =>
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

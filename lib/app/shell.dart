import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../main.dart';
import '../core/models/models.dart';
import '../core/state/app_state.dart';
import '../core/theme.dart';
import '../features/agents/agent_manager.dart';
import '../features/chat/chat_view.dart';
import '../features/palette/command_palette.dart';
import '../features/computer/computer_panel.dart';
import '../features/search/search_panel.dart';
import '../core/ui/common.dart';
import '../features/chat/composer.dart';
import '../features/editor/editor_pane.dart';
import '../features/models/model_picker.dart';
import '../features/automation/automation_panels.dart';
import '../features/browser/browser_panel.dart';
import '../features/workspace/right_panel.dart';
import '../features/settings/settings_dialog.dart';
import '../features/terminal/terminal_panel.dart';

class Shell extends StatelessWidget {
  const Shell({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            showCommandPalette(context, state),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            showCommandPalette(context, state),
        const SingleActivator(
          LogicalKeyboardKey.keyF,
          control: true,
          shift: true,
        ): () => showSearchPanel(context, state),
        const SingleActivator(
          LogicalKeyboardKey.keyF,
          meta: true,
          shift: true,
        ): () => showSearchPanel(context, state),
        const SingleActivator(LogicalKeyboardKey.keyJ, control: true):
            state.toggleTerminal,
        const SingleActivator(LogicalKeyboardKey.keyJ, meta: true):
            state.toggleTerminal,
      },
      child: Focus(
        autofocus: true,
        child: PermissionGate(
          state: state,
          child: QuestionGate(
            state: state,
            child: Scaffold(
              body: Row(
            children: [
              _NavRail(state: state),
              const VerticalDivider(
                  width: 1, thickness: 1, color: AgColors.border),
              _Sidebar(state: state),
              const VerticalDivider(
                  width: 1, thickness: 1, color: AgColors.border),
              Expanded(
                child: Column(
                  children: [
                    _TopBar(state: state),
                    const Divider(
                        height: 1, thickness: 1, color: AgColors.border),
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              children: [
                                const Expanded(child: ChatView()),
                                Composer(state: state),
                              ],
                            ),
                          ),
                          if (state.editorOpen) ...[
                            const VerticalDivider(
                              width: 1,
                              thickness: 1,
                              color: AgColors.border,
                            ),
                            EditorPane(state: state),
                          ],
                          if (state.terminalOpen) ...[
                            const VerticalDivider(
                              width: 1,
                              thickness: 1,
                              color: AgColors.border,
                            ),
                            TerminalPanel(state: state),
                          ],
                          if (state.rightPanelOpen) ...[
                            const VerticalDivider(
                              width: 1,
                              thickness: 1,
                              color: AgColors.border,
                            ),
                            RightPanel(state: state),
                          ],
                        ],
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
      ),
    );
  }
}

class _NavRail extends StatelessWidget {
  final AppState state;

  const _NavRail({required this.state});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 62,
      color: AgColors.sidebar,
      child: Column(
        children: [
          const SizedBox(height: 14),
          const GradientAvatar(size: 30, text: 'A'),
          const SizedBox(height: 22),
          _RailButton(
            icon: Icons.forum_outlined,
            active: true,
            tooltip: 'Conversations',
            onTap: () {},
          ),
          _RailButton(
            icon: Icons.folder_copy_outlined,
            tooltip: 'Workspace & API keys',
            onTap: () => showSettingsDialog(context, state),
          ),
          _RailButton(
            icon: Icons.hub_outlined,
            tooltip: 'Agent manager',
            onTap: () => showAgentManager(context, state),
          ),
          _RailButton(
            icon: state.hub.inbox.unread > 0
                ? Icons.mark_email_unread_outlined
                : Icons.inbox_outlined,
            tooltip: 'Automation center (${state.hub.inbox.unread} unread)',
            onTap: () => showAutomationCenter(context, state),
          ),
          _RailButton(
            icon: Icons.compare_arrows,
            tooltip: 'Model battle',
            onTap: () => showBattleDialog(context, state),
          ),
          _RailButton(
            icon: Icons.search,
            tooltip: 'Search workspace (Ctrl+Shift+F)',
            onTap: () => showSearchPanel(context, state),
          ),
          _RailButton(
            icon: Icons.mouse_outlined,
            tooltip: 'Computer use',
            onTap: () => showComputerPanel(context, state),
          ),
          _RailButton(
            icon: Icons.public,
            active: state.browserActive,
            tooltip: 'Browser',
            onTap: () => showBrowserPanel(context, state),
          ),
          _RailButton(
            icon: Icons.code,
            active: state.editorOpen,
            tooltip: 'Editor',
            onTap: state.toggleEditor,
          ),
          _RailButton(
            icon: Icons.terminal,
            active: state.terminalOpen,
            tooltip: 'Terminal',
            onTap: state.toggleTerminal,
          ),
          _RailButton(
            icon: Icons.terminal_outlined,
            active: state.rightPanelOpen,
            tooltip: 'Agent panel',
            onTap: state.toggleRightPanel,
          ),
          const Spacer(),
          _RailButton(
            icon: Icons.tune_outlined,
            tooltip: 'Settings',
            onTap: () => showSettingsDialog(context, state),
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  final IconData icon;
  final bool active;
  final String tooltip;
  final VoidCallback onTap;

  const _RailButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: active ? AgColors.surfaceHi : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              size: 19,
              color: active ? AgColors.text : AgColors.textDim,
            ),
          ),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  final AppState state;

  const _Sidebar({required this.state});

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Conversation>>{};
    final now = DateTime.now();
    for (final conversation in state.conversations) {
      final delta = now.difference(conversation.updatedAt);
      final label = delta.inHours < 24
          ? 'Today'
          : delta.inDays < 2
              ? 'Yesterday'
              : delta.inDays < 8
                  ? 'Previous 7 days'
                  : 'Older';
      groups.putIfAbsent(label, () => []).add(conversation);
    }

    return Container(
      width: 264,
      color: AgColors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Antigravity',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                ),
                IconSquareButton(
                  icon: Icons.add,
                  tooltip: 'New conversation',
                  onPressed: state.streaming ? null : state.newConversation,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(
                color: AgColors.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AgColors.border),
              ),
              child: Row(
                children: [
                  const Icon(Icons.search, size: 14, color: AgColors.textFaint),
                  const SizedBox(width: 7),
                  const Expanded(
                    child: Text(
                      'Search conversations',
                      style: TextStyle(fontSize: 12, color: AgColors.textFaint),
                    ),
                  ),
                  Text(
                    '⌘K',
                    style: TextStyle(
                      fontSize: 10,
                      color: AgColors.textFaint.withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                for (final entry in groups.entries) ...[
                  SectionLabel(entry.key),
                  for (final conversation in entry.value)
                    _ConversationRow(
                      conversation: conversation,
                      selected: conversation.id == state.current?.id,
                      onTap: () => state.selectConversation(conversation.id),
                      onRename: (title) =>
                          state.renameConversation(conversation.id, title),
                      onDuplicate: () =>
                          state.duplicateConversation(conversation.id),
                      onDelete: () => state.deleteConversation(conversation.id),
                    ),
                ],
                if (groups.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No conversations yet.',
                      style: TextStyle(color: AgColors.textFaint, fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: AgColors.border),
          InkWell(
            onTap: () => showSettingsDialog(context, state),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(
                    Icons.folder_outlined,
                    size: 15,
                    color: AgColors.textDim,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      state.settings.workspacePath.isEmpty
                          ? 'No workspace selected'
                          : state.settings.workspacePath,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AgColors.textDim,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.keyboard_arrow_up,
                    size: 16,
                    color: AgColors.textFaint,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConversationRow extends StatelessWidget {
  final Conversation conversation;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<String> onRename;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  const _ConversationRow({
    required this.conversation,
    required this.selected,
    required this.onTap,
    required this.onRename,
    required this.onDuplicate,
    required this.onDelete,
  });

  Future<void> _rename(BuildContext context) async {
    final controller = TextEditingController(text: conversation.title);
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AgColors.surface,
        title: const Text('Rename conversation'),
        content: SizedBox(
          width: 380,
          child: TextField(
            controller: controller,
            autofocus: true,
            style: const TextStyle(fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'Title',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (value) => Navigator.pop(context, value),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            style: FilledButton.styleFrom(backgroundColor: AgColors.accent),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    if (title != null) onRename(title);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? AgColors.surfaceHi : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            children: [
              Icon(
                Icons.chat_bubble_outline,
                size: 13,
                color: selected ? AgColors.textDim : AgColors.textFaint,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  conversation.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: selected ? AgColors.text : AgColors.textDim,
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Conversation actions',
                padding: EdgeInsets.zero,
                iconSize: 14,
                icon: const Icon(
                  Icons.more_horiz,
                  size: 14,
                  color: AgColors.textFaint,
                ),
                color: AgColors.surfaceHi,
                onSelected: (action) {
                  switch (action) {
                    case 'rename':
                      _rename(context);
                    case 'duplicate':
                      onDuplicate();
                    case 'delete':
                      onDelete();
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'rename',
                    height: 34,
                    child: Text('Rename', style: TextStyle(fontSize: 12)),
                  ),
                  PopupMenuItem(
                    value: 'duplicate',
                    height: 34,
                    child: Text('Duplicate', style: TextStyle(fontSize: 12)),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    height: 34,
                    child: Text(
                      'Delete',
                      style: TextStyle(fontSize: 12, color: AgColors.red),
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

class _TopBar extends StatelessWidget {
  final AppState state;

  const _TopBar({required this.state});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      color: AgColors.canvas,
      child: Row(
        children: [
          const Icon(Icons.layers_outlined, size: 15, color: AgColors.textDim),
          const SizedBox(width: 8),
          Text(
            state.current?.title ?? 'New conversation',
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
          ),
          const SizedBox(width: 10),
          StatusPill(
            state.streaming ? state.runStatus : 'Ready',
            state.streaming ? AgColors.amber : AgColors.green,
          ),
          const Spacer(),
          IconSquareButton(
            icon: Icons.hub_outlined,
            tooltip: 'Agent manager',
            onPressed: () => showAgentManager(context, state),
          ),
          const SizedBox(width: 4),
          IconSquareButton(
            icon: Icons.inbox_outlined,
            tooltip: 'Automation center',
            onPressed: () => showAutomationCenter(context, state),
          ),
          const SizedBox(width: 4),
          IconSquareButton(
            icon: Icons.compare_arrows,
            tooltip: 'Model battle',
            onPressed: () => showBattleDialog(context, state),
          ),
          const SizedBox(width: 4),
          IconSquareButton(
            icon: Icons.public,
            tooltip: 'Browser',
            onPressed: () => showBrowserPanel(context, state),
          ),
          const SizedBox(width: 4),
          IconSquareButton(
            icon: Icons.manage_search,
            tooltip: 'Search workspace (Ctrl/Cmd+Shift+F)',
            onPressed: () => showSearchPanel(context, state),
          ),
          const SizedBox(width: 4),
          IconSquareButton(
            icon: Icons.search,
            tooltip: 'Command palette (Ctrl/Cmd+K)',
            onPressed: () => showCommandPalette(context, state),
          ),
          const SizedBox(width: 4),
          if (state.settings.autoApproveTools)
            const Padding(
              padding: EdgeInsets.only(right: 10),
              child: Text(
                'auto-approve on',
                style: TextStyle(fontSize: 11, color: AgColors.amber),
              ),
            ),
          IconSquareButton(
            icon: Icons.code,
            tooltip: 'Toggle editor',
            active: state.editorOpen,
            onPressed: state.toggleEditor,
          ),
          const SizedBox(width: 4),
          IconSquareButton(
            icon: Icons.view_sidebar_outlined,
            tooltip: 'Toggle agent panel',
            active: state.rightPanelOpen,
            onPressed: state.toggleRightPanel,
          ),
          const SizedBox(width: 4),
          IconSquareButton(
            icon: Icons.tune_outlined,
            tooltip: 'Settings',
            onPressed: () => showSettingsDialog(context, state),
          ),
          const SizedBox(width: 2),
          IconSquareButton(
            icon: Icons.more_horiz,
            tooltip: 'More',
            onPressed: () => showModelPicker(context, state),
          ),
        ],
      ),
    );
  }
}

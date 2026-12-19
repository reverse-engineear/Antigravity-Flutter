import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/state/app_state.dart';
import '../../core/services/locale.dart';
import '../../core/services/diagnostics.dart';
import '../../core/services/git.dart';
import '../../core/services/shortcuts.dart';
import '../browser/browser_panel.dart';
import '../palette/command_palette.dart';
import '../search/search_panel.dart';
import '../terminal/terminal_panel.dart';
import 'hub_automations.dart';
import 'hub_error.dart';
import 'hub_state.dart';
import 'hub_home.dart';
import 'hub_settings.dart';
import 'hub_ui.dart';
import 'token_speed_badge.dart';

class HubShell extends StatefulWidget {
  final AppState state;

  const HubShell({super.key, required this.state});

  @override
  State<HubShell> createState() => _HubShellState();
}

class _HubShellState extends State<HubShell> {
  bool _settingsOpen = false;
  int _settingsTab = 0;
  bool _rightPanelOpen = false;
  _SideTab? _sideTab;
  bool _automationsOpen = false;
  bool _sidebarOpen = true;

  void _openSettings([int tab = 0]) {
    setState(() {
      _settingsOpen = true;
      _settingsTab = tab;
    });
  }

  void _newConversation(AppState state) {
    state.newConversation();
    setState(() {
      _automationsOpen = false;
      _rightPanelOpen = false;
      _sideTab = null;
    });
  }

  void _select(AppState state, Conversation conversation) {
    state.selectConversation(conversation.id);
    setState(() => _automationsOpen = false);
  }

  /// Move the selection through the conversations shown in the sidebar.
  void _stepConversation(AppState state, int delta) {
    final conversations = state.conversations
        .where((c) => c.messages.isNotEmpty)
        .toList();
    if (conversations.isEmpty) return;
    final currentId = state.current?.id;
    var index = conversations.indexWhere((c) => c.id == currentId);
    if (index < 0) index = delta > 0 ? -1 : 0;
    final next = (index + delta) % conversations.length;
    _select(
      state,
      conversations[(next + conversations.length) % conversations.length],
    );
  }

  /// Run a remappable action. [kShortcutActions] is the only source of ids, so
  /// a switch branch here exists for every advertised shortcut.
  void _runShortcut(String id, AppState state) {
    switch (id) {
      case 'command_palette':
        showCommandPalette(context, state);
      case 'file_search':
        showSearchPanel(context, state);
      case 'new_conversation':
        _newConversation(state);
      case 'prev_conversation':
        _stepConversation(state, -1);
      case 'next_conversation':
        _stepConversation(state, 1);
      case 'settings':
        _openSettings(0);
      case 'shortcuts':
        _openSettings(HubSettingsModal.tabIndex('Shortcuts'));
      case 'stop_generation':
        if (state.streaming) state.stop();
      case 'toggle_sidebar':
        setState(() => _sidebarOpen = !_sidebarOpen);
      case 'toggle_panel':
        setState(() {
          _rightPanelOpen = !_rightPanelOpen;
          _sideTab = null;
        });
    }
  }

  Map<ShortcutActivator, VoidCallback> _shortcutBindings(AppState state) {
    final map = ShortcutMap(state.settings.shortcutOverrides);
    return {
      for (final action in kShortcutActions)
        if (map.parsedFor(action) case final binding?)
          binding.activator: () => _runShortcut(action.id, state),
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) => _buildBody(context, widget.state),
    );
  }

  Widget _buildBody(BuildContext context, AppState state) {
    return CallbackShortcuts(
      bindings: _shortcutBindings(state),
      child: Scaffold(
        backgroundColor: HubColors.chrome,
        body: Stack(
          children: [
            Row(
              children: [
                if (_sidebarOpen)
                  _Sidebar(
                    state: state,
                    automationsOpen: _automationsOpen,
                    onNewConversation: () => _newConversation(state),
                    onAutomations: () => setState(() {
                      _automationsOpen = true;
                      _settingsOpen = false;
                    }),
                    onPlugins: () =>
                        _openSettings(HubSettingsModal.tabIndex('Plugins')),
                    onSettings: () => _openSettings(0),
                    onSelect: (c) => _select(state, c),
                    onToggleSidebar: () =>
                        setState(() => _sidebarOpen = !_sidebarOpen),
                  ),
                Expanded(
                  child: Column(
                    children: [
                      _TitleBar(
                        state: state,
                        sidebarOpen: _sidebarOpen,
                        onToggleSidebar: () =>
                            setState(() => _sidebarOpen = !_sidebarOpen),
                        onTogglePanel: () => setState(() {
                          _rightPanelOpen = !_rightPanelOpen;
                          _sideTab = null;
                        }),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(1, 0, 7, 8),
                          child: Container(
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: HubColors.panel,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: HubColors.border),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _automationsOpen
                                      ? HubAutomations(state: state)
                                      : HubHome(
                                          state: state,
                                          conversationMode: true,
                                          onOpenSettings: _openSettings,
                                        ),
                                ),
                                if (_rightPanelOpen) ...[
                                  SizedBox(
                                    width: 574,
                                    child: _SidePanel(
                                      state: state,
                                      tab: _sideTab,
                                      onTab: (tab) => setState(() {
                                        _sideTab = _sideTab == tab ? null : tab;
                                      }),
                                      onPlugins: () => _openSettings(
                                        HubSettingsModal.tabIndex('Plugins'),
                                      ),
                                      onClose: () => setState(() {
                                        _rightPanelOpen = false;
                                        _sideTab = null;
                                      }),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_settingsOpen)
              HubSettingsModal(
                state: state,
                initialTab: _settingsTab,
                onClose: () => setState(() => _settingsOpen = false),
              ),
          ],
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  final AppState state;
  final bool automationsOpen;
  final VoidCallback onNewConversation;
  final VoidCallback onAutomations;
  final VoidCallback onPlugins;
  final VoidCallback onSettings;
  final ValueChanged<Conversation> onSelect;
  final VoidCallback onToggleSidebar;

  const _Sidebar({
    required this.state,
    required this.automationsOpen,
    required this.onNewConversation,
    required this.onAutomations,
    required this.onPlugins,
    required this.onSettings,
    required this.onSelect,
    required this.onToggleSidebar,
  });

  @override
  Widget build(BuildContext context) {
    final conversations = state.conversations
        .where((c) => c.messages.isNotEmpty)
        .toList();
    return Container(
      width: 256,
      color: HubColors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 40,
            child: Row(
              children: [
                const SizedBox(width: 20),
                Text(
                  appL10n(context).appTitle,
                  style: hubText(
                    13.5,
                    color: HubColors.textBody,
                    weight: FontWeight.w500,
                  ),
                ),
                const SizedBox(width: 8),
                HubIconButton(
                  icon: Icons.vertical_split_outlined,
                  size: 15,
                  box: 24,
                  tooltip: appL10n(context).hideSidebar,
                  onTap: onToggleSidebar,
                ),
                const Spacer(),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: GestureDetector(
              onTap: onNewConversation,
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: HubColors.hover,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(Icons.add, size: 15, color: HubColors.textBody),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        appL10n(context).newConversationTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: hubText(13.5, color: HubColors.textBody),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: HubRow(
              leading: Icon(Icons.schedule, size: 16, color: HubColors.textDim),
              label: appL10n(context).automations,
              selected: automationsOpen,
              onTap: onAutomations,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: HubRow(
              leading: Icon(
                Icons.extension_outlined,
                size: 16,
                color: HubColors.textDim,
              ),
              label: appL10n(context).plugins,
              onTap: onPlugins,
            ),
          ),
          const SizedBox(height: 15),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 10, 5),
            child: Row(
              children: [
                Text(
                  appL10n(context).projects,
                  style: hubText(12.5, color: HubColors.textDim),
                ),
                const Spacer(),
                _ProjectsMenu(state: state),
              ],
            ),
          ),
          for (final project in state.visibleProjects)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _ProjectRow(
                state: state,
                project: project,
                selected:
                    project.id == state.settings.activeProjectId &&
                    !automationsOpen,
                onOpen: () => state.selectProject(project.id),
                onNewConversation: () {
                  state.selectProject(project.id);
                  onNewConversation();
                },
                onSettings: () {
                  state.selectProject(project.id);
                  onSettings();
                },
              ),
            ),
          if (conversations.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 10, 4),
              child: Row(
                children: [
                  Text(
                    appL10n(context).conversations,
                    style: hubText(12.5, color: HubColors.textDim),
                  ),
                  const Spacer(),
                  HubIconButton(
                    icon: Icons.add,
                    size: 14,
                    box: 24,
                    tooltip: appL10n(context).newConversation,
                    onTap: onNewConversation,
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                itemCount: conversations.length,
                itemBuilder: (context, index) {
                  final conversation = conversations[index];
                  return HubRow(
                    label: conversation.title,
                    height: 30,
                    selected: conversation.id == state.current?.id,
                    onTap: () => onSelect(conversation),
                  );
                },
              ),
            ),
          ] else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                appL10n(context).noConversations,
                style: hubText(11.5, color: HubColors.textDim, height: 1.5),
              ),
            ),
            const Spacer(),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
            child: HubRow(
              leading: Icon(
                Icons.settings_outlined,
                size: 16,
                color: HubColors.textDim,
              ),
              label: appL10n(context).settings,
              onTap: onSettings,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProjectRow extends StatefulWidget {
  final AppState state;
  final ProjectInfo project;
  final bool selected;
  final VoidCallback onOpen;
  final VoidCallback onNewConversation;
  final VoidCallback onSettings;

  const _ProjectRow({
    required this.state,
    required this.project,
    required this.selected,
    required this.onOpen,
    required this.onNewConversation,
    required this.onSettings,
  });

  @override
  State<_ProjectRow> createState() => _ProjectRowState();
}

class _ProjectRowState extends State<_ProjectRow> {
  bool _hover = false;

  Future<void> _rename() async {
    final controller = TextEditingController(text: widget.project.name);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => HubDialog(
        title: 'Rename project',
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            style: hubText(13),
            decoration: InputDecoration(
              hintText: 'Project name',
              hintStyle: hubText(12.5, color: HubColors.textFaint),
              filled: true,
              fillColor: HubColors.input,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: HubColors.borderHi),
              ),
            ),
          ),
        ],
        actions: [
          HubGhostButton(
            label: appL10n(context).cancel,
            onTap: () => Navigator.of(context).pop(),
          ),
          HubPrimaryButton(
            label: appL10n(context).rename,
            onTap: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
    if (value != null) widget.state.renameProject(widget.project.id, value);
  }

  Future<void> _remove() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => HubDialog(
        title: 'Remove project',
        subtitle:
            'Removes ${widget.project.name} from the sidebar. Files on disk are not deleted.',
        children: [
          Text(
            widget.project.path,
            style: hubText(12.5, color: HubColors.textDim),
          ),
        ],
        actions: [
          HubGhostButton(
            label: appL10n(context).cancel,
            onTap: () => Navigator.of(context).pop(false),
          ),
          HubPrimaryButton(
            label: 'Remove',
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (confirmed == true) widget.state.removeProject(widget.project.id);
  }

  void _action(String value) {
    switch (value) {
      case 'new':
        widget.onNewConversation();
      case 'open':
        widget.onOpen();
      case 'settings':
        widget.onSettings();
      case 'rename':
        _rename();
      case 'duplicate':
        widget.state.duplicateProject(widget.project.id);
      case 'archive':
        widget.state.setProjectArchived(
          widget.project.id,
          !widget.project.archived,
        );
      case 'remove':
        _remove();
    }
  }

  @override
  Widget build(BuildContext context) {
    final project = widget.project;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Container(
        height: 30,
        padding: const EdgeInsets.only(left: 8, right: 2),
        decoration: BoxDecoration(
          color: widget.selected
              ? HubColors.selected
              : (_hover ? HubColors.hover : Colors.transparent),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onOpen,
                child: Row(
                  children: [
                    Icon(
                      project.archived
                          ? Icons.inventory_2_outlined
                          : Icons.folder_outlined,
                      size: 15,
                      color: HubColors.textDim,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        project.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: hubText(13.5, color: HubColors.textBody),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            AnimatedOpacity(
              opacity: _hover ? 1 : 0,
              duration: const Duration(milliseconds: 100),
              child: PopupMenuButton<String>(
                tooltip: appL10n(context).projectActions,
                padding: EdgeInsets.zero,
                icon: Icon(Icons.more_vert, size: 14, color: HubColors.textDim),
                iconSize: 14,
                color: HubColors.menu,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: HubColors.borderHi),
                ),
                onSelected: _action,
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'new',
                    height: 34,
                    child: Text(
                      'New Conversation',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'open',
                    height: 34,
                    child: Text(
                      'Open Project',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'settings',
                    height: 34,
                    child: Text(
                      'Project Settings',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'rename',
                    height: 34,
                    child: Text('Rename…', style: TextStyle(fontSize: 12.5)),
                  ),
                  PopupMenuItem(
                    value: 'duplicate',
                    height: 34,
                    child: Text(
                      appL10n(context).duplicate,
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'archive',
                    height: 34,
                    child: Text(
                      project.archived ? 'Unarchive' : 'Archive',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  const PopupMenuDivider(),
                  PopupMenuItem(
                    value: 'remove',
                    height: 34,
                    child: Text(
                      'Remove Project',
                      style: TextStyle(fontSize: 12.5, color: HubColors.red),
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

class _ProjectsMenu extends StatelessWidget {
  final AppState state;

  const _ProjectsMenu({required this.state});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupMenuButton<String>(
          tooltip: appL10n(context).sortAndFilter,
          padding: EdgeInsets.zero,
          splashRadius: 12,
          icon: Icon(Icons.filter_list, size: 15, color: HubColors.textDim),
          iconSize: 15,
          color: HubColors.menu,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: HubColors.borderHi),
          ),
          onSelected: (value) {
            if (value == 'archived') {
              state.setShowArchivedProjects(!state.showArchivedProjects);
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              height: 34,
              child: Text('Group By Project', style: TextStyle(fontSize: 12.5)),
            ),
            PopupMenuItem(
              height: 34,
              child: Text(
                'Sort Conversations: Last Updated',
                style: TextStyle(fontSize: 12.5),
              ),
            ),
            PopupMenuItem(
              height: 34,
              child: Text(
                'Sort Projects: Custom Order',
                style: TextStyle(fontSize: 12.5),
              ),
            ),
            PopupMenuDivider(),
            PopupMenuItem(
              height: 34,
              child: Text('Filter', style: TextStyle(fontSize: 12.5)),
            ),
            PopupMenuItem(
              height: 34,
              child: Text('Display', style: TextStyle(fontSize: 12.5)),
            ),
            PopupMenuItem(
              height: 34,
              child: Text(
                appL10n(context).autoPin,
                style: TextStyle(fontSize: 12.5),
              ),
            ),
            PopupMenuItem(
              value: 'archived',
              height: 34,
              child: Row(
                children: [
                  if (state.showArchivedProjects)
                    Padding(
                      padding: EdgeInsets.only(right: 6),
                      child: Icon(
                        Icons.check,
                        size: 14,
                        color: HubColors.textBody,
                      ),
                    ),
                  Text(
                    appL10n(context).archivedOnly,
                    style: TextStyle(fontSize: 12.5),
                  ),
                ],
              ),
            ),
            PopupMenuItem(
              height: 34,
              child: Text(
                appL10n(context).markAllAsRead,
                style: TextStyle(fontSize: 12.5),
              ),
            ),
          ],
        ),
        HubIconButton(
          icon: Icons.create_new_folder_outlined,
          size: 15,
          box: 26,
          tooltip: appL10n(context).newProject,
          onTap: () => _newProject(context),
        ),
      ],
    );
  }

  Future<void> _newProject(BuildContext context) async {
    final controller = TextEditingController(
      text: state.settings.workspacePath,
    );
    final path = await showDialog<String>(
      context: context,
      builder: (context) => HubDialog(
        title: 'New project',
        subtitle: 'Choose the folder this project lives in.',
        children: [
          TextField(
            controller: controller,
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
          ),
        ],
        actions: [
          HubGhostButton(
            label: appL10n(context).cancel,
            onTap: () => Navigator.of(context).pop(),
          ),
          HubPrimaryButton(
            label: appL10n(context).newConversationTitle,
            onTap: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
    if (path != null && path.trim().isNotEmpty) {
      state.addProject('', path.trim());
    }
  }
}

class _TitleBar extends StatelessWidget {
  final AppState state;
  final bool sidebarOpen;
  final VoidCallback onTogglePanel;
  final VoidCallback onToggleSidebar;

  const _TitleBar({
    required this.state,
    required this.sidebarOpen,
    required this.onToggleSidebar,
    required this.onTogglePanel,
  });

  @override
  Widget build(BuildContext context) {
    final conversation = state.current;
    final title = conversation != null && conversation.messages.isNotEmpty
        ? conversation.title
        : '';
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          if (!sidebarOpen) ...[
            HubIconButton(
              icon: Icons.view_sidebar_outlined,
              size: 16,
              box: 26,
              tooltip: appL10n(context).showSidebar,
              onTap: onToggleSidebar,
            ),
            const SizedBox(width: 6),
          ] else
            const SizedBox(width: 14),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: hubText(14, color: HubColors.textBody),
            ),
          ),
          if (title.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: appL10n(context).conversationActions,
              icon: Icon(Icons.more_vert, size: 16, color: HubColors.textDim),
              color: HubColors.menu,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: HubColors.borderHi),
              ),
              onSelected: (value) {
                final current = state.current;
                if (current == null) return;
                switch (value) {
                  case 'rename':
                    _rename(context, current);
                  case 'duplicate':
                    state.duplicateConversation(current.id);
                  case 'delete':
                    state.deleteConversation(current.id);
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'rename',
                  height: 34,
                  child: Text(
                    appL10n(context).rename,
                    style: TextStyle(fontSize: 12.5),
                  ),
                ),
                PopupMenuItem(
                  value: 'duplicate',
                  height: 34,
                  child: Text(
                    appL10n(context).duplicate,
                    style: TextStyle(fontSize: 12.5),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  height: 34,
                  child: Text(
                    appL10n(context).delete,
                    style: TextStyle(fontSize: 12.5, color: HubColors.red),
                  ),
                ),
              ],
            ),
          const SizedBox(width: 4),
          TokenSpeedBadge(state: state),
          const SizedBox(width: 2),
          HubIconButton(
            icon: Icons.vertical_split_outlined,
            size: 16,
            box: 26,
            tooltip: appL10n(context).toggleSidePanel,
            onTap: onTogglePanel,
          ),
          HubIconButton(
            icon: Icons.crop_square,
            size: 14,
            box: 26,
            tooltip: appL10n(context).compactWindow,
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Future<void> _rename(BuildContext context, Conversation conversation) async {
    final controller = TextEditingController(text: conversation.title);
    final title = await showDialog<String>(
      context: context,
      builder: (context) => HubDialog(
        title: appL10n(context).renameConversation,
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            style: hubText(13),
            decoration: InputDecoration(
              hintText: appL10n(context).title,
              border: OutlineInputBorder(),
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
            label: appL10n(context).rename,
            onTap: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
    if (title != null && title.trim().isNotEmpty) {
      state.renameConversation(conversation.id, title.trim());
    }
  }
}

enum _SideTab { review, files, terminal, browser, plugins }

class _SidePanel extends StatefulWidget {
  final AppState state;
  final _SideTab? tab;
  final ValueChanged<_SideTab> onTab;
  final VoidCallback onPlugins;
  final VoidCallback onClose;

  const _SidePanel({
    required this.state,
    required this.tab,
    required this.onTab,
    required this.onPlugins,
    required this.onClose,
  });

  @override
  State<_SidePanel> createState() => _SidePanelState();
}

class _SidePanelState extends State<_SidePanel> {
  final _search = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 34, 18, 6),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 38,
                  decoration: BoxDecoration(
                    color: HubColors.canvas,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _focus.hasFocus
                          ? HubColors.accent
                          : HubColors.borderHi,
                      width: _focus.hasFocus ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 10),
                      Icon(Icons.search, size: 15, color: HubColors.textDim),
                      const SizedBox(width: 7),
                      Expanded(
                        child: TextField(
                          controller: _search,
                          focusNode: _focus,
                          style: hubText(13),
                          cursorColor: HubColors.text,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            isDense: true,
                            border: InputBorder.none,
                            hintText: 'Search tabs, files and more',
                            hintStyle: hubText(13, color: HubColors.textFaint),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              PopupMenuButton<String>(
                tooltip: 'Panel actions',
                icon: Icon(Icons.more_vert, size: 16, color: HubColors.textDim),
                color: HubColors.menu,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: HubColors.borderHi),
                ),
                onSelected: (value) {
                  switch (value) {
                    case 'review':
                      widget.onTab(_SideTab.review);
                    case 'close':
                      widget.onClose();
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'review',
                    height: 34,
                    child: Text(
                      'Review changes',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'close',
                    height: 34,
                    child: Text(
                      'Close panel',
                      style: TextStyle(fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (widget.tab != null) ...[
          Divider(height: 1, thickness: 1, color: HubColors.border),
          Expanded(child: _tabBody()),
        ] else
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              children: [
                if (widget.state.settings.interfaceLayout != 'Knowledge Work')
                  _row(Icons.edit_note_outlined, 'Review', _SideTab.review),
                _row(
                  Icons.description_outlined,
                  widget.state.settings.interfaceLayout == 'Knowledge Work'
                      ? 'Folders'
                      : 'Open File',
                  _SideTab.files,
                ),
                if (widget.state.settings.interfaceLayout != 'Knowledge Work')
                  _row(Icons.terminal, 'Terminal', _SideTab.terminal),
                _row(Icons.public, 'Browser', _SideTab.browser),
                _row(Icons.extension_outlined, 'Plugins', _SideTab.plugins),
              ],
            ),
          ),
      ],
    );
  }

  Widget _row(IconData icon, String label, _SideTab tab) {
    final query = _search.text.trim().toLowerCase();
    if (query.isNotEmpty && !label.toLowerCase().contains(query)) {
      return const SizedBox.shrink();
    }
    return HubRow(
      leading: Icon(icon, size: 15, color: HubColors.textDim),
      label: label,
      height: 32,
      onTap: () {
        if (tab == _SideTab.plugins) {
          widget.onPlugins();
        } else {
          // Browser opens in place, the way the shipped hub loads it inside the
          // side panel rather than in a separate window.
          widget.onTab(tab);
        }
      },
    );
  }

  Widget _tabBody() {
    switch (widget.tab!) {
      case _SideTab.review:
        return _ReviewPane(state: widget.state);
      case _SideTab.terminal:
        return TerminalPanel(state: widget.state);
      case _SideTab.files:
        return _FilesPane(state: widget.state);
      case _SideTab.browser:
        return BrowserInline(state: widget.state);
      case _SideTab.plugins:
        return const SizedBox.shrink();
    }
  }
}

/// Review of the workspace's uncommitted changes: the same list the git panel
/// shows, rendered inside the hub's side panel so a conversation can be checked
/// without leaving the hub surface.
class _ReviewPane extends StatefulWidget {
  final AppState state;

  const _ReviewPane({required this.state});

  @override
  State<_ReviewPane> createState() => _ReviewPaneState();
}

class _ReviewPaneState extends State<_ReviewPane> {
  GitChange? _selected;
  GitResult? _diff;
  bool _loading = false;
  Map<String, ({int added, int removed})> _counts = const {};

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.state.gitStatus == null) widget.state.refreshGit();
      _loadCounts();
    });
  }

  /// Per-file +/- counts shown next to each change, like the desktop review
  /// list. Cheap (one git call) and refreshed with the status.
  Future<void> _loadCounts() async {
    final root = widget.state.settings.workspacePath.trim();
    if (root.isEmpty) return;
    final counts = await readGitNumstat(root);
    if (!mounted) return;
    setState(() => _counts = counts);
  }

  @override
  void dispose() {
    widget.state.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _open(GitChange change) async {
    final root = widget.state.settings.workspacePath.trim();
    setState(() {
      _selected = change;
      _diff = null;
      _loading = true;
    });
    final result = root.isEmpty
        ? const GitResult(false, 'No workspace is open.')
        : await readGitDiff(root, change.path, staged: change.staged);
    if (!mounted) return;
    setState(() {
      _diff = result;
      _loading = false;
    });
  }

  /// One-click repository creation from the review pane. A failure is not
  /// swallowed: `refreshGit` puts the reason back into the status error, which
  /// the state view shows on the next frame.
  Future<void> _initRepo() async {
    await widget.state.initGitRepo();
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.state.gitStatus;
    if (_selected != null) return _diffView(_selected!);
    final changes = status?.changes ?? const <GitChange>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  status == null || !status.isRepo
                      ? 'No repository'
                      : 'On ${status.branch.isEmpty ? 'HEAD' : status.branch}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: hubText(12, color: HubColors.textDim),
                ),
              ),
              HubIconButton(
                icon: Icons.refresh,
                tooltip: appL10n(context).refreshChanges,
                onTap: () => widget.state.refreshGit(),
              ),
            ],
          ),
        ),
        Expanded(
          child: changes.isEmpty
              ? (status == null
                    ? const HubStateView.loading(
                        title: 'Reading the workspace…',
                        message:
                            'Git status is refreshed when this panel opens.',
                        compact: true,
                      )
                    : status.isRepo
                    ? const HubStateView(
                        icon: Icons.check_circle_outline,
                        title: 'Nothing to review',
                        message: 'The working tree matches the last commit.',
                        compact: true,
                      )
                    : HubStateView(
                        icon: Icons.account_tree_outlined,
                        title: 'Not a git repository',
                        message:
                            status.error != null &&
                                status.error!.trim().isNotEmpty &&
                                status.error != 'Not a git repository.'
                            ? status.error!
                            : 'Initialize a repository here to review the '
                                  'agent’s changes.',
                        actionLabel: 'Initialize repository',
                        onAction: _initRepo,
                        compact: true,
                      ))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
                  children: [
                    for (final change in changes)
                      HubRow(
                        leading: SizedBox(
                          width: 16,
                          child: Text(
                            change.label,
                            style: hubText(
                              11.5,
                              color: _statusColor(change.label),
                            ),
                          ),
                        ),
                        label: change.path,
                        trailingWidget: _countsWidget(change),
                        height: 30,
                        onTap: () => _open(change),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  static Widget _gutter(int? number) => SizedBox(
    width: 34,
    child: Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Text(
        number?.toString() ?? '',
        textAlign: TextAlign.right,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 10.5,
          height: 1.55,
          color: HubColors.textFaint,
        ),
      ),
    ),
  );

  /// One diff line with its old/new line number and a tinted background for
  /// additions and removals.
  static Widget _diffRow(_DiffLine line) {
    final added = line.text.startsWith('+') && !line.text.startsWith('+++');
    final removed = line.text.startsWith('-') && !line.text.startsWith('---');
    final hunk = line.text.startsWith('@@');
    final color = added
        ? HubColors.green
        : removed
        ? HubColors.red
        : hunk
        ? HubColors.accent
        : HubColors.textBody;
    return Container(
      color: added
          ? HubColors.green.withValues(alpha: 0.10)
          : removed
          ? HubColors.red.withValues(alpha: 0.10)
          : null,
      child: Row(
        children: [
          _gutter(line.oldLine),
          _gutter(line.newLine),
          const SizedBox(width: 4),
          Text(
            line.text,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 11,
              height: 1.55,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  /// Numbers the hunks so the gutter shows real file line numbers.
  static List<_DiffLine> _numberDiff(String text) {
    final out = <_DiffLine>[];
    var oldLine = 0;
    var newLine = 0;
    final hunk = RegExp(r'^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@');
    for (final line in text.split('\n')) {
      final match = hunk.firstMatch(line);
      if (match != null) {
        oldLine = int.parse(match.group(1)!);
        newLine = int.parse(match.group(2)!);
        out.add(_DiffLine(line, null, null));
        continue;
      }
      if (line.startsWith('+++') || line.startsWith('---')) {
        // File headers, not content: no line numbers.
        out.add(_DiffLine(line, null, null));
      } else if (line.startsWith('+')) {
        out.add(_DiffLine(line, null, newLine));
        newLine++;
      } else if (line.startsWith('-')) {
        out.add(_DiffLine(line, oldLine, null));
        oldLine++;
      } else if (line.startsWith(' ')) {
        out.add(_DiffLine(line, oldLine, newLine));
        oldLine++;
        newLine++;
      } else {
        out.add(_DiffLine(line, null, null));
      }
    }
    return out;
  }

  Color _statusColor(String label) => switch (label) {
    'A' || 'U' || '?' => HubColors.green,
    'D' => HubColors.red,
    '!' => HubColors.amber,
    _ => HubColors.textDim,
  };

  Widget? _countsWidget(GitChange change) {
    final counts = _counts[change.path];
    if (counts == null) return null;
    if (counts.added == 0 && counts.removed == 0) return null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (counts.added > 0)
          Text('+${counts.added}', style: hubText(11, color: HubColors.green)),
        if (counts.added > 0 && counts.removed > 0) const SizedBox(width: 5),
        if (counts.removed > 0)
          Text('−${counts.removed}', style: hubText(11, color: HubColors.red)),
      ],
    );
  }

  Widget _diffView(GitChange change) {
    final text = _diff?.output ?? '';
    final lines = _numberDiff(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 8, 6),
          child: Row(
            children: [
              HubIconButton(
                icon: Icons.arrow_back,
                tooltip: appL10n(context).backToChanges,
                onTap: () => setState(() {
                  _selected = null;
                  _diff = null;
                }),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  change.path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: hubText(12.5),
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: HubColors.border),
        Expanded(
          child: _loading
              ? const Center(
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 1.6),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final longest = lines.fold<int>(
                      1,
                      (max, line) => math.max(max, line.text.length),
                    );
                    // Diffs are code: keep them on one line and scroll, like
                    // the editor the review panel mirrors.
                    final width = math.max(
                      constraints.maxWidth,
                      96 + longest * 6.9,
                    );
                    return SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: width,
                        height: constraints.maxHeight,
                        child: ListView.builder(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          itemCount: lines.length,
                          itemBuilder: (context, index) =>
                              _diffRow(lines[index]),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _FilesPane extends StatefulWidget {
  final AppState state;

  const _FilesPane({required this.state});

  @override
  State<_FilesPane> createState() => _FilesPaneState();
}

class _FilesPaneState extends State<_FilesPane> {
  List<FileSystemEntity> _entries = const [];
  String? _error;
  String _root = '';

  @override
  void initState() {
    super.initState();
    _load();
    widget.state.addListener(_onState);
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    super.dispose();
  }

  String get _rootFor => widget.state.settings.workspacePath.trim().isEmpty
      ? Directory.current.path
      : widget.state.settings.workspacePath;

  void _onState() {
    if (!mounted || _rootFor == _root) return;
    setState(_load);
  }

  /// Reads the first level of the workspace. The error is kept, not swallowed:
  /// an unreadable folder (permissions, a removed mount) is a state a user
  /// needs explained, not an empty-looking pane.
  void _load() {
    final root = _rootFor;
    final entries = <FileSystemEntity>[];
    String? error;
    try {
      entries.addAll(Directory(root).listSync().take(40));
    } catch (e) {
      error = '$e';
    }
    entries.sort((a, b) => a.path.compareTo(b.path));
    _root = root;
    _entries = entries;
    _error = error;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _root,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: hubText(11.5, color: HubColors.textFaint),
                ),
              ),
              HubIconButton(
                icon: Icons.refresh,
                tooltip: appL10n(context).reloadFolder,
                onTap: () => setState(_load),
              ),
            ],
          ),
        ),
        Expanded(
          child: _error != null
              ? HubStateView(
                  icon: Icons.folder_off_outlined,
                  title: 'Cannot read this folder',
                  message: ActionableError.fromMessage(
                    _error!,
                    context: 'file browser',
                  ).nextStep,
                  actionLabel: 'Try again',
                  onAction: () => setState(_load),
                  compact: true,
                )
              : _entries.isEmpty
              ? const HubStateView(
                  icon: Icons.folder_open,
                  title: 'This folder is empty',
                  message:
                      'Files the agent creates appear here. Choose '
                      'another workspace folder in Settings.',
                  compact: true,
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
                  children: [
                    for (final entry in _entries)
                      HubRow(
                        leading: Icon(
                          entry is Directory
                              ? Icons.folder_outlined
                              : Icons.description_outlined,
                          size: 15,
                          color: HubColors.textDim,
                        ),
                        label: entry.path.split('/').last,
                        height: 32,
                        onTap: entry is File
                            ? () => _preview(context, entry)
                            : null,
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Future<void> _preview(BuildContext context, File file) async {
    String text;
    try {
      final raw = await file.readAsString();
      text = raw.length > 20000 ? '${raw.substring(0, 20000)}\n…' : raw;
    } catch (e) {
      if (!context.mounted) return;
      await showErrorDialog(
        context,
        ActionableError.from(e, context: 'file preview'),
        logsPath: widget.state.settingsStore.storage.directoryPath ?? '',
        contextLabel: 'file preview',
        title: 'Cannot read file',
      );
      return;
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => HubDialog(
        title: file.path.split('/').last,
        subtitle: file.path,
        width: 760,
        children: [
          Container(
            constraints: const BoxConstraints(maxHeight: 460),
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: HubColors.input,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: HubColors.border),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                text,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11.5,
                  height: 1.55,
                  color: HubColors.textBody,
                ),
              ),
            ),
          ),
        ],
        actions: [
          HubPrimaryButton(
            label: 'Close',
            onTap: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }
}

/// One rendered line of a unified diff, with the file line numbers it maps to.
class _DiffLine {
  final String text;
  final int? oldLine;
  final int? newLine;

  const _DiffLine(this.text, this.oldLine, this.newLine);
}

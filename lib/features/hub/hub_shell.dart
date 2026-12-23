import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../core/models/models.dart';
import '../../core/services/browser.dart';
import '../../core/services/diagnostics.dart';
import '../../core/services/git.dart';
import '../../core/services/locale.dart';
import '../../core/services/native_dialog.dart';
import '../../core/services/shortcuts.dart';
import '../../core/services/updates.dart';
import '../../core/services/window_chrome.dart';
import '../../core/state/app_state.dart';
import '../../l10n/generated/app_localizations.dart';
import '../browser/browser_panel.dart';
import '../palette/command_palette.dart';
import '../search/search_panel.dart';
import '../terminal/terminal_panel.dart';
import 'hub_automations.dart';
import 'hub_error.dart';
import 'hub_home.dart';
import 'hub_settings.dart';
import 'hub_state.dart';
import 'hub_ui.dart';
import 'syntax.dart';
import 'token_speed_badge.dart';

class HubShell extends StatefulWidget {
  final AppState state;

  const HubShell({super.key, required this.state});

  @override
  State<HubShell> createState() => _HubShellState();
}

class _HubShellState extends State<HubShell> {
  final GlobalKey<_SidePanelState> _sidePanelKey = GlobalKey<_SidePanelState>();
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

  void _openOutputFile(String path) {
    final clean = path.trim();
    if (clean.isEmpty) return;
    setState(() {
      _rightPanelOpen = true;
      _sideTab = null;
      _automationsOpen = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _sidePanelKey.currentState?.openPath(clean);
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
            Column(
              children: [
                _TopBar(
                  state: state,
                  sidebarOpen: _sidebarOpen,
                  onToggleSidebar: () =>
                      setState(() => _sidebarOpen = !_sidebarOpen),
                  onTogglePanel: () => setState(() {
                    _rightPanelOpen = !_rightPanelOpen;
                    _sideTab = null;
                  }),
                  onNewConversation: () => _newConversation(state),
                  onSearch: () => showSearchPanel(context, state),
                  onOpenSettings: _openSettings,
                  onStep: (delta) => _stepConversation(state, delta),
                  onOpenOverview: () => setState(() {
                    _rightPanelOpen = true;
                    _sideTab = null;
                  }),
                  panelOpen: _rightPanelOpen,
                  showBrowserTabs:
                      _rightPanelOpen && _sideTab == _SideTab.browser,
                ),
                Expanded(
                  child: Row(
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
                          onPlugins: () => _openSettings(
                            HubSettingsModal.tabIndex('Plugins'),
                          ),
                          onSettings: () => _openSettings(0),
                          onSelect: (c) => _select(state, c),
                        ),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            _sidebarOpen ? 0 : 8,
                            0,
                            8,
                            8,
                          ),
                          child: Container(
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              color: HubColors.panel,
                              borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(12),
                                topRight: Radius.circular(12),
                                bottomLeft: Radius.circular(6),
                                bottomRight: Radius.circular(6),
                              ),
                              border: Border.all(color: HubColors.border),
                            ),
                            child: LayoutBuilder(
                              builder: (context, constraints) {
                                final panelWidth =
                                    (constraints.maxWidth * 0.6703).clamp(
                                      380.0,
                                      900.0,
                                    );
                                return Row(
                                  children: [
                                    Expanded(
                                      child: AnimatedSwitcher(
                                        duration: hubMotion(context, 180),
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
                                                begin: const Offset(0.015, 0),
                                                end: Offset.zero,
                                              ).animate(curved),
                                              child: child,
                                            ),
                                          );
                                        },
                                        child: _automationsOpen
                                            ? HubAutomations(
                                                key: const ValueKey(
                                                  'automations',
                                                ),
                                                state: state,
                                              )
                                            : HubHome(
                                                key: const ValueKey('hub-home'),
                                                state: state,
                                                conversationMode: true,
                                                onOpenSettings: _openSettings,
                                                onOpenFile: _openOutputFile,
                                              ),
                                      ),
                                    ),
                                    AnimatedSwitcher(
                                      duration: hubMotion(context, 220),
                                      switchInCurve: Curves.easeOutCubic,
                                      switchOutCurve: Curves.easeInCubic,
                                      transitionBuilder: (child, animation) {
                                        final curved = CurvedAnimation(
                                          parent: animation,
                                          curve: Curves.easeOutCubic,
                                        );
                                        return SizeTransition(
                                          axis: Axis.horizontal,
                                          axisAlignment: -1,
                                          sizeFactor: curved,
                                          child: FadeTransition(
                                            opacity: curved,
                                            child: child,
                                          ),
                                        );
                                      },
                                      child: _rightPanelOpen
                                          ? SizedBox(
                                              key: const ValueKey(
                                                'side-panel-open',
                                              ),
                                              width: panelWidth,
                                              child: _SidePanel(
                                                key: _sidePanelKey,
                                                state: state,
                                                tab: _sideTab,
                                                onTab: (tab) => setState(() {
                                                  _sideTab = _sideTab == tab
                                                      ? null
                                                      : tab;
                                                }),
                                                onPlugins: () => _openSettings(
                                                  HubSettingsModal.tabIndex(
                                                    'Plugins',
                                                  ),
                                                ),
                                                onClose: () => setState(() {
                                                  _rightPanelOpen = false;
                                                  _sideTab = null;
                                                }),
                                              ),
                                            )
                                          : const SizedBox(
                                              key: ValueKey(
                                                'side-panel-closed',
                                              ),
                                            ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            AnimatedSwitcher(
              duration: hubMotion(context, 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) {
                final curved = CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeOutCubic,
                );
                return FadeTransition(
                  opacity: curved,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.97, end: 1).animate(curved),
                    child: child,
                  ),
                );
              },
              child: _settingsOpen
                  ? HubSettingsModal(
                      key: const ValueKey('hub-settings-open'),
                      state: state,
                      initialTab: _settingsTab,
                      onClose: () => setState(() => _settingsOpen = false),
                    )
                  : const SizedBox.shrink(key: ValueKey('hub-settings-closed')),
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

  const _Sidebar({
    required this.state,
    required this.automationsOpen,
    required this.onNewConversation,
    required this.onAutomations,
    required this.onPlugins,
    required this.onSettings,
    required this.onSelect,
  });

  List<Conversation> _sortedConversations() {
    final settings = state.settings;
    final list =
        state.conversations
            .where((c) => c.messages.isNotEmpty)
            .where((c) => !settings.sidebarArchivedOnly || c.archived)
            .toList()
          ..sort((a, b) {
            if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
            switch (settings.sidebarSortBy) {
              case 'created':
                return b.createdAt.compareTo(a.createdAt);
              case 'title':
                return a.title.toLowerCase().compareTo(b.title.toLowerCase());
              default:
                return b.updatedAt.compareTo(a.updatedAt);
            }
          });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = appL10n(context);
    final conversations = _sortedConversations();
    final groupBy = state.settings.sidebarGroupBy;
    final projectMode =
        groupBy == 'project' || groupBy == 'repo' || groupBy == 'environment';
    return Container(
      width: 256,
      color: HubColors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
            child: _SidebarPrimaryButton(
              label: l10n.newConversationTitle,
              onTap: onNewConversation,
            ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: HubRow(
              leading: Icon(Icons.schedule, size: 16, color: HubColors.textDim),
              label: l10n.automations,
              height: 36,
              selected: automationsOpen,
              onTap: onAutomations,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: HubRow(
              leading: Icon(
                Icons.grid_view_outlined,
                size: 16,
                color: HubColors.textDim,
              ),
              label: l10n.plugins,
              height: 36,
              onTap: onPlugins,
            ),
          ),
          const SizedBox(height: 17),
          if (projectMode) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 10, 5),
              child: Row(
                children: [
                  Text(
                    l10n.projects,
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
          ],
          if (conversations.isNotEmpty)
            _SessionSection(
              state: state,
              title: projectMode ? 'Idle' : _groupTitle(groupBy, l10n),
              conversations: conversations,
              currentId: state.current?.id,
              onSelect: onSelect,
              onNewConversation: onNewConversation,
              onSettings: onSettings,
              onPlugins: onPlugins,
              showViewMenu: !projectMode,
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Text('Idle', style: hubText(12.5, color: HubColors.textDim)),
                  const Spacer(),
                  if (projectMode)
                    HubIconButton(
                      icon: Icons.add_comment_outlined,
                      size: 14,
                      box: 24,
                      tooltip: l10n.newConversation,
                      onTap: onNewConversation,
                    )
                  else
                    HubIconButton(
                      icon: Icons.tune,
                      size: 14,
                      box: 24,
                      tooltip: 'Sort and group conversations',
                      onTap: onSettings,
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                l10n.noConversations,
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
              label: l10n.settings,
              onTap: onSettings,
            ),
          ),
        ],
      ),
    );
  }

  String _groupTitle(String groupBy, AppLocalizations l10n) {
    switch (groupBy) {
      case 'none':
        return 'All Conversations';
      default:
        return 'Idle';
    }
  }
}

class _SidebarPrimaryButton extends StatefulWidget {
  final String label;
  final VoidCallback onTap;

  const _SidebarPrimaryButton({required this.label, required this.onTap});

  @override
  State<_SidebarPrimaryButton> createState() => _SidebarPrimaryButtonState();
}

class _SidebarPrimaryButtonState extends State<_SidebarPrimaryButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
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
        child: AnimatedScale(
          scale: _pressed ? 0.985 : 1,
          duration: hubMotion(context, 80),
          child: AnimatedContainer(
            duration: hubMotion(context, 120),
            curve: Curves.easeOut,
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: _hover ? const Color(0xFF1D1D23) : const Color(0xFF15151A),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _hover ? HubColors.borderHi : HubColors.border,
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.add, size: 15, color: HubColors.textBody),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: hubText(13, color: HubColors.textBody),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2A2A2F),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'Ctrl+N',
                    style: hubText(10, color: HubColors.textDim),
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

class _SessionSection extends StatefulWidget {
  final AppState state;
  final List<Conversation> conversations;
  final String? currentId;
  final ValueChanged<Conversation> onSelect;
  final VoidCallback onNewConversation;
  final VoidCallback onSettings;
  final VoidCallback onPlugins;
  final String title;
  final bool showViewMenu;

  const _SessionSection({
    required this.state,
    required this.conversations,
    required this.currentId,
    required this.onSelect,
    required this.onNewConversation,
    required this.onSettings,
    required this.onPlugins,
    this.title = 'Idle',
    this.showViewMenu = false,
  });

  @override
  State<_SessionSection> createState() => _SessionSectionState();
}

class _SessionSectionState extends State<_SessionSection> {
  bool _showAll = false;
  bool _headerHover = false;
  bool _viewMenuOpen = false;
  static const int _collapsedCount = 6;

  String _relativeTime(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return 'now';
    if (diff.inHours < 1) return '${diff.inMinutes}m';
    if (diff.inDays < 1) return '${diff.inHours}h';
    return '${diff.inDays}d';
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.conversations;
    final visible = _showAll || all.length <= _collapsedCount
        ? all
        : all.take(_collapsedCount).toList();
    final hidden = all.length - visible.length;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MouseRegion(
            onEnter: (_) => setState(() => _headerHover = true),
            onExit: (_) => setState(() => _headerHover = false),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 10, 4),
              child: Row(
                children: [
                  Text(
                    widget.title,
                    style: hubText(12.5, color: HubColors.textDim),
                  ),
                  AnimatedOpacity(
                    opacity: (_headerHover || _viewMenuOpen) ? 1 : 0,
                    duration: hubMotion(context, 120),
                    child: Padding(
                      padding: const EdgeInsets.only(left: 2),
                      child: Icon(
                        Icons.expand_more,
                        size: 12,
                        color: HubColors.textFaint,
                      ),
                    ),
                  ),
                  const Spacer(),
                  IgnorePointer(
                    ignoring: !(_headerHover || _viewMenuOpen),
                    child: AnimatedOpacity(
                      opacity: (_headerHover || _viewMenuOpen) ? 1 : 0,
                      duration: hubMotion(context, 120),
                      child: HubIconButton(
                        icon: Icons.add_comment_outlined,
                        size: 14,
                        box: 24,
                        tooltip: appL10n(context).newConversation,
                        onTap: widget.onNewConversation,
                      ),
                    ),
                  ),
                  if (widget.showViewMenu)
                    _SidebarViewMenu(
                      state: widget.state,
                      onSettings: widget.onSettings,
                      onOpenChanged: (open) {
                        if (mounted) setState(() => _viewMenuOpen = open);
                      },
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              children: [
                for (final conversation in visible)
                  _ConversationRow(
                    key: ValueKey('conversation-row-${conversation.id}'),
                    state: widget.state,
                    conversation: conversation,
                    selected: conversation.id == widget.currentId,
                    relativeTime: _relativeTime(conversation.updatedAt),
                    onSelect: () => widget.onSelect(conversation),
                    onPlugins: widget.onPlugins,
                  ),
                if (hidden > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, top: 4),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => _showAll = true),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          'Show $hidden More',
                          style: hubText(12, color: HubColors.textFaint),
                        ),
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
}

/// The Idle header menu from Antigravity 2.42: Group By, Sort By,
/// Archived Only and Advanced.
class _SidebarViewMenu extends StatefulWidget {
  final AppState state;
  final VoidCallback onSettings;
  final ValueChanged<bool>? onOpenChanged;

  const _SidebarViewMenu({
    required this.state,
    required this.onSettings,
    this.onOpenChanged,
  });

  @override
  State<_SidebarViewMenu> createState() => _SidebarViewMenuState();
}

class _SidebarViewMenuState extends State<_SidebarViewMenu> {
  final MenuController _controller = MenuController();

  AppState get state => widget.state;

  String get _groupLabel {
    switch (state.settings.sidebarGroupBy) {
      case 'project':
        return 'Project';
      case 'repo':
        return 'Repo';
      case 'environment':
        return 'Environment';
      case 'none':
        return 'None';
      default:
        return 'Status';
    }
  }

  String get _sortLabel {
    switch (state.settings.sidebarSortBy) {
      case 'created':
        return 'Created';
      case 'title':
        return 'Title';
      default:
        return 'Last Updated';
    }
  }

  Widget _option(String label, VoidCallback onTap, {String? shortcut}) {
    return MenuItemButton(
      onPressed: () {
        _controller.close();
        onTap();
        if (mounted) setState(() {});
      },
      style: _hubMenuItemStyle(),
      trailingIcon: shortcut == null
          ? null
          : Text(shortcut, style: hubText(11, color: HubColors.textFaint)),
      child: Text(label, style: hubText(12.5, color: HubColors.textBody)),
    );
  }

  Widget _checkOption(String label, bool selected, VoidCallback onTap) {
    return MenuItemButton(
      onPressed: () {
        _controller.close();
        onTap();
        if (mounted) setState(() {});
      },
      style: _hubMenuItemStyle(),
      trailingIcon: selected
          ? Icon(Icons.check, size: 14, color: HubColors.textBody)
          : null,
      child: Text(label, style: hubText(12.5, color: HubColors.textBody)),
    );
  }

  Widget _submenu(String label, String value, List<Widget> children) {
    return SubmenuButton(
      style: _hubMenuItemStyle(),
      menuStyle: _hubMenuStyle().copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(190, 0)),
      ),
      trailingIcon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: hubText(11.5, color: HubColors.textFaint)),
          const SizedBox(width: 2),
          Icon(Icons.chevron_right, size: 14, color: HubColors.textDim),
        ],
      ),
      menuChildren: children,
      child: SizedBox(
        width: 164,
        child: Text(label, style: hubText(12.5, color: HubColors.textBody)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      controller: _controller,
      style: _hubMenuStyle().copyWith(
        minimumSize: const WidgetStatePropertyAll(Size(238, 0)),
      ),
      alignmentOffset: const Offset(0, 4),
      onOpen: () {
        widget.onOpenChanged?.call(true);
        if (mounted) setState(() {});
      },
      onClose: () {
        widget.onOpenChanged?.call(false);
        if (mounted) setState(() {});
      },
      menuChildren: [
        _submenu('Group By', _groupLabel, [
          _checkOption(
            'Project',
            state.settings.sidebarGroupBy == 'project',
            () => state.setSidebarGroupBy('project'),
          ),
          _checkOption(
            'Repo',
            state.settings.sidebarGroupBy == 'repo',
            () => state.setSidebarGroupBy('repo'),
          ),
          _checkOption(
            'Environment',
            state.settings.sidebarGroupBy == 'environment',
            () => state.setSidebarGroupBy('environment'),
          ),
          _checkOption(
            'Status',
            state.settings.sidebarGroupBy == 'status',
            () => state.setSidebarGroupBy('status'),
          ),
          _checkOption(
            'None',
            state.settings.sidebarGroupBy == 'none',
            () => state.setSidebarGroupBy('none'),
          ),
        ]),
        _submenu('Sort By', _sortLabel, [
          _checkOption(
            'Last Updated',
            state.settings.sidebarSortBy == 'updated',
            () => state.setSidebarSortBy('updated'),
          ),
          _checkOption(
            'Created',
            state.settings.sidebarSortBy == 'created',
            () => state.setSidebarSortBy('created'),
          ),
          _checkOption(
            'Title',
            state.settings.sidebarSortBy == 'title',
            () => state.setSidebarSortBy('title'),
          ),
        ]),
        _hubMenuLine(),
        MenuItemButton(
          onPressed: () =>
              state.setSidebarArchivedOnly(!state.settings.sidebarArchivedOnly),
          style: _hubMenuItemStyle(),
          trailingIcon: HubSwitch(
            value: state.settings.sidebarArchivedOnly,
            onChanged: (value) {
              state.setSidebarArchivedOnly(value);
              if (mounted) setState(() {});
            },
          ),
          child: Text(
            'Archived Only',
            style: hubText(12.5, color: HubColors.textBody),
          ),
        ),
        _hubMenuLine(),
        _submenu('Advanced', '', [
          _option('Reset Sidebar Defaults', () {
            state.setSidebarGroupBy('status');
            state.setSidebarSortBy('updated');
            state.setSidebarArchivedOnly(false);
          }),
          _option('Sidebar Settings…', widget.onSettings),
        ]),
      ],
      builder: (context, controller, _) => Tooltip(
        message: 'Sort and group conversations',
        waitDuration: const Duration(milliseconds: 420),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (controller.isOpen) {
              controller.close();
            } else {
              controller.open();
            }
          },
          child: Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _controller.isOpen ? HubColors.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(
              Icons.tune,
              size: 14,
              color: _controller.isOpen
                  ? HubColors.textBody
                  : HubColors.textDim,
            ),
          ),
        ),
      ),
    );
  }
}

/// Sidebar conversation row with hover actions and the Antigravity 3-dot menu.
class _ConversationRow extends StatefulWidget {
  final AppState state;
  final Conversation conversation;
  final bool selected;
  final String relativeTime;
  final VoidCallback onSelect;
  final VoidCallback onPlugins;

  const _ConversationRow({
    super.key,
    required this.state,
    required this.conversation,
    required this.selected,
    required this.relativeTime,
    required this.onSelect,
    required this.onPlugins,
  });

  @override
  State<_ConversationRow> createState() => _ConversationRowState();
}

class _ConversationRowState extends State<_ConversationRow> {
  bool _hover = false;
  final MenuController _menu = MenuController();

  MenuStyle get _menuStyle => MenuStyle(
    backgroundColor: WidgetStatePropertyAll(HubColors.menu),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
    elevation: const WidgetStatePropertyAll(14),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 4)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: HubColors.borderHi),
      ),
    ),
  );

  ButtonStyle _itemStyle({Color? color}) => ButtonStyle(
    foregroundColor: WidgetStatePropertyAll(color ?? HubColors.textBody),
    backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
    overlayColor: WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.focused)
          ? HubColors.hover
          : null,
    ),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
    minimumSize: const WidgetStatePropertyAll(Size(178, 28)),
    maximumSize: const WidgetStatePropertyAll(Size(320, 28)),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.compact,
    textStyle: WidgetStatePropertyAll(
      hubText(12.5, color: color ?? HubColors.textBody),
    ),
  );

  Widget _menuRow(IconData icon, String label, VoidCallback onTap) {
    return MenuItemButton(
      onPressed: () {
        _menu.close();
        onTap();
      },
      style: _itemStyle(),
      leadingIcon: Icon(icon, size: 14, color: HubColors.textDim),
      child: Text(label, style: hubText(12.5, color: HubColors.textBody)),
    );
  }

  Widget _submenu(
    BuildContext context,
    IconData icon,
    String label,
    List<Widget> children,
  ) {
    return SubmenuButton(
      style: _itemStyle(),
      menuStyle: _menuStyle,
      leadingIcon: Icon(icon, size: 14, color: HubColors.textDim),
      submenuIcon: WidgetStatePropertyAll(
        Icon(Icons.chevron_right, size: 14, color: HubColors.textDim),
      ),
      menuChildren: children,
      child: Text(label, style: hubText(12.5, color: HubColors.textBody)),
    );
  }

  Widget _divider() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Divider(height: 1, thickness: 1, color: HubColors.border),
  );

  String get _projectName {
    final conversation = widget.conversation;
    final state = widget.state;
    final path = conversation.workspace.trim().isNotEmpty
        ? conversation.workspace.trim()
        : state.settings.workspacePath.trim();
    for (final project in state.settings.projects) {
      if (project.path.trim() == path && project.name.trim().isNotEmpty) {
        return project.name;
      }
    }
    final clean = path.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    if (clean.isEmpty) return '';
    final slash = clean.lastIndexOf('/');
    return slash >= 0 && slash < clean.length - 1
        ? clean.substring(slash + 1)
        : clean;
  }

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

  void _copy(String text, String label) {
    if (text.trim().isEmpty) {
      _snack('Nothing to copy');
      return;
    }
    Clipboard.setData(ClipboardData(text: text));
    _snack('Copied $label');
  }

  Future<void> _rename() async {
    var value = widget.conversation.title;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => HubDialog(
        title: 'Rename conversation',
        children: [
          TextFormField(
            initialValue: widget.conversation.title,
            autofocus: true,
            style: hubText(13),
            decoration: InputDecoration(
              hintText: 'Title',
              hintStyle: hubText(12.5, color: HubColors.textFaint),
              filled: true,
              fillColor: HubColors.input,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: HubColors.borderHi),
              ),
            ),
            onChanged: (next) => value = next,
            onFieldSubmitted: (next) => Navigator.of(dialogContext).pop(next),
          ),
        ],
        actions: [
          HubGhostButton(
            label: appL10n(context).cancel,
            onTap: () => Navigator.of(dialogContext).pop(),
          ),
          HubPrimaryButton(
            label: appL10n(context).rename,
            onTap: () => Navigator.of(dialogContext).pop(value),
          ),
        ],
      ),
    );
    if (result != null && result.trim().isNotEmpty && mounted) {
      widget.state.renameConversation(widget.conversation.id, result);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => HubDialog(
        title: 'Delete conversation',
        subtitle: 'Are you sure? This action cannot be undone.',
        children: [
          Text(
            widget.conversation.title,
            style: hubText(13, color: HubColors.textBody),
          ),
        ],
        actions: [
          HubGhostButton(
            label: appL10n(context).cancel,
            onTap: () => Navigator.of(dialogContext).pop(false),
          ),
          HubPrimaryButton(
            label: appL10n(context).delete,
            onTap: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      widget.state.deleteConversation(widget.conversation.id);
    }
  }

  void _fork({String suffix = ' (fork)', String? workspace}) {
    final copy = widget.state.forkConversation(
      widget.conversation.id,
      title: '${widget.conversation.title}$suffix',
      workspace: workspace,
    );
    if (copy == null) {
      _snack('Could not fork conversation');
      return;
    }
    _snack('Forked conversation');
  }

  Future<void> _forkWorktree() async {
    final state = widget.state;
    final base = state.settings.workspacePath.trim();
    String? path;
    String? error;
    final hasGit =
        Directory('$base/.git').existsSync() || File('$base/.git').existsSync();
    if (base.isNotEmpty && hasGit) {
      final slug = widget.conversation.title
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-+|-+$'), '');
      final name = '${slug.isEmpty ? 'conversation' : slug}-fork';
      final parent = Directory(base).parent.path;
      final target = '$parent${Platform.pathSeparator}$name';
      error = await state.addGitWorktree(
        target,
        branch: name,
        createBranch: true,
      );
      if (error == null) path = target;
    }
    if (!mounted) return;
    final copy = state.forkConversation(
      widget.conversation.id,
      title: '${widget.conversation.title} (worktree)',
      workspace: path ?? base,
    );
    if (copy == null) {
      _snack('Could not fork conversation');
      return;
    }
    _snack(
      path != null ? 'Forked in a new git worktree' : 'Forked conversation',
    );
  }

  void _split(bool vertical) {
    final copy = widget.state.forkConversation(
      widget.conversation.id,
      title:
          '${widget.conversation.title} (${vertical ? 'vertical' : 'horizontal'} split)',
    );
    if (copy == null) {
      _snack('Could not split conversation');
      return;
    }
    _snack(
      vertical
          ? 'Split conversation vertically'
          : 'Split conversation horizontally',
    );
  }

  List<Widget> _menuChildren(BuildContext context) {
    final conversation = widget.conversation;
    final state = widget.state;
    return [
      _menuRow(Icons.edit_outlined, 'Rename', _rename),
      _menuRow(
        conversation.pinned ? Icons.push_pin : Icons.push_pin_outlined,
        conversation.pinned ? 'Unpin' : 'Pin',
        () =>
            state.setConversationPinned(conversation.id, !conversation.pinned),
      ),
      _menuRow(
        conversation.unread
            ? Icons.mark_email_read_outlined
            : Icons.mark_email_unread_outlined,
        conversation.unread ? 'Mark Read' : 'Mark Unread',
        () =>
            state.setConversationUnread(conversation.id, !conversation.unread),
      ),
      _menuRow(
        conversation.archived
            ? Icons.unarchive_outlined
            : Icons.archive_outlined,
        conversation.archived ? 'Unarchive' : 'Archive',
        () => state.setConversationArchived(
          conversation.id,
          !conversation.archived,
        ),
      ),
      _divider(),
      _submenu(context, Icons.call_split, 'Split', [
        _menuRow(
          Icons.vertical_split_outlined,
          'Split Conversation Vertically',
          () => _split(true),
        ),
        _menuRow(
          Icons.horizontal_split_outlined,
          'Split Conversation Horizontally',
          () => _split(false),
        ),
      ]),
      _divider(),
      _submenu(context, Icons.content_copy, 'Copy', [
        _menuRow(
          Icons.text_fields,
          'Conversation Name',
          () => _copy(conversation.title, 'conversation name'),
        ),
        _menuRow(
          Icons.tag,
          'Conversation ID',
          () => _copy(conversation.id, 'conversation ID'),
        ),
        _menuRow(
          Icons.folder_outlined,
          'Project Name',
          () => _copy(_projectName, 'project name'),
        ),
      ]),
      _submenu(context, Icons.fork_right, 'Fork', [
        _menuRow(Icons.fork_right, 'Fork Conversation', () => _fork()),
        _menuRow(
          Icons.folder_outlined,
          'Fork in Current Folder',
          () => _fork(workspace: state.settings.workspacePath),
        ),
        _menuRow(
          Icons.account_tree_outlined,
          'Fork in New Git Worktree',
          () => unawaited(_forkWorktree()),
        ),
      ]),
      _divider(),
      _submenu(context, Icons.extension_outlined, 'Plugins', [
        _menuRow(Icons.extension_outlined, 'Plugins', () {
          _menu.close();
          widget.onPlugins();
        }),
        _menuRow(Icons.hub_outlined, 'Swarm', () {
          _menu.close();
          widget.onPlugins();
        }),
      ]),
      _divider(),
      _menuRow(Icons.delete_outline, 'Delete', () => unawaited(_delete())),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final conversation = widget.conversation;
    final showActions = _hover || _menu.isOpen;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (conversation.unread) {
            widget.state.setConversationUnread(conversation.id, false);
          }
          widget.onSelect();
        },
        child: AnimatedContainer(
          duration: hubMotion(context, 110),
          curve: Curves.easeOut,
          height: 32,
          margin: const EdgeInsets.only(bottom: 2),
          padding: const EdgeInsets.only(left: 8, right: 2),
          decoration: BoxDecoration(
            color: widget.selected
                ? HubColors.selected
                : (_hover ? HubColors.hover : Colors.transparent),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              if (conversation.unread)
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(
                    color: HubColors.accent,
                    shape: BoxShape.circle,
                  ),
                ),
              if (conversation.pinned)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(
                    Icons.push_pin,
                    size: 11,
                    color: HubColors.textDim,
                  ),
                ),
              if (conversation.archived)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Icon(
                    Icons.archive_outlined,
                    size: 11,
                    color: HubColors.textFaint,
                  ),
                ),
              Expanded(
                child: Text(
                  conversation.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: hubText(
                    13.5,
                    color: conversation.archived
                        ? HubColors.textDim
                        : HubColors.textBody,
                  ),
                ),
              ),
              if (showActions)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HubIconButton(
                      icon: Icons.edit_outlined,
                      size: 13,
                      box: 22,
                      tooltip: 'Rename conversation',
                      onTap: () => unawaited(_rename()),
                    ),
                    HubIconButton(
                      icon: Icons.fork_right,
                      size: 13,
                      box: 22,
                      tooltip: 'Fork conversation',
                      onTap: () => _fork(),
                    ),
                    MenuAnchor(
                      controller: _menu,
                      useRootOverlay: true,
                      animated: true,
                      alignmentOffset: const Offset(0, 4),
                      style: _menuStyle,
                      onOpen: () {
                        if (mounted) setState(() {});
                      },
                      onClose: () {
                        if (mounted) setState(() {});
                      },
                      menuChildren: _menuChildren(context),
                      builder: (context, controller, child) => HubIconButton(
                        key: ValueKey('conversation-menu-${conversation.id}'),
                        icon: Icons.more_horiz,
                        size: 15,
                        box: 24,
                        tooltip: 'Conversation actions',
                        onTap: () {
                          if (controller.isOpen) {
                            controller.close();
                          } else {
                            controller.open();
                          }
                        },
                      ),
                    ),
                  ],
                )
              else
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    widget.relativeTime,
                    style: hubText(11.5, color: HubColors.textFaint),
                  ),
                ),
              if (showActions) const SizedBox(width: 2),
            ],
          ),
        ),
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
    String? path;
    if (NativeDialog.supportsFolderPicker) {
      final start = state.settings.workspacePath.trim();
      path = await NativeDialog.pickFolder(
        title: 'New project',
        initialDirectory: start.isEmpty ? null : start,
        confirmLabel: 'Select Folder',
      );
    } else {
      final controller = TextEditingController(
        text: state.settings.workspacePath,
      );
      path = await showDialog<String>(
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
    }
    if (path != null && path.trim().isNotEmpty) {
      state.addProject('', path.trim());
    }
  }
}

ButtonStyle _hubMenuItemStyle({Color? color}) => ButtonStyle(
  foregroundColor: WidgetStatePropertyAll(color ?? HubColors.textBody),
  backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
  overlayColor: WidgetStateProperty.resolveWith(
    (states) =>
        states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.focused)
        ? HubColors.hover
        : null,
  ),
  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
  minimumSize: const WidgetStatePropertyAll(Size(180, 28)),
  maximumSize: const WidgetStatePropertyAll(Size(320, 28)),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  visualDensity: VisualDensity.compact,
  textStyle: WidgetStatePropertyAll(
    hubText(12.5, color: color ?? HubColors.textBody),
  ),
);

MenuStyle _hubMenuStyle() => MenuStyle(
  backgroundColor: WidgetStatePropertyAll(HubColors.menu),
  surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
  elevation: const WidgetStatePropertyAll(14),
  padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 4)),
  shape: WidgetStatePropertyAll(
    RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(color: HubColors.borderHi),
    ),
  ),
);

Widget _hubMenuLine() => Padding(
  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
  child: Divider(height: 1, thickness: 1, color: HubColors.border),
);

/// The Antigravity 2.42 desktop chrome: one 44px frameless bar carrying the
/// logo menu, navigation, the centered thread breadcrumb and the window
/// controls. It replaces the stock Win32 caption and the old two-row header.
class _TopBar extends StatelessWidget {
  final AppState state;
  final bool sidebarOpen;
  final bool panelOpen;
  final VoidCallback onToggleSidebar;
  final VoidCallback onTogglePanel;
  final VoidCallback onNewConversation;
  final VoidCallback onSearch;
  final void Function([int tab]) onOpenSettings;
  final void Function(int delta) onStep;
  final VoidCallback onOpenOverview;
  final bool showBrowserTabs;

  const _TopBar({
    required this.state,
    required this.sidebarOpen,
    required this.panelOpen,
    required this.onToggleSidebar,
    required this.onTogglePanel,
    required this.onNewConversation,
    required this.onSearch,
    required this.onOpenSettings,
    required this.onStep,
    required this.onOpenOverview,
    this.showBrowserTabs = false,
  });

  String _folderName(String path) {
    final clean = path
        .trim()
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'/+$'), '');
    if (clean.isEmpty) return '';
    final slash = clean.lastIndexOf('/');
    return slash >= 0 && slash < clean.length - 1
        ? clean.substring(slash + 1)
        : clean;
  }

  Future<void> _rename(BuildContext context, Conversation conversation) async {
    var value = conversation.title;
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => HubDialog(
        title: 'Rename conversation',
        children: [
          TextFormField(
            initialValue: conversation.title,
            autofocus: true,
            style: hubText(13),
            decoration: InputDecoration(
              hintText: 'Title',
              hintStyle: hubText(12.5, color: HubColors.textFaint),
              filled: true,
              fillColor: HubColors.input,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: HubColors.borderHi),
              ),
            ),
            onChanged: (next) => value = next,
            onFieldSubmitted: (next) => Navigator.of(dialogContext).pop(next),
          ),
        ],
        actions: [
          HubGhostButton(
            label: appL10n(context).cancel,
            onTap: () => Navigator.of(dialogContext).pop(),
          ),
          HubPrimaryButton(
            label: appL10n(context).rename,
            onTap: () => Navigator.of(dialogContext).pop(value),
          ),
        ],
      ),
    );
    if (result != null && result.trim().isNotEmpty) {
      state.renameConversation(conversation.id, result);
    }
  }

  void _copy(String text, String label) {
    if (text.trim().isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
  }

  Widget _item(
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool disabled = false,
    Widget? trailing,
    bool showIcon = true,
  }) {
    return MenuItemButton(
      onPressed: disabled ? null : onTap,
      style: _hubMenuItemStyle(color: disabled ? HubColors.textFaint : null),
      leadingIcon: showIcon
          ? Icon(
              icon,
              size: 14,
              color: disabled ? HubColors.textFaint : HubColors.textDim,
            )
          : null,
      trailingIcon: trailing,
      child: Text(
        label,
        style: hubText(
          12.5,
          color: disabled ? HubColors.textFaint : HubColors.textBody,
        ),
      ),
    );
  }

  Widget _submenu(
    IconData icon,
    String label,
    List<Widget> children, {
    bool showIcon = true,
  }) {
    return SubmenuButton(
      style: _hubMenuItemStyle(),
      menuStyle: _hubMenuStyle(),
      leadingIcon: showIcon
          ? Icon(icon, size: 14, color: HubColors.textDim)
          : null,
      submenuIcon: WidgetStatePropertyAll(
        Icon(Icons.chevron_right, size: 14, color: HubColors.textDim),
      ),
      menuChildren: children,
      child: Text(label, style: hubText(12.5, color: HubColors.textBody)),
    );
  }

  List<Widget> _appItems(BuildContext context, VoidCallback close) => [
    _item(Icons.add_comment_outlined, 'New Conversation', () {
      close();
      onNewConversation();
    }),
    _item(Icons.search, 'Search Conversations', () {
      close();
      onSearch();
    }),
    _item(Icons.settings_outlined, appL10n(context).settings, () {
      close();
      onOpenSettings(0);
    }),
    _hubMenuLine(),
    _item(Icons.info_outline, 'Version $kAppVersion', () {}, disabled: true),
    _item(Icons.system_update_alt, 'Check for Updates', () {
      close();
      unawaited(state.checkForUpdates());
      onOpenSettings(HubSettingsModal.tabIndex('Application'));
    }),
  ];

  List<Widget> _conversationItems(
    BuildContext context,
    Conversation conversation,
    VoidCallback close,
  ) => [
    _item(Icons.edit_outlined, 'Rename', () {
      close();
      unawaited(_rename(context, conversation));
    }),
    _item(
      conversation.pinned ? Icons.push_pin : Icons.push_pin_outlined,
      conversation.pinned ? 'Unpin' : 'Pin',
      () {
        close();
        state.setConversationPinned(conversation.id, !conversation.pinned);
      },
    ),
    _item(
      conversation.unread
          ? Icons.mark_email_read_outlined
          : Icons.mark_email_unread_outlined,
      conversation.unread ? 'Mark Read' : 'Mark Unread',
      () {
        close();
        state.setConversationUnread(conversation.id, !conversation.unread);
      },
    ),
    _item(
      conversation.archived ? Icons.unarchive_outlined : Icons.archive_outlined,
      conversation.archived ? 'Unarchive' : 'Archive',
      () {
        close();
        state.setConversationArchived(conversation.id, !conversation.archived);
      },
    ),
    _hubMenuLine(),
    _submenu(Icons.call_split, 'Split', [
      _item(Icons.vertical_split_outlined, 'Split Conversation Vertically', () {
        close();
        state.forkConversation(
          conversation.id,
          title: '${conversation.title} (vertical split)',
        );
      }),
      _item(
        Icons.horizontal_split_outlined,
        'Split Conversation Horizontally',
        () {
          close();
          state.forkConversation(
            conversation.id,
            title: '${conversation.title} (horizontal split)',
          );
        },
      ),
    ]),
    _submenu(Icons.content_copy, 'Copy', [
      _item(Icons.text_fields, 'Conversation Name', () {
        close();
        _copy(conversation.title, 'conversation name');
      }),
      _item(Icons.tag, 'Conversation ID', () {
        close();
        _copy(conversation.id, 'conversation ID');
      }),
    ]),
    _submenu(Icons.fork_right, 'Fork', [
      _item(Icons.fork_right, 'Fork Conversation', () {
        close();
        state.forkConversation(
          conversation.id,
          title: '${conversation.title} (fork)',
        );
      }),
      _item(Icons.folder_outlined, 'Fork in Current Folder', () {
        close();
        state.forkConversation(
          conversation.id,
          title: '${conversation.title} (fork)',
          workspace: state.settings.workspacePath,
        );
      }),
    ]),
    _hubMenuLine(),
    _submenu(Icons.extension_outlined, 'Plugins', [
      _item(Icons.extension_outlined, 'Manage Plugins', () {
        close();
        onOpenSettings(HubSettingsModal.tabIndex('Plugins'));
      }),
    ]),
    _hubMenuLine(),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = appL10n(context);
    final conversation = state.current;
    final hasMessages =
        conversation != null && conversation.messages.isNotEmpty;
    final title = hasMessages ? conversation.title : '';
    final project =
        state.activeProject?.name ?? _folderName(state.settings.workspacePath);
    final updateReady =
        state.updatePhase == UpdatePhase.ready ||
        state.updatePhase == UpdatePhase.restart;

    final logo = _TopBarMenuButton(
      tooltip: 'Application menu',
      items: (close) => [
        _submenu(Icons.note_add_outlined, 'File', [
          _item(Icons.add_comment_outlined, 'New Conversation', () {
            close();
            onNewConversation();
          }, showIcon: false),
          _item(Icons.search, 'Search Conversations', () {
            close();
            onSearch();
          }, showIcon: false),
          _item(Icons.settings_outlined, l10n.settings, () {
            close();
            onOpenSettings(0);
          }, showIcon: false),
        ], showIcon: false),
        _submenu(Icons.zoom_in, 'Zoom', [
          _item(Icons.add, 'Zoom In', () {}, showIcon: false),
          _item(Icons.remove, 'Zoom Out', () {}, showIcon: false),
          _item(Icons.restart_alt, 'Reset Zoom', () {}, showIcon: false),
        ], showIcon: false),
        _hubMenuLine(),
        _item(
          Icons.info_outline,
          'Version $kAppVersion',
          () {},
          disabled: true,
          showIcon: false,
        ),
        _item(Icons.system_update_alt, 'Check for Updates', () {
          close();
          unawaited(state.checkForUpdates());
          onOpenSettings(HubSettingsModal.tabIndex('Application'));
        }, showIcon: false),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HubMark(size: 17, color: HubColors.textBody),
            const SizedBox(width: 3),
            Icon(Icons.expand_more, size: 13, color: HubColors.textDim),
          ],
        ),
      ),
    );

    final kebab = _TopBarMenuButton(
      tooltip: 'Application menu',
      items: (close) => [
        if (hasMessages) ..._conversationItems(context, conversation, close),
        ..._appItems(context, close),
      ],
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Icon(Icons.more_vert, size: 15, color: HubColors.textDim),
      ),
    );

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) => WindowChrome.startDrag(),
      child: Container(
        height: 46,
        color: HubColors.chrome,
        padding: const EdgeInsets.only(left: 6, right: 0),
        child: Row(
          children: [
            SizedBox(
              width: 250,
              child: Row(
                children: [
                  logo,
                  const SizedBox(width: 4),
                  HubIconButton(
                    icon: sidebarOpen
                        ? Icons.view_sidebar_outlined
                        : Icons.view_sidebar_outlined,
                    size: 16,
                    box: 28,
                    color: HubColors.textBody,
                    tooltip: sidebarOpen ? l10n.hideSidebar : l10n.showSidebar,
                    onTap: onToggleSidebar,
                  ),
                  const SizedBox(width: 6),
                  HubIconButton(
                    icon: Icons.arrow_back,
                    size: 16,
                    box: 28,
                    tooltip: 'Previous conversation',
                    onTap: () => onStep(-1),
                  ),
                  HubIconButton(
                    icon: Icons.arrow_forward,
                    size: 16,
                    box: 28,
                    tooltip: 'Next conversation',
                    onTap: () => onStep(1),
                  ),
                  const SizedBox(width: 6),
                  HubIconButton(
                    icon: Icons.search,
                    size: 16,
                    box: 28,
                    tooltip: 'Search conversations',
                    onTap: onSearch,
                  ),
                ],
              ),
            ),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanStart: (_) => WindowChrome.startDrag(),
                onDoubleTap: () => WindowChrome.toggleMaximize(),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: hasMessages
                      ? Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 560),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (project.isNotEmpty) ...[
                                  Flexible(
                                    child: Text(
                                      project,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: hubText(
                                        13,
                                        color: HubColors.textDim,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    ' / ',
                                    style: hubText(
                                      13,
                                      color: HubColors.textFaint,
                                    ),
                                  ),
                                ],
                                Flexible(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: hubText(
                                      13,
                                      color: HubColors.textBody,
                                      weight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (updateReady)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: GestureDetector(
                      onTap: () => onOpenSettings(
                        HubSettingsModal.tabIndex('Application'),
                      ),
                      child: Container(
                        height: 26,
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                        decoration: BoxDecoration(
                          color: HubColors.accent,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'Restart to Update →',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.white,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (state.streaming) ...[
                  TokenSpeedBadge(state: state, embedded: true),
                  const SizedBox(width: 4),
                ],
                if (showBrowserTabs) _BrowserTabsStrip(state: state),
                const SizedBox(width: 4),
                kebab,
                if (hasMessages)
                  HubIconButton(
                    key: const ValueKey('overview-panel-toggle'),
                    icon: Icons.view_quilt_outlined,
                    size: 16,
                    box: 28,
                    tooltip: 'Toggle Overview Panel Ctrl+Alt+O',
                    onTap: onOpenOverview,
                  ),
                const SizedBox(width: 2),
                HubIconButton(
                  icon: Icons.view_sidebar_outlined,
                  flipIcon: true,
                  size: 17,
                  box: 28,
                  color: panelOpen ? HubColors.textBody : null,
                  tooltip: l10n.toggleSidePanel,
                  onTap: onTogglePanel,
                ),
                const SizedBox(width: 6),
                if (WindowChrome.supported) ...[
                  _WindowControlButton(
                    key: const ValueKey('window-minimize'),
                    icon: Icons.minimize,
                    tooltip: 'Minimize',
                    onTap: WindowChrome.minimize,
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: WindowChrome.maximized,
                    builder: (context, maximized, _) => _WindowControlButton(
                      key: const ValueKey('window-maximize'),
                      icon: maximized ? Icons.filter_none : Icons.crop_square,
                      iconSize: maximized ? 11 : 10,
                      tooltip: maximized ? 'Restore' : 'Maximize',
                      onTap: WindowChrome.toggleMaximize,
                    ),
                  ),
                  _WindowControlButton(
                    key: const ValueKey('window-close'),
                    icon: Icons.close,
                    iconSize: 14,
                    tooltip: 'Close',
                    danger: true,
                    onTap: WindowChrome.close,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBarMenuButton extends StatefulWidget {
  final String tooltip;
  final List<Widget> Function(VoidCallback close) items;
  final Widget child;

  const _TopBarMenuButton({
    required this.tooltip,
    required this.items,
    required this.child,
  });

  @override
  State<_TopBarMenuButton> createState() => _TopBarMenuButtonState();
}

class _TopBarMenuButtonState extends State<_TopBarMenuButton> {
  final MenuController _controller = MenuController();
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      controller: _controller,
      style: _hubMenuStyle(),
      alignmentOffset: const Offset(0, 4),
      onOpen: () {
        if (mounted) setState(() {});
      },
      onClose: () {
        if (mounted) setState(() {});
      },
      menuChildren: [
        for (final item in widget.items(() => _controller.close()))
          Theme(
            data: Theme.of(context),
            child: Builder(builder: (_) => item),
          ),
      ],
      builder: (context, controller, _) => Tooltip(
        message: widget.tooltip,
        waitDuration: const Duration(milliseconds: 420),
        child: Semantics(
          button: true,
          label: widget.tooltip,
          child: Semantics(
            button: false,
            label: null,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() => _hover = false),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (controller.isOpen) {
                    controller.close();
                  } else {
                    controller.open();
                  }
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 110),
                  decoration: BoxDecoration(
                    color: _hover || _controller.isOpen
                        ? HubColors.hover
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WindowControlButton extends StatefulWidget {
  final IconData icon;
  final double iconSize;
  final String tooltip;
  final bool danger;
  final VoidCallback onTap;

  const _WindowControlButton({
    super.key,
    required this.icon,
    this.iconSize = 13,
    required this.tooltip,
    this.danger = false,
    required this.onTap,
  });

  @override
  State<_WindowControlButton> createState() => _WindowControlButtonState();
}

class _WindowControlButtonState extends State<_WindowControlButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 420),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOut,
            width: 44,
            height: 46,
            color: _hover
                ? (widget.danger
                      ? const Color(0xFFE5484D)
                      : const Color(0x1AFFFFFF))
                : Colors.transparent,
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: _hover && widget.danger
                  ? Colors.white
                  : const Color(0xFFC9C9CF),
            ),
          ),
        ),
      ),
    );
  }
}

class _BrowserTabsStrip extends StatefulWidget {
  final AppState state;

  const _BrowserTabsStrip({required this.state});

  @override
  State<_BrowserTabsStrip> createState() => _BrowserTabsStripState();
}

class _BrowserTabsStripState extends State<_BrowserTabsStrip> {
  Timer? _timer;
  List<BrowserTab> _tabs = const [];
  String? _activeId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final session = widget.state.browserSession;
    if (!mounted || _busy) return;
    if (session == null) {
      if (_tabs.isNotEmpty) setState(() => _tabs = const []);
      return;
    }
    try {
      final tabs = await session.tabs();
      if (!mounted) return;
      final active = session.targetId;
      if (_tabs.length != tabs.length ||
          _activeId != active ||
          (_tabs.isNotEmpty &&
              tabs.isNotEmpty &&
              _tabs.first.title != tabs.first.title)) {
        setState(() {
          _tabs = tabs;
          _activeId = active;
        });
      }
    } catch (_) {}
  }

  Future<void> _run(
    Future<void> Function(BrowserSession session) action,
  ) async {
    final session = widget.state.browserSession;
    if (session == null || _busy) return;
    setState(() => _busy = true);
    try {
      await action(session);
    } catch (_) {}
    if (mounted) setState(() => _busy = false);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (tabs.isNotEmpty) ...[
          const SizedBox(width: 4),
          for (final tab in tabs.take(4))
            Padding(
              padding: const EdgeInsets.only(right: 3),
              child: Container(
                height: 28,
                constraints: const BoxConstraints(maxWidth: 170),
                padding: const EdgeInsets.only(left: 8, right: 2),
                decoration: BoxDecoration(
                  color: tab.id == _activeId
                      ? HubColors.card
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: tab.id == _activeId
                        ? HubColors.border
                        : Colors.transparent,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        color: tab.id == _activeId
                            ? HubColors.accentSoft
                            : HubColors.hover,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        (tab.title.isEmpty ? tab.url : tab.title)
                            .characters
                            .first
                            .toUpperCase(),
                        style: TextStyle(
                          fontSize: 8,
                          color: tab.id == _activeId
                              ? HubColors.accent
                              : HubColors.textDim,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: GestureDetector(
                        onTap: () => _run((s) async {
                          await s.selectTab(tab.id);
                        }),
                        child: Text(
                          tab.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: hubText(
                            12,
                            color: tab.id == _activeId
                                ? HubColors.text
                                : HubColors.textDim,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 3),
                    InkWell(
                      onTap: () => _run((s) async {
                        await s.closeTab(tab.id);
                      }),
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          Icons.close,
                          size: 12,
                          color: HubColors.textDim,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          HubIconButton(
            icon: Icons.add,
            size: 15,
            box: 26,
            tooltip: 'New tab',
            onTap: _busy
                ? null
                : () => _run((s) async {
                    await s.newTab('');
                  }),
          ),
        ],
      ],
    );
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
    super.key,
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
  final List<String> _openFiles = [];
  int _activeFile = 0;
  bool _showFileWorkspace = false;
  bool _rawMode = false;
  bool _showAllTasks = false;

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

  String get _startDir {
    final workspace = widget.state.settings.workspacePath.trim();
    if (workspace.isNotEmpty && Directory(workspace).existsSync()) {
      return workspace;
    }
    return Directory.current.path;
  }

  String _resolvePath(String raw) {
    final path = raw.trim();
    if (path.isEmpty) return '';
    final absolute =
        path.startsWith('/') ||
        path.startsWith(r'\\') ||
        RegExp(r'^[A-Za-z]:').hasMatch(path);
    if (absolute) return path;
    final root = widget.state.settings.workspacePath.trim();
    if (root.isEmpty) return path;
    return '$root${Platform.pathSeparator}$path';
  }

  Future<void> _openFilePicker() async {
    String? path;
    if (NativeDialog.supportsFilePicker) {
      path = await NativeDialog.pickFile(
        title: 'Open File',
        initialDirectory: _startDir,
      );
    } else if (mounted) {
      path = await showDialog<String>(
        context: context,
        builder: (_) => _SideFilePickerDialog(root: _startDir),
      );
    }
    if (!mounted) return;
    final clean = path?.trim() ?? '';
    if (clean.isEmpty) return;
    _openPath(clean);
  }

  void openPath(String path) => _openPath(path);

  void _openPath(String path) {
    final clean = _resolvePath(path);
    if (clean.isEmpty) return;
    setState(() {
      final index = _openFiles.indexOf(clean);
      if (index < 0) {
        _openFiles.add(clean);
        _activeFile = _openFiles.length - 1;
      } else {
        _activeFile = index;
      }
      _showFileWorkspace = true;
      _rawMode = false;
    });
  }

  Future<void> _openPanelContextMenu(
    BuildContext context,
    Offset position,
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
      items: [
        for (final entry in const [
          ('review', 'Review changes'),
          ('files', 'Workspace files'),
          ('terminal', 'Terminal'),
          ('browser', 'Browser'),
          ('plugins', 'Plugins'),
          ('close', 'Close panel'),
        ])
          PopupMenuItem<String>(
            value: entry.$1,
            height: 30,
            child: Text(entry.$2, style: hubText(12.5)),
          ),
      ],
    );
    if (!mounted || selected == null) return;
    switch (selected) {
      case 'review':
        widget.onTab(_SideTab.review);
      case 'files':
        widget.onTab(_SideTab.files);
      case 'terminal':
        widget.onTab(_SideTab.terminal);
      case 'browser':
        widget.onTab(_SideTab.browser);
      case 'plugins':
        widget.onPlugins();
      case 'close':
        widget.onClose();
    }
  }

  void _closeFile(int index) {
    setState(() {
      _openFiles.removeAt(index);
      if (_openFiles.isEmpty) {
        _showFileWorkspace = false;
        _activeFile = 0;
      } else if (_activeFile >= _openFiles.length) {
        _activeFile = _openFiles.length - 1;
      } else if (index < _activeFile) {
        _activeFile--;
      }
    });
    if (_openFiles.isEmpty) widget.onClose();
  }

  Future<void> _askSideQuestion() async {
    final controller = TextEditingController();
    final question = await showDialog<String>(
      context: context,
      builder: (dialogContext) => HubDialog(
        title: 'Side Question',
        subtitle: 'Ask a quick question without changing the current thread.',
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            style: hubText(13),
            decoration: InputDecoration(
              hintText: 'What do you want to know?',
              hintStyle: hubText(12.5, color: HubColors.textFaint),
              filled: true,
              fillColor: HubColors.input,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: HubColors.borderHi),
              ),
            ),
            onSubmitted: (value) =>
                Navigator.of(dialogContext).pop(value.trim()),
          ),
        ],
        actions: [
          HubGhostButton(
            label: appL10n(context).cancel,
            onTap: () => Navigator.of(dialogContext).pop(),
          ),
          HubPrimaryButton(
            label: 'Ask',
            onTap: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || question == null || question.isEmpty) return;
    widget.state.newConversation();
    widget.state.seedPendingComposer(question);
  }

  List<({String title, bool done})> _backgroundTasks() {
    final items = <({String title, bool done})>[];
    for (final conversation in widget.state.conversations) {
      for (final task in conversation.tasks) {
        items.add((
          title: task.title,
          done: task.status == TaskStatus.completed,
        ));
      }
    }
    if (items.isEmpty) {
      for (final job in widget.state.jobs) {
        items.add((title: job.title, done: job.status == 'completed'));
      }
    }
    if (items.isEmpty) {
      final current = widget.state.current;
      if (current != null) {
        for (final message in current.messages) {
          for (final call in message.toolCalls) {
            if (call.name == 'run_command' || call.name == 'terminal') {
              final title =
                  (call.args['CommandLine'] ?? call.args['command'] ?? '')
                      .toString()
                      .trim();
              if (title.isNotEmpty) {
                items.add((
                  title: title,
                  done: call.status != ToolStatus.running,
                ));
              }
            }
          }
        }
      }
    }
    return items;
  }

  List<Attachment> _uploads() {
    final current = widget.state.current;
    if (current == null) return const [];
    return [
      for (final message in current.messages)
        if (message.role == ChatRole.user) ...message.attachments,
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tab != null) {
      return AnimatedSwitcher(
        duration: hubMotion(context, 160),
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
                begin: const Offset(0.02, 0),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
        child: KeyedSubtree(key: ValueKey(widget.tab), child: _tabBody()),
      );
    }
    return AnimatedSwitcher(
      duration: hubMotion(context, 180),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position:
              Tween<Offset>(
                begin: const Offset(0.02, 0),
                end: Offset.zero,
              ).animate(
                CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
              ),
          child: child,
        ),
      ),
      child: _showFileWorkspace && _openFiles.isNotEmpty
          ? KeyedSubtree(
              key: const ValueKey('side-file-workspace'),
              child: _fileWorkspace(context),
            )
          : KeyedSubtree(
              key: const ValueKey('side-overview'),
              child: _overview(context),
            ),
    );
  }

  Widget _overview(BuildContext context) {
    final state = widget.state;
    final query = _search.text.trim().toLowerCase();
    final artifacts = state.artifacts
        .where(
          (a) =>
              query.isEmpty ||
              a.title.toLowerCase().contains(query) ||
              a.path.toLowerCase().contains(query),
        )
        .toList();
    final allTasks = _backgroundTasks();
    final tasks = allTasks
        .where((t) => query.isEmpty || t.title.toLowerCase().contains(query))
        .toList();
    final uploads = _uploads()
        .where((u) => query.isEmpty || u.name.toLowerCase().contains(query))
        .toList();
    final visibleTasks = _showAllTasks ? tasks : tasks.take(4).toList();

    bool matches(String label) =>
        query.isEmpty || label.toLowerCase().contains(query);
    final rowCount =
        (matches('Open File') ? 1 : 0) +
        (matches('Browser') ? 1 : 0) +
        (matches('Side Question') ? 1 : 0) +
        (matches('Plugins') ? 1 : 0);
    final nothingFound =
        query.isNotEmpty &&
        rowCount == 0 &&
        artifacts.isEmpty &&
        tasks.isEmpty &&
        uploads.isEmpty;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapDown: (details) =>
          _openPanelContextMenu(context, details.globalPosition),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 40, 0, 8),
                child: Container(
                  height: 32,
                  decoration: BoxDecoration(
                    color: HubColors.canvas,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: _focus.hasFocus
                          ? HubColors.accent
                          : HubColors.borderHi,
                    ),
                    boxShadow: _focus.hasFocus
                        ? [
                            BoxShadow(
                              color: HubColors.accent.withValues(alpha: 0.45),
                              blurRadius: 3,
                              spreadRadius: 1,
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 14),
                      Icon(
                        Icons.search,
                        size: 15,
                        color: _focus.hasFocus
                            ? HubColors.textDim
                            : HubColors.textDim,
                      ),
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
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            hintText: 'Search or enter a URL',
                            hintStyle: hubText(13, color: HubColors.textDim),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 18),
                  children: [
                    if (matches('Open File'))
                      _overviewRow(
                        Icons.description_outlined,
                        'Open File',
                        _openFilePicker,
                      ),
                    if (matches('Browser'))
                      _overviewRow(
                        Icons.public,
                        'Browser',
                        () => widget.onTab(_SideTab.browser),
                      ),
                    if (matches('Side Question'))
                      _overviewRow(
                        Icons.forum_outlined,
                        'Side Question',
                        _askSideQuestion,
                      ),
                    if (matches('Plugins'))
                      _overviewRow(
                        Icons.extension_outlined,
                        'Plugins',
                        widget.onPlugins,
                        chevron: true,
                      ),
                    if (nothingFound)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 18, 10, 0),
                        child: Text(
                          'No matching results',
                          style: hubText(12, color: HubColors.textFaint),
                        ),
                      ),
                    if (query.isEmpty || artifacts.isNotEmpty) ...[
                      _sectionHeader('Artifacts', artifacts.length),
                      if (artifacts.isEmpty)
                        _emptySectionText('No artifacts generated')
                      else
                        for (final artifact in artifacts)
                          _artifactRow(artifact),
                    ],
                    if (query.isEmpty || tasks.isNotEmpty) ...[
                      _sectionHeader('Background Tasks', allTasks.length),
                      if (tasks.isEmpty)
                        _emptySectionText(
                          'Background tasks and terminals agents left running, across all conversations.',
                        )
                      else ...[
                        for (final task in visibleTasks)
                          HubRow(
                            leading: Icon(
                              task.done ? Icons.task_alt : Icons.terminal,
                              size: 15,
                              color: HubColors.textDim,
                            ),
                            label: task.title,
                            height: 33,
                            color: task.done
                                ? HubColors.textDim
                                : HubColors.textBody,
                          ),
                        if (!_showAllTasks && tasks.length > 4)
                          Padding(
                            padding: const EdgeInsets.only(left: 10, top: 4),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(() => _showAllTasks = true),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 3,
                                ),
                                child: Text(
                                  'See all',
                                  style: hubText(
                                    11.5,
                                    color: HubColors.textDim,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ],
                    if (query.isEmpty || uploads.isNotEmpty) ...[
                      _sectionHeader('Uploads', uploads.length),
                      if (uploads.isEmpty)
                        _emptySectionText('No uploads')
                      else
                        for (final upload in uploads)
                          HubRow(
                            leading: Icon(
                              Icons.attach_file,
                              size: 15,
                              color: HubColors.textDim,
                            ),
                            label: upload.name.isEmpty
                                ? upload.path
                                : upload.name,
                            height: 33,
                            onTap: upload.path.trim().isEmpty
                                ? null
                                : () => _openPath(upload.path),
                          ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptySectionText(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
      child: Text(
        text,
        style: hubText(11.5, color: HubColors.textFaint, height: 1.4),
      ),
    );
  }

  Widget _sectionHeader(String title, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(5, 22, 10, 6),
      child: Row(
        children: [
          Text(
            title,
            style: hubText(
              12,
              color: HubColors.textDim,
              weight: FontWeight.w600,
            ),
          ),
          if (count > 0) ...[
            const SizedBox(width: 6),
            Text('$count', style: hubText(11, color: HubColors.textFaint)),
          ],
        ],
      ),
    );
  }

  Widget _artifactRow(Artifact artifact) {
    return HubRow(
      leading: Icon(
        Icons.description_outlined,
        size: 15,
        color: HubColors.textDim,
      ),
      label: artifact.title,
      height: 33,
      onTap: () {
        final absolute = widget.state.artifactAbsolutePath(artifact);
        if (absolute.isNotEmpty) _openPath(absolute);
      },
    );
  }

  Widget _overviewRow(
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool chevron = false,
  }) {
    return HubRow(
      leading: Icon(icon, size: 15, color: HubColors.textDim),
      label: label,
      height: 33,
      trailingWidget: chevron
          ? Icon(Icons.chevron_right, size: 16, color: HubColors.textDim)
          : null,
      onTap: onTap,
    );
  }

  Widget _fileWorkspace(BuildContext context) {
    final activePath = _openFiles[_activeFile];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 38,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: HubColors.border)),
          ),
          child: Row(
            children: [
              HubIconButton(
                icon: Icons.arrow_back,
                size: 15,
                box: 26,
                tooltip: 'Back to overview',
                onTap: () => setState(() => _showFileWorkspace = false),
              ),
              const SizedBox(width: 2),
              Expanded(
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (var i = 0; i < _openFiles.length; i++)
                      _fileTab(_openFiles[i], i, i == _activeFile),
                  ],
                ),
              ),
              HubIconButton(
                icon: Icons.add,
                size: 15,
                box: 26,
                tooltip: 'Open File',
                onTap: _openFilePicker,
              ),
              const SizedBox(width: 4),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          decoration: BoxDecoration(
            color: HubColors.canvas,
            border: Border(bottom: BorderSide(color: HubColors.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: SelectableText(
                  activePath,
                  maxLines: 1,
                  style: hubText(11, color: HubColors.textFaint),
                ),
              ),
              _modeToggle(),
            ],
          ),
        ),
        Expanded(
          child: _SideFileView(
            key: ValueKey(activePath),
            path: activePath,
            raw: _rawMode,
          ),
        ),
      ],
    );
  }

  Widget _fileTab(String path, int index, bool active) {
    final name = path.replaceAll('\\', '/').split('/').last;
    return Padding(
      padding: const EdgeInsets.only(top: 5, bottom: 3, left: 2),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() {
            _activeFile = index;
            _rawMode = false;
          }),
          child: AnimatedContainer(
            duration: hubMotion(context, 120),
            padding: const EdgeInsets.only(left: 9, right: 4),
            constraints: const BoxConstraints(maxWidth: 190),
            decoration: BoxDecoration(
              color: active ? HubColors.selected : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.description_outlined,
                  size: 13,
                  color: active ? HubColors.textBody : HubColors.textDim,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: hubText(
                      12,
                      color: active ? HubColors.textBody : HubColors.textDim,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _closeFile(index),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      Icons.close,
                      size: 12,
                      color: HubColors.textFaint,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _modeToggle() {
    Widget mode(String label, bool selected, VoidCallback onTap) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: hubMotion(context, 120),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: selected ? HubColors.selected : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
          ),
          child: Text(
            label,
            style: hubText(
              11.5,
              color: selected ? HubColors.textBody : HubColors.textDim,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: HubColors.input,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: HubColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          mode('Preview', !_rawMode, () => setState(() => _rawMode = false)),
          mode('Raw', _rawMode, () => setState(() => _rawMode = true)),
        ],
      ),
    );
  }

  Widget _tabBody() {
    switch (widget.tab!) {
      case _SideTab.review:
        return _ReviewPane(state: widget.state);
      case _SideTab.terminal:
        return TerminalPanel(state: widget.state);
      case _SideTab.files:
        return _FilesPane(state: widget.state, onOpenFile: _openPath);
      case _SideTab.browser:
        return BrowserInline(state: widget.state);
      case _SideTab.plugins:
        return const SizedBox.shrink();
    }
  }
}

class _SideFilePickerDialog extends StatefulWidget {
  final String root;

  const _SideFilePickerDialog({required this.root});

  @override
  State<_SideFilePickerDialog> createState() => _SideFilePickerDialogState();
}

class _SideFilePickerDialogState extends State<_SideFilePickerDialog> {
  List<File> _files = const [];
  String _dir = '';

  @override
  void initState() {
    super.initState();
    _dir = widget.root;
    _load(_dir);
  }

  void _load(String dir) {
    final files = <File>[];
    try {
      for (final entity in Directory(dir).listSync().take(80)) {
        if (entity is File) files.add(entity);
      }
    } catch (_) {}
    files.sort((a, b) => a.path.compareTo(b.path));
    setState(() {
      _dir = dir;
      _files = files;
    });
  }

  @override
  Widget build(BuildContext context) {
    return HubDialog(
      title: 'Open File',
      subtitle: _dir,
      width: 520,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 340),
          child: _files.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'No files in this folder.',
                    style: hubText(12, color: HubColors.textFaint),
                  ),
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final file in _files)
                      HubRow(
                        leading: Icon(
                          Icons.description_outlined,
                          size: 15,
                          color: HubColors.textDim,
                        ),
                        label: file.path.replaceAll('\\', '/').split('/').last,
                        height: 30,
                        onTap: () => Navigator.of(context).pop(file.path),
                      ),
                  ],
                ),
        ),
      ],
      actions: [
        HubGhostButton(
          label: appL10n(context).cancel,
          onTap: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

class _SideFileView extends StatefulWidget {
  final String path;
  final bool raw;

  const _SideFileView({super.key, required this.path, required this.raw});

  @override
  State<_SideFileView> createState() => _SideFileViewState();
}

class _SideFileViewState extends State<_SideFileView> {
  List<int>? _bytes;
  String? _text;
  bool _binary = false;
  bool _loading = true;
  String? _error;

  static const _imageExts = ['.png', '.jpg', '.jpeg', '.gif', '.webp', '.bmp'];

  bool _isImage(String path) {
    final lower = path.toLowerCase();
    return _imageExts.any(lower.endsWith);
  }

  bool _isMarkdown(String path) {
    final lower = path.toLowerCase();
    return lower.endsWith('.md') || lower.endsWith('.markdown');
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final file = File(widget.path);
      if (!await file.exists()) {
        if (mounted) {
          setState(() {
            _error = 'File not found';
            _loading = false;
          });
        }
        return;
      }
      final bytes = await file.readAsBytes();
      final image = _isImage(widget.path);
      final binary = image || bytes.take(1024).any((b) => b == 0);
      final text = binary
          ? ''
          : utf8.decode(
              bytes.length > 250000 ? bytes.sublist(0, 250000) : bytes,
              allowMalformed: true,
            );
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _text = text;
        _binary = binary;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: hubText(12, color: HubColors.textDim, height: 1.5),
          ),
        ),
      );
    }
    if (_binary) {
      if (_isImage(widget.path) && !widget.raw && _bytes != null) {
        return InteractiveViewer(
          minScale: 0.5,
          maxScale: 4,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Image.memory(
                Uint8List.fromList(_bytes!),
                fit: BoxFit.contain,
                errorBuilder: (context, error, stack) => Text(
                  'Cannot preview this image',
                  style: hubText(12, color: HubColors.textDim),
                ),
              ),
            ),
          ),
        );
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Binary file (${_bytes?.length ?? 0} bytes)',
            style: hubText(12, color: HubColors.textDim),
          ),
        ),
      );
    }
    final text = _text ?? '';
    if (!widget.raw && _isMarkdown(widget.path)) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: MarkdownBody(
          data: text,
          selectable: true,
          styleSheet: MarkdownStyleSheet(
            p: hubText(13, color: HubColors.textBody, height: 1.55),
            h1: hubText(20, color: HubColors.text, weight: FontWeight.w600),
            h2: hubText(17, color: HubColors.text, weight: FontWeight.w600),
            h3: hubText(15, color: HubColors.text, weight: FontWeight.w600),
            code: hubText(
              12,
              color: HubColors.textBody,
            ).copyWith(fontFamily: 'monospace'),
            codeblockDecoration: BoxDecoration(
              color: HubColors.input,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: HubColors.border),
            ),
            blockquoteDecoration: BoxDecoration(
              color: HubColors.card,
              border: Border(
                left: BorderSide(color: HubColors.borderHi, width: 3),
              ),
            ),
            listBullet: hubText(13, color: HubColors.textBody),
          ),
        ),
      );
    }
    final mono = TextStyle(
      fontFamily: 'monospace',
      fontSize: 12,
      height: 1.55,
      color: SyntaxColors.text,
    );
    final canHighlight = !widget.raw && !_isMarkdown(widget.path);
    final span = canHighlight
        ? highlightCode(text, syntaxLanguageForPath(widget.path), base: mono)
        : TextSpan(text: text, style: mono);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SelectableText.rich(span),
      ),
    );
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
  final ValueChanged<String>? onOpenFile;

  const _FilesPane({required this.state, this.onOpenFile});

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
                            ? () => widget.onOpenFile != null
                                  ? widget.onOpenFile!(entry.path)
                                  : _preview(context, entry)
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

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/backend/backend_models.dart';
import '../../core/backend/backend_providers.dart';
import '../../core/models/models.dart';
import '../../core/services/diagnostics.dart';
import '../../core/services/mcp.dart';
import '../../core/services/model_profile.dart';
import '../../core/services/shortcuts.dart';
import '../../core/services/updates.dart';
import '../../core/services/workspace_health.dart';
import '../../core/state/app_state.dart';
import '../help/help_dialog.dart';
import '../help/privacy_dialog.dart';
import 'hub_error.dart';
import 'hub_ui.dart';

class HubSettingsModal extends StatefulWidget {
  final AppState state;
  final VoidCallback onClose;
  final int initialTab;

  const HubSettingsModal({
    super.key,
    required this.state,
    required this.onClose,
    this.initialTab = 0,
  });

  static const tabs = [
    'General',
    'Application',
    'Appearance',
    'Shortcuts',
    'Notifications',
    'Models',
    'Plugins',
    'Browser',
    'Give Feedback',
  ];

  /// The settings index. Each entry names the tab that owns it and a few
  /// extra keywords, so "token budget" also finds "Session token budget" and
  /// "sandbox" finds the command sandbox row under Application.
  static const List<(int tab, String label, String keywords)>
  settingsSearchIndex = [
    (0, 'Interface layout', 'knowledge work software engineering'),
    (2, 'Theme', 'appearance dark light system'),
    (2, 'Contrast', 'appearance accessible high'),
    (2, 'Reduce motion', 'appearance animation accessibility'),
    (2, 'Font', 'appearance family typeface'),
    (2, 'Font size', 'appearance scale text'),
    (0, 'Security preset', 'permissions allowed actions'),
    (0, 'Outside of folders file access policy', 'workspace path access'),
    (0, 'Terminal command auto execution', 'approval shell'),
    (0, 'Tool permissions', 'auto approve file terminal mcp'),
    (0, 'Network access rules', 'url allow deny egress'),
    (0, 'Block network by default', 'egress deny offline'),
    (0, 'Allowed hosts', 'egress allowlist host domain'),
    (0, 'Network-capable tools', 'egress allowlist tools'),
    (0, 'Proxy', 'egress http proxy'),
    (0, 'Commands outside sandbox', 'allowlist shell'),
    (0, 'Queued messages', 'send immediately follow-up'),
    (0, 'Keyboard shortcuts', 'send key enter composer'),
    (0, 'Voice mode', 'microphone dictation input'),
    (1, 'Keep In Menu Bar', 'background tray'),
    (1, 'Prevent Sleep', 'power battery'),
    (1, 'Automatic Check for Updates', 'update version'),
    (1, 'Check for Updates', 'version manifest'),
    (1, 'Update manifest URL', 'channel download host'),
    (1, 'Command sandbox', 'bwrap rlimit enforced network isolation'),
    (1, 'Allow network in sandbox', 'egress network'),
    (
      1,
      'Always ask for destructive commands',
      'dangerous approval format delete push',
    ),
    (1, 'Redact secrets in output', 'redaction logs journal keys'),
    (1, 'Scan files for secrets', 'redaction read_file tokens keys'),
    (1, 'Support bundle', 'diagnostics zip bug report'),
    (1, 'Privacy policy', 'telemetry consent diagnostics'),
    (1, 'Crash reports', 'crash log unexpected close diagnostics'),
    (1, 'Rust backend', 'native sidecar rust process workspace search'),
    (1, 'Subagent worktrees', 'git branch merge isolate'),
    (1, 'Format on save', 'editor lsp language server'),
    (1, 'Restart language servers', 'lsp editor diagnostics'),
    (1, 'Restore terminal tabs', 'shell session cwd profiles'),
    (1, 'Terminal bypasses sandbox', 'shell approval security'),
    (1, 'Workspace health', 'folder write git shell'),
    (1, 'Workspace roots', 'multi-root monorepo extra folders search scope'),
    (1, 'Credential storage', 'keyring vault rotate migrate'),
    (1, 'Gateway retry attempts', 'backoff network model'),
    (1, 'Request timeout', 'gateway seconds network'),
    (1, 'Fallback model', 'failover model chain'),
    (1, 'Fallback chain', 'failover models order'),
    (1, 'Editor model', 'task role agent loop'),
    (1, 'Planner model', 'task role pipeline'),
    (1, 'Summarizer model', 'task role compaction context'),
    (1, 'Resume interrupted runs', 'crash recovery journal'),
    (2, 'Conversation steps', 'verbose detail'),
    (2, 'Theme', 'light dark system'),
    (2, 'Contrast', 'accessibility'),
    (2, 'Font', 'typeface'),
    (2, 'Font size', 'text'),
    (2, 'Preset', 'dimmed high contrast'),
    (2, 'Code Preview', 'inline code'),
    (2, 'Advanced Settings', 'theme tokens colors'),
    (3, 'Open File Search', 'shortcut key'),
    (3, 'Open Settings', 'shortcut key'),
    (3, 'Cancel Generation', 'shortcut stop'),
    (3, 'Toggle Terminal', 'shortcut terminal'),
    (3, 'Record shortcut', 'shortcut remap customize key'),
    (4, 'Enable Notifications for Agent', 'notifications toast'),
    (4, 'Enable Sounds for Agent', 'sound alert'),
    (4, 'Volume', 'sound level'),
    (4, 'Test notification', 'preview'),
    (5, 'Session token budget', 'budget tokens limit spend'),
    (5, 'Session cost budget', 'budget tokens cost dollars limit'),
    (5, 'Per-turn token budget', 'budget tokens turn limit'),
    (5, 'Gemini API key', 'provider credential'),
    (5, 'OpenAI-compatible base URL', 'endpoint provider'),
    (5, 'OpenAI-compatible API key', 'provider credential'),
    (5, 'Add model', 'custom provider'),
    (5, 'Semantic search index', 'embedding privacy local opt-in'),
    (6, 'Build With Google plugins', 'mcp connectors'),
    (7, 'Browser actuation rules', 'allow deny domains'),
    (7, 'Browser tools', 'enabled disable'),
    (7, 'Run headless', 'chromium visibility'),
    (7, 'Persistent profile', 'browser cookies logins profile'),
    (7, 'Profile directory', 'browser profile path'),
    (7, 'Chromium executable', 'browser path'),
    (7, 'Browser proxy', 'http proxy authentication'),
    (7, 'Basic authentication', 'http auth login password'),
    (7, 'Client certificates', 'tls mutual auth autoselectcertificateforurls'),
  ];

  /// Index of a named settings page, so callers do not hard-code positions.
  static int tabIndex(String name) {
    final index = tabs.indexOf(name);
    return index < 0 ? 0 : index;
  }

  @override
  State<HubSettingsModal> createState() => _HubSettingsModalState();
}

class _RustBackendCard extends StatelessWidget {
  const _RustBackendCard();

  @override
  Widget build(BuildContext context) {
    // Settings widgets can be mounted standalone in tests and panels; give the
    // backend slice its own scope if the host app did not provide one.
    return const ProviderScope(child: _RustBackendCardBody());
  }
}

class _RustBackendCardBody extends ConsumerWidget {
  const _RustBackendCardBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(backendStatusProvider);
    final info = status.info;
    final executable = status.executable;
    final description = switch (status.phase) {
      BackendPhase.ready when info != null =>
        '${info.name} ${info.version} ? protocol ${info.protocol} ? '
            '${info.methods.length} methods (${info.platform}/${info.arch})',
      BackendPhase.probing ||
      BackendPhase.starting => 'Checking the native sidecar process?',
      BackendPhase.failed => status.error ?? 'Backend probe failed.',
      _ =>
        executable == null
            ? 'Sidecar binary not found. Run tool/build_rust_backend.ps1.'
            : 'Native Rust sidecar for workspace, file and command tools.',
    };
    return HubCard(
      children: [
        HubSettingRow(
          label: 'Rust backend',
          description: description,
          descriptionMaxLines: 3,
          trailing: HubGhostButton(
            label: status.isBusy
                ? 'Checking?'
                : status.isReady
                ? 'Probe again'
                : 'Probe',
            onTap: status.isBusy
                ? null
                : () => ref.read(backendStatusProvider.notifier).probe(),
          ),
        ),
        if (executable != null) ...[
          Divider(height: 1, thickness: 1, color: HubColors.border),
          HubSettingRow(
            label: 'Sidecar binary',
            description: executable,
            descriptionMaxLines: 2,
          ),
        ],
      ],
    );
  }
}

class _HubSettingsModalState extends State<HubSettingsModal> {
  late int _tab = widget.initialTab.clamp(0, HubSettingsModal.tabs.length - 1);

  // Appearance state, mirroring the shipped controls.
  String _steps = 'Default';
  String _queued = 'Queue';
  String _sendKey = 'Enter';
  String _presetSecurity = 'Custom';
  String _outsidePolicy = 'Always Ask';
  String _terminalAuto = 'Inherit Global';
  String _jsPolicy = 'Disabled';

  /// Settings search. An empty query shows the selected tab; anything else
  /// replaces the pane with cross-tab matches that jump to the owning tab.
  final TextEditingController _search = TextEditingController();
  String _query = '';

  /// Models tab accordion state. Quota and Available Models start open; the
  /// rest stay compact until the user expands them.
  final Set<String> _openModelSections = {'quota', 'available'};

  bool get _searching => _query.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: widget.onClose,
            child: Container(color: Colors.black.withValues(alpha: 0.5)),
          ),
        ),
        Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: hubMotion(context, 190),
            curve: Curves.easeOutCubic,
            builder: (context, value, child) => Opacity(
              opacity: value,
              child: Transform.scale(
                scale: 0.975 + 0.025 * value,
                child: child,
              ),
            ),
            child: Container(
              width: 1016,
              height: 760,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: HubColors.canvas,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: HubColors.cardHi),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.55),
                    blurRadius: 40,
                    offset: const Offset(0, 18),
                  ),
                ],
              ),
              child: Row(
                children: [
                  _nav(),
                  Expanded(child: _content()),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _nav() {
    final user = hubUser();
    return Container(
      width: 200,
      color: HubColors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
            child: Text(
              'Settings',
              style: hubText(12.5, color: HubColors.textDim),
            ),
          ),
          for (var i = 0; i < HubSettingsModal.tabs.length; i++)
            if (i != HubSettingsModal.tabs.length - 1)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                child: HubRow(
                  label: HubSettingsModal.tabs[i],
                  height: 32,
                  selected: _tab == i,
                  onTap: () => setState(() => _tab = i),
                ),
              ),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: HubRow(
              label: 'Give Feedback',
              height: 32,
              selected: _tab == HubSettingsModal.tabs.length - 1,
              onTap: () =>
                  setState(() => _tab = HubSettingsModal.tabs.length - 1),
            ),
          ),
          const SizedBox(height: 8),
          Divider(height: 1, thickness: 1, color: HubColors.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: HubColors.cardHi,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    user.initials,
                    style: hubText(11, weight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: hubText(13.5),
                      ),
                      Text(
                        user.email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: hubText(12, color: HubColors.textDim),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _content() {
    return Stack(
      children: [
        Positioned.fill(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(96, 30, 96, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _searchRow(),
                const SizedBox(height: 18),
                KeyedSubtree(
                  key: ValueKey('settings-$_tab-$_searching'),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: hubMotion(context, 160),
                    curve: Curves.easeOutCubic,
                    builder: (context, value, child) => Opacity(
                      opacity: value,
                      child: Transform.translate(
                        offset: Offset(8 * (1 - value), 0),
                        child: child,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: _searching ? _searchResults() : _tabContent(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          top: 12,
          right: 12,
          child: HubIconButton(
            icon: Icons.close,
            tooltip: 'Close settings',
            onTap: widget.onClose,
          ),
        ),
      ],
    );
  }

  /// Tabs whose values can be restored to shipped defaults from this pane.
  static const Set<String> _resettableTabs = {
    'General',
    'Application',
    'Appearance',
    'Notifications',
    'Models',
    'Browser',
  };

  Widget _searchRow() {
    final canReset = _resettableTabs.contains(HubSettingsModal.tabs[_tab]);
    return Row(
      children: [
        SizedBox(
          width: 320,
          height: 34,
          child: TextField(
            controller: _search,
            style: hubText(12.5),
            cursorColor: HubColors.accent,
            onChanged: (value) => setState(() => _query = value),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search settings',
              hintStyle: hubText(12.5, color: HubColors.textDim),
              prefixIcon: Icon(
                Icons.search,
                size: 16,
                color: HubColors.textDim,
              ),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: Icon(
                        Icons.close,
                        size: 14,
                        color: HubColors.textDim,
                      ),
                      tooltip: 'Clear search',
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                    ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              filled: true,
              fillColor: HubColors.input,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: HubColors.cardHi),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: HubColors.cardHi),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: HubColors.accent),
              ),
            ),
          ),
        ),
        const Spacer(),
        if (!_searching && canReset)
          HubGhostButton(label: 'Reset section', onTap: _resetSection),
      ],
    );
  }

  List<Widget> _searchResults() {
    final query = _query.trim().toLowerCase();
    final words = query
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    final matches = HubSettingsModal.settingsSearchIndex.where((entry) {
      final tab = HubSettingsModal.tabs[entry.$1].toLowerCase();
      final haystack = '${entry.$2.toLowerCase()} ${entry.$3} $tab';
      // A phrase matches as a whole, or every word matches somewhere, so
      // "token budget" finds "Session cost budget" through its keywords.
      return haystack.contains(query) ||
          (words.isNotEmpty && words.every(haystack.contains));
    }).toList();
    if (matches.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Text(
            'No setting matches "$query".',
            style: hubText(13, color: HubColors.textDim),
          ),
        ),
      ];
    }
    final rows = <Widget>[];
    final seen = <String>{};
    for (final entry in matches) {
      final tab = HubSettingsModal.tabs[entry.$1];
      rows.add(
        HubCard(
          children: [
            HubSettingRow(
              label: entry.$2,
              eyebrow: tab,
              description: entry.$3.replaceAll(',', ' · '),
              descriptionMaxLines: 1,
              trailing: Icon(
                Icons.arrow_forward,
                size: 15,
                color: HubColors.textDim,
              ),
              onTap: () => setState(() {
                _tab = entry.$1;
                _search.clear();
                _query = '';
              }),
            ),
          ],
        ),
      );
      rows.add(const SizedBox(height: 8));
      seen.add(tab);
    }
    return [
      Text(
        '${matches.length} setting${matches.length == 1 ? '' : 's'} in '
        '${seen.length} section${seen.length == 1 ? '' : 's'}',
        style: hubText(12, color: HubColors.textDim),
      ),
      const SizedBox(height: 14),
      ...rows,
    ];
  }

  void _resetSection() {
    final state = widget.state;
    switch (HubSettingsModal.tabs[_tab]) {
      case 'General':
        state.setInterfaceLayout('Software Engineering');
        state.setAutoApprove(true);
        state.setCheckpointsEnabled(true);
        setState(() {
          _presetSecurity = 'Custom';
          _outsidePolicy = 'Always Ask';
          _terminalAuto = 'Inherit Global';
          _queued = 'Queue';
          _sendKey = 'Enter';
        });
        break;
      case 'Application':
        state.setKeepInMenuBar(false);
        state.setPreventSleep(false);
        state.setAutomaticUpdates(true);
        state.setSandboxAllowNetwork(true);
        state.setRequireApprovalForDangerous(false);
        state.setRedactSensitiveOutput(true);
        state.setScanFileSecrets(true);
        state.setGatewayMaxAttempts(4);
        state.setGatewayTimeoutSeconds(180);
        state.setModelFallback(label: '', enabled: false);
        state.setResumeInterruptedRuns(true);
        unawaited(state.setCommandSandbox('auto'));
        break;
      case 'Appearance':
        setState(() => _steps = 'Default');
        state.setThemeMode('dark');
        state.setUiContrast('default');
        state.setUiFont('System');
        state.setUiFontSize(14);
        break;
      case 'Notifications':
        state.setNotificationsEnabled(true);
        state.setNotificationSounds(true);
        state.setNotificationVolume(0.6);
        break;
      case 'Models':
        state.setSessionTokenBudget(0);
        state.setSessionCostBudget(0);
        state.setTurnTokenBudget(0);
        state.setModelFallback(label: '', enabled: false);
        break;
      case 'Shortcuts':
        state.resetAllShortcuts();
        break;
      case 'Browser':
        state.setBrowserEnabled(true);
        state.setBrowserHeadless(true);
        state.setBrowserExecutable('');
        break;
    }
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${HubSettingsModal.tabs[_tab]} settings reset to defaults.',
        ),
      ),
    );
  }

  List<Widget> _tabContent() {
    switch (HubSettingsModal.tabs[_tab]) {
      case 'General':
        return _general();
      case 'Application':
        return _application();
      case 'Appearance':
        return _appearance();
      case 'Shortcuts':
        return _shortcuts();
      case 'Notifications':
        return _notifications();
      case 'Models':
        return _models();
      case 'Plugins':
        return _plugins();
      case 'Browser':
        return _browser();
      default:
        return _feedbackTab();
    }
  }

  Widget _title(String title, [String? subtitle, Widget? action]) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Text(title, style: hubText(20, weight: FontWeight.w600)),
          if (action != null) ...[const SizedBox(width: 8), action],
        ],
      ),
      if (subtitle != null && subtitle.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text(subtitle, style: hubText(13, color: HubColors.textDim)),
      ],
      const SizedBox(height: 24),
    ],
  );

  Widget _section(String label, {Widget? trailing}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: hubText(13.5, weight: FontWeight.w500)),
        ),
        if (trailing != null) trailing,
      ],
    ),
  );

  Widget _segmentedRow({
    required String label,
    String? description,
    String? eyebrow,
    required List<(String, String)> options,
    required String value,
    required ValueChanged<String> onChanged,
  }) => HubSettingRow(
    label: label,
    description: description,
    eyebrow: eyebrow,
    trailing: HubSegmented<String>(
      options: options,
      value: value,
      onChanged: onChanged,
    ),
  );

  List<Widget> _general() => [
    _title(
      'General',
      'Configure agent execution, queued message delivery, and permissions.',
    ),
    HubCard(
      children: [
        HubSettingRow(
          label: 'Help and shortcuts',
          description:
              'Slash commands, every agent tool, and how Agent, '
              'Plan and Accept-edits modes, approvals, the sandbox and '
              'redaction actually behave.',
          trailing: HubGhostButton(
            label: 'Open',
            onTap: () => showHelpDialog(context),
          ),
        ),
      ],
    ),
    const SizedBox(height: 14),
    _section('Interface Layout'),
    _layoutCards(),
    const SizedBox(height: 22),
    _section('Global Permissions'),
    HubCard(
      children: [
        _dropdownRow(
          'Security preset',
          'Controls the actions the agent can take.',
          _presetSecurity,
          const ['Custom', 'Standard', 'Restricted'],
          (v) => setState(() => _presetSecurity = v),
        ),
        _divider(),
        _dropdownRow(
          'Outside of folders file access policy',
          'Configures how the agent tries to access files outside of its working folders.',
          _outsidePolicy,
          const ['Always Ask', 'Allow', 'Deny'],
          (v) => setState(() => _outsidePolicy = v),
        ),
        _divider(),
        _dropdownRow(
          'Terminal command auto execution',
          'Controls whether terminal commands require your approval before running.',
          _terminalAuto,
          const ['Inherit Global', 'Always', 'Never'],
          (v) => setState(() => _terminalAuto = v),
        ),
        _divider(),
        HubSettingRow(
          label: 'Tool permissions',
          description: 'Modify permissions for file, terminal, and MCP tools.',
          trailing: _openChip(() {
            widget.state.setAutoApprove(
              !widget.state.settings.autoApproveTools,
            );
            setState(() {});
          }),
        ),
      ],
    ),
    _section('Network Permissions'),
    HubCard(
      children: [
        HubSettingRow(
          label: 'Block network by default',
          description:
              'Refuse web_fetch and browser navigation unless the tool and '
              'the host are allowlisted. Commands lose sandbox network access '
              'unless run_command is allowlisted.',
          trailing: HubSwitch(
            value: widget.state.settings.egressBlockByDefault,
            onChanged: (v) {
              widget.state.setEgressBlockByDefault(v);
              setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Allowed hosts',
          description: widget.state.settings.egressAllowedHosts.trim().isEmpty
              ? 'No host rules. With *Block network by default* on, nothing '
                    'is reachable until you add a host.'
              : widget.state.settings.egressAllowedHosts.replaceAll('\n', ', '),
          descriptionMaxLines: 2,
          trailing: _openChip(
            () => _editEgressList(
              title: 'Allowed hosts',
              subtitle:
                  'One host or pattern per line: example.com, '
                  '*.example.com, api.example.com:8443. A URL is reduced to '
                  'its host. Empty means no host is allowed while blocking '
                  'by default; with blocking off it means all hosts.',
              current: widget.state.settings.egressAllowedHosts,
              onSave: widget.state.setEgressAllowedHosts,
            ),
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Network-capable tools',
          description:
              'Comma-separated tool names or prefixes allowed to make '
              'requests while blocking by default. Today: web_fetch, browser, '
              'mcp, run_command.',
          descriptionMaxLines: 2,
          trailing: _openChip(
            () => _editEgressList(
              title: 'Network-capable tools',
              subtitle:
                  'Comma- or newline-separated. `browser` covers browser_* '
                  'and `mcp` covers mcp__* tools.',
              current: widget.state.settings.egressAllowedTools,
              onSave: widget.state.setEgressAllowedTools,
            ),
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Proxy',
          description: widget.state.egressPolicy.invalidProxy.isNotEmpty
              ? widget.state.egressPolicy.invalidProxy
              : widget.state.settings.egressProxy.trim().isEmpty
              ? 'Direct connection. Set host:port to route web_fetch '
                    'through an HTTP proxy; loopback always goes direct.'
              : 'web_fetch uses ${widget.state.egressPolicy.summary}.',
          descriptionMaxLines: 2,
          trailing: _openChip(() => _editEgressProxy()),
        ),
      ],
    ),
    _section('Terminal & Tooling Permissions'),
    HubCard(
      children: [
        HubSettingRow(
          label: 'Commands outside sandbox',
          description: 'Configure allowed commands outside the sandbox.',
          trailing: _openChip(
            () => _info(
              'Commands outside sandbox',
              'Commands run in the workspace sandbox unless allowlisted.',
            ),
          ),
        ),
      ],
    ),
    _section('Input Box'),
    HubCard(
      children: [
        _segmentedRow(
          label: 'Queued messages',
          description: 'Configure when follow-up messages are sent.',
          options: const [
            ('Queue', 'Queue'),
            ('Send Immediately', 'Send Immediately'),
          ],
          value: _queued,
          onChanged: (v) => setState(() => _queued = v),
        ),
        _divider(),
        _segmentedRow(
          label: 'Keyboard shortcuts',
          eyebrow: 'Send message',
          description: 'Choose which key sends a message in the chat composer.',
          options: const [('Enter', 'Enter'), ('Ctrl+Enter', 'Ctrl+Enter')],
          value: _sendKey,
          onChanged: (v) => setState(() => _sendKey = v),
        ),
        _divider(),
        HubSettingRow(
          label: 'Voice mode',
          eyebrow: 'Microphone',
          description: 'Input device for voice mode and dictation.',
          trailing: const HubValueChip(label: 'System default', chevron: false),
        ),
      ],
    ),
  ];

  /// The two interface layouts from the shipped General page. The clone draws
  /// the same cards and persists the choice; Software Engineering remains the
  /// layout that exposes developer controls (documented delta).
  Widget _layoutCards() {
    final current = widget.state.settings.interfaceLayout;
    Widget card(String label, String description, IconData icon) {
      final selected = current == label;
      return Expanded(
        child: GestureDetector(
          onTap: () {
            widget.state.setInterfaceLayout(label);
            setState(() {});
          },
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: selected
                  ? HubColors.accent.withValues(alpha: 0.15)
                  : HubColors.canvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: selected ? HubColors.accent : HubColors.cardHi,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 18, color: HubColors.textBody),
                const SizedBox(height: 12),
                Text(label, style: hubText(14, weight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: hubText(12.5, color: HubColors.textDim, height: 1.45),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        card(
          'Knowledge Work',
          'Simplified interface for research, writing, and everyday tasks.',
          Icons.work_outline,
        ),
        const SizedBox(width: 14),
        card(
          'Software Engineering',
          'Full interface for coding, developer tools, and managing agents.',
          Icons.code,
        ),
      ],
    );
  }

  List<Widget> _application() => [
    _title(
      'Application',
      'Control startup, updates, language, and background behavior.',
    ),
    _section('Startup'),
    HubCard(
      children: [
        HubSettingRow(
          label: 'Keep In Menu Bar',
          description:
              'Keep the app accessible from the menu bar and running in the background when all windows are closed.',
          trailing: HubSwitch(
            value: widget.state.settings.keepInMenuBar,
            onChanged: (v) {
              widget.state.setKeepInMenuBar(v);
              setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Prevent Sleep',
          description:
              'Prevent the computer from sleeping while the app is running.',
          trailing: HubSwitch(
            value: widget.state.settings.preventSleep,
            onChanged: (v) {
              widget.state.setPreventSleep(v);
              setState(() {});
            },
          ),
        ),
      ],
    ),
    _section('Editor'),
    HubCard(
      children: [
        HubSettingRow(
          label: 'Format on save',
          description:
              'Ask the language server to format the document when '
              'you save. Without a server for the file type, the file is '
              'written unchanged.',
          trailing: HubSwitch(
            value: widget.state.settings.formatOnSave,
            onChanged: (v) {
              widget.state.setFormatOnSave(v);
              setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Restart language servers',
          description:
              'Stop every running server and start them again on '
              'the next request. A server that crashed twice stays down '
              'until you do this.',
          trailing: HubGhostButton(
            label: 'Restart',
            onTap: () {
              widget.state.restartLsp();
              setState(() {});
            },
          ),
        ),
      ],
    ),
    _updatesPanel(),
    _section('Security'),
    HubCard(
      children: [
        HubSettingRow(
          label: 'Command sandbox',
          description: widget.state.sandboxDescription,
          descriptionMaxLines: 3,
          trailing: HubValueChip(
            label: switch (widget.state.settings.commandSandbox) {
              'bwrap' => 'Enforced',
              'rlimit' => 'Limits only',
              'off' => 'Off',
              _ => 'Automatic',
            },
            onTap: () async {
              final picked = await _pickOption(const [
                'auto',
                'bwrap',
                'rlimit',
                'off',
              ]);
              if (picked == null) return;
              await widget.state.setCommandSandbox(picked);
              if (mounted) setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Allow network in sandbox',
          description:
              'When off, the sandbox drops network access so commands cannot '
              'reach the internet or local services.',
          trailing: HubSwitch(
            value: widget.state.settings.sandboxAllowNetwork,
            onChanged: (v) {
              widget.state.setSandboxAllowNetwork(v);
              setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Always ask for destructive commands',
          description:
              'Disk formats, recursive deletes outside the workspace, force '
              'pushes and piped shell installers require an explicit approval '
              'even when tools are auto-approved. When off, those commands '
              'run without asking.',
          trailing: HubSwitch(
            value: widget.state.settings.requireApprovalForDangerous,
            onChanged: (v) {
              widget.state.setRequireApprovalForDangerous(v);
              setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Redact secrets in output',
          description:
              'Scrub known API keys and credential patterns from command '
              'output, tool results and the run journal.',
          trailing: HubSwitch(
            value: widget.state.settings.redactSensitiveOutput,
            onChanged: (v) {
              widget.state.setRedactSensitiveOutput(v);
              setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Scan files for secrets',
          description:
              'Mask API keys, tokens and private-key blocks found in files '
              'the agent reads, even when the name looks harmless. The file '
              'on disk is not changed; edit_file still works around masked '
              'lines.',
          trailing: HubSwitch(
            value: widget.state.settings.scanFileSecrets,
            onChanged: (v) {
              widget.state.setScanFileSecrets(v);
              setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Privacy policy',
          description:
              'What is stored, what is sent, and what is never uploaded.',
          trailing: HubGhostButton(
            label: 'Open',
            onTap: () => showPrivacyPolicyDialog(context),
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Support bundle',
          description:
              'A zip with the app version, platform, settings, run '
              'journal and recent tool logs for a bug report. Conversations, '
              'credentials, OAuth tokens and editor buffers are excluded; '
              'paths are rewritten to ~.',
          trailing: HubGhostButton(
            label: 'Create',
            onTap: _createSupportBundle,
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Crash reports',
          description: widget.state.crashReportCount == 0
              ? 'No crash reports. An unexpected close is recorded locally '
                    'with a scrubbed stack trace; nothing is ever uploaded.'
              : '${widget.state.crashReportCount} local report'
                    '${widget.state.crashReportCount == 1 ? '' : 's'}. Each is '
                    'scrubbed on disk and only leaves when you copy or bundle it.',
          trailing: HubGhostButton(
            label: 'Clear',
            onTap: widget.state.crashReportCount == 0
                ? null
                : () {
                    widget.state.discardCrash(all: true);
                    setState(() {});
                  },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Workspace health',
          description:
              'Folder, write access, git, shell and the active '
              'sandbox mode. Run this before pointing the agent at a new '
              'project.',
          trailing: HubGhostButton(
            label: 'Check',
            onTap: _checkWorkspaceHealth,
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Workspace roots',
          description: widget.state.extraWorkspaceRoots.isEmpty
              ? 'Add folders beside this workspace for monorepo or multi-root '
                    'work. Rules in each root are injected with a root label '
                    'and search can target one root or all of them.'
              : '${widget.state.extraWorkspaceRoots.length} extra root'
                    '${widget.state.extraWorkspaceRoots.length == 1 ? '' : 's'}: '
                    '${widget.state.extraWorkspaceRoots.map((r) => r.name).join(', ')}. '
                    'Rules load per root and search spans them unless scoped.',
          descriptionMaxLines: 4,
          trailing: HubGhostButton(
            label: 'Manage',
            onTap: _manageWorkspaceRoots,
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Credential storage',
          description: widget.state.secretsDescription,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              HubGhostButton(label: 'Migrate', onTap: _migrateSecrets),
              if (widget.state.canRotateCredentialKey) ...[
                const SizedBox(width: 6),
                HubGhostButton(label: 'Rotate key', onTap: _rotateSecrets),
              ],
            ],
          ),
        ),
      ],
    ),
    _section('Reliability'),
    HubCard(
      children: [
        HubSettingRow(
          label: 'Gateway retry attempts',
          description:
              'Maximum tries for a rate-limited or unavailable model request. '
              'Backoff is exponential with jitter and never runs forever.',
          trailing: HubValueChip(
            label: '${widget.state.settings.gatewayMaxAttempts}',
            onTap: () async {
              final picked = await _pickOption(const [
                '1',
                '2',
                '3',
                '4',
                '5',
                '6',
              ]);
              if (picked == null) return;
              widget.state.setGatewayMaxAttempts(int.parse(picked));
              if (mounted) setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Request timeout',
          description:
              '${widget.state.settings.gatewayTimeoutSeconds}s per model '
              'attempt before the request is abandoned and retried.',
          trailing: HubGhostButton(label: 'Edit', onTap: _editGatewayTimeout),
        ),
        _divider(),
        HubSettingRow(
          label: 'Fallback model',
          description: widget.state.settings.allowModelFallback
              ? (widget.state.settings.modelFallbackLabel.isEmpty
                    ? 'Enabled, but no fallback model is selected.'
                    : 'Use ${widget.state.settings.modelFallbackLabel} when '
                          'the selected model stays unavailable.')
              : 'Keep the selected model; report the failure instead of '
                    'switching.',
          trailing: HubSwitch(
            value: widget.state.settings.allowModelFallback,
            onChanged: (v) {
              widget.state.setModelFallback(enabled: v);
              setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Fallback chain',
          description: widget.state.modelFallbackChain.isEmpty
              ? 'No fallbacks. A retryable provider failure ends the turn.'
              : 'Tried in order: '
                    '${widget.state.modelFallbackChain.join(' → ')}.',
          descriptionMaxLines: 3,
          trailing: HubGhostButton(label: 'Edit', onTap: _editFallbackChain),
        ),
        for (final role in AppState.taskRoles) ...[
          _divider(),
          _dropdownRow(
            '${role[0].toUpperCase()}${role.substring(1)} model',
            switch (role) {
              'editor' => 'Model that runs the agent loop and its tool calls.',
              'planner' =>
                'Model used by the dev pipeline for plans and repairs.',
              _ => 'Model used to compact long conversations.',
            },
            (widget.state.settings.taskModels[role] ?? '').trim().isEmpty
                ? 'Selected model'
                : widget.state.settings.taskModels[role]!,
            [
              'Selected model',
              ...kBuiltinModels.map((m) => m.label),
              ...widget.state.settings.customModels.map((m) => m.label),
            ],
            (v) {
              widget.state.setTaskModel(role, v == 'Selected model' ? '' : v);
              setState(() {});
            },
          ),
        ],
      ],
    ),
    _section('Recovery'),
    HubCard(
      children: [
        HubSettingRow(
          label: 'Resume interrupted runs',
          description:
              'Keep an execution journal so a run cut off by a crash can be '
              'resumed, retried or discarded on the next launch. Commands that '
              'were in flight are never replayed automatically.',
          trailing: HubSwitch(
            value: widget.state.settings.resumeInterruptedRuns,
            onChanged: (v) {
              widget.state.setResumeInterruptedRuns(v);
              setState(() {});
            },
          ),
        ),
      ],
    ),
    _section('Runtime'),
    const _RustBackendCard(),
    _section('Language'),
    HubCard(
      children: [
        _dropdownRow(
          'Interface Language',
          'Switch display language for the entire Antigravity UI and plugin panels.',
          widget.state.settings.interfaceLanguage,
          const [
            'System default',
            'English (United States)',
            'Deutsch (Deutschland)',
            'Español (España)',
            'Français (France)',
            '日本語 (日本)',
            '한국어 (대한민국)',
            '中文 (中国)',
          ],
          (v) {
            widget.state.setInterfaceLanguage(v);
            setState(() {});
          },
        ),
      ],
    ),
  ];

  List<Widget> _notifications() => [
    _title('Notifications', 'Manage your notification preferences.'),
    _section('Notification Preferences'),
    HubCard(
      children: [
        HubSettingRow(
          label: 'Enable Notifications for Agent',
          description:
              'Show system notifications when your action is needed or the agent finishes.',
          trailing: HubSwitch(
            value: widget.state.settings.notificationsEnabled,
            onChanged: (v) {
              widget.state.setNotificationsEnabled(v);
              setState(() {});
            },
          ),
        ),

        _divider(),
        HubSettingRow(
          label: 'Restore terminal tabs',
          description:
              'Recreate terminal tabs (profile and starting '
              'directory, not the running process) on the next launch.',
          trailing: HubSwitch(
            value: widget.state.settings.restoreTerminalTabs,
            onChanged: (v) {
              widget.state.setRestoreTerminalTabs(v);
              setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Terminal bypasses sandbox',
          description:
              'Terminal tabs run commands directly in your shell. Agent '
              'sandboxing, dangerous-command approval and output redaction do '
              'not apply there; use the agent run_command tool when those '
              'matter.',
          trailing: Icon(
            Icons.warning_amber_outlined,
            size: 15,
            color: HubColors.textDim,
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Subagent worktrees',
          description:
              'Each general subagent edits its own git worktree/branch; review '
              'the diff and merge or discard it from the Agent manager. Falls '
              'back to the shared workspace outside git repositories.',
          trailing: HubSwitch(
            value: widget.state.settings.subagentWorktrees,
            onChanged: (v) {
              widget.state.setSubagentWorktrees(v);
              setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Self-check before done',
          description:
              'After a turn that changed files, run the project’s own test '
              'command (flutter test, npm test, cargo test, go test, pytest '
              'or make test) once and show the result before the agent calls '
              'the task complete.',
          trailing: HubSwitch(
            value: widget.state.settings.selfCheckOnFinish,
            onChanged: (v) {
              widget.state.setSelfCheckOnFinish(v);
              setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Enable Sounds for Agent',
          description:
              'Play a sound when your action is needed or the agent finishes.',
          trailing: HubSwitch(
            value: widget.state.settings.notificationSounds,
            onChanged: (v) {
              widget.state.setNotificationSounds(v);
              setState(() {});
            },
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Volume',
          eyebrow: 'Chime volume',
          description: 'Set the volume of agent sounds.',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 150,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 12,
                    ),
                  ),
                  child: Slider(
                    value: widget.state.settings.notificationVolume,
                    activeColor: HubColors.accent,
                    inactiveColor: HubColors.borderHi,
                    onChanged: widget.state.settings.notificationSounds
                        ? (v) {
                            widget.state.setNotificationVolume(v);
                            setState(() {});
                          }
                        : null,
                  ),
                ),
              ),
              SizedBox(
                width: 38,
                child: Text(
                  '${(widget.state.settings.notificationVolume * 100).round()}%',
                  textAlign: TextAlign.right,
                  style: hubText(12, color: HubColors.textDim),
                ),
              ),
            ],
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Test notification',
          description:
              'Send a notification and chime with the current settings.',
          trailing: HubGhostButton(
            label: 'Test',
            onTap: () async {
              final result = await widget.state.testNotification();
              if (mounted) _info('Notifications', result);
            },
          ),
        ),
      ],
    ),
  ];

  /// The Updates card rebuilds from `AppState` directly so a progress update
  /// does not depend on a `setState` call inside the download loop.
  Widget _updatesPanel() {
    return AnimatedBuilder(
      animation: widget.state,
      builder: (context, _) {
        final state = widget.state;
        final info = state.availableUpdate;
        final busy = state.updateBusy;
        final downloading = state.updatePhase == UpdatePhase.downloading;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _section('Updates'),
            HubCard(
              children: [
                HubSettingRow(
                  label: 'Automatic Check for Updates',
                  description:
                      'Automatically check for a new version and prompt you to '
                      'restart. When disabled, use Check for Updates.',
                  trailing: HubSwitch(
                    value: state.settings.automaticUpdates,
                    onChanged: (v) {
                      state.setAutomaticUpdates(v);
                      setState(() {});
                    },
                  ),
                ),
                _divider(),
                HubSettingRow(
                  label: 'Update channel',
                  description: state.updateChannel == 'beta'
                      ? 'Beta receives prereleases and may be less stable.'
                      : 'Stable receives tested releases only.',
                  trailing: HubValueChip(
                    label: state.updateChannel == 'beta' ? 'Beta' : 'Stable',
                    onTap: busy
                        ? null
                        : () async {
                            final picked = await _pickOption(const [
                              'stable',
                              'beta',
                            ]);
                            if (picked == null) return;
                            state.setUpdateChannel(picked);
                            if (mounted) setState(() {});
                          },
                  ),
                ),
                _divider(),
                HubSettingRow(
                  label: 'Check for Updates',
                  description: state.updateStatus.isEmpty
                      ? 'Antigravity Flutter $kAppVersion · '
                            '${state.updateChannel} channel'
                      : state.updateStatus,
                  descriptionMaxLines: 3,
                  trailing: switch (state.updatePhase) {
                    UpdatePhase.checking => Text(
                      'Checking…',
                      style: hubText(12, color: HubColors.textDim),
                    ),
                    UpdatePhase.downloading => HubGhostButton(
                      label: 'Cancel',
                      onTap: state.cancelUpdate,
                    ),
                    UpdatePhase.verifying => Text(
                      'Verifying…',
                      style: hubText(12, color: HubColors.textDim),
                    ),
                    UpdatePhase.installing => Text(
                      'Installing…',
                      style: hubText(12, color: HubColors.textDim),
                    ),
                    UpdatePhase.ready => HubPrimaryButton(
                      label: 'Install',
                      onTap: () => _confirmInstall(state),
                    ),
                    UpdatePhase.restart => HubGhostButton(
                      label: 'Restart later',
                      onTap: state.dismissUpdate,
                    ),
                    _ => HubGhostButton(
                      label: 'Check',
                      onTap: state.checkForUpdates,
                    ),
                  },
                ),
                if (downloading ||
                    state.updatePhase == UpdatePhase.verifying ||
                    state.updatePhase == UpdatePhase.installing) ...[
                  _divider(),
                  _updateProgress(state),
                ],
                if (info != null &&
                    state.updatePhase != UpdatePhase.restart) ...[
                  _divider(),
                  _updateDetails(info),
                ],
                if (state.updateError.isNotEmpty) ...[
                  _divider(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ActionableError.fromMessage(
                            state.updateError,
                            context: 'update',
                          ).cause,
                          style: hubText(
                            12,
                            color: HubColors.red,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Next: ${ActionableError.fromMessage(state.updateError, context: 'update').nextStep}',
                          style: hubText(
                            11.5,
                            color: HubColors.textDim,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 6),
                        HubGhostButton(
                          label: 'Dismiss',
                          onTap: state.dismissUpdate,
                        ),
                      ],
                    ),
                  ),
                ],
                _divider(),
                HubSettingRow(
                  label: 'Update manifest URL',
                  description: state.updateManifestUrl.isEmpty
                      ? 'No manifest configured; update checks are local.'
                      : state.updateManifestUrl,
                  descriptionMaxLines: 1,
                  trailing: HubGhostButton(
                    label: 'Edit',
                    onTap: _editUpdateUrl,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _updateProgress(AppState state) {
    final progress = state.updateProgress;
    final downloading = state.updatePhase == UpdatePhase.downloading;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LinearProgressIndicator(
            minHeight: 3,
            value: downloading ? progress.fraction : null,
            backgroundColor: HubColors.cardHi,
            color: HubColors.accent,
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: Text(
                  state.updateStatus.isEmpty
                      ? (downloading ? 'Downloading…' : 'Working…')
                      : state.updateStatus,
                  style: hubText(11.5, color: HubColors.textDim),
                ),
              ),
              if (downloading)
                Text(
                  progress.label,
                  style: hubText(11.5, color: HubColors.textFaint),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _updateDetails(UpdateInfo info) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.system_update_alt, size: 14, color: HubColors.accent),
              const SizedBox(width: 6),
              Text(
                'Version ${info.version}',
                style: hubText(12.5, weight: FontWeight.w600),
              ),
              const Spacer(),
              if (widget.state.updatePhase == UpdatePhase.available)
                HubGhostButton(
                  label: 'Download',
                  onTap: widget.state.downloadUpdate,
                ),
            ],
          ),
          if (info.notes.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              info.notes,
              style: hubText(11.5, color: HubColors.textDim, height: 1.5),
            ),
          ],
          if (info.sha256.isEmpty) ...[
            const SizedBox(height: 5),
            Text(
              'This manifest has no sha256, so the download is refused.',
              style: hubText(11.5, color: HubColors.amber),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _confirmInstall(AppState state) async {
    final info = state.availableUpdate;
    if (info == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => HubDialog(
        title: 'Install ${info.version}?',
        subtitle:
            'The verified bundle is installed next to the running app. '
            'Finish or stop the current run first, then quit and reopen.',
        children: [
          Text(
            'The previous version stays on disk. If the new build fails to '
            'start, the launcher switches back to it automatically, and '
            '`antigravity --rollback` does the same by hand.',
            style: hubText(12.5, color: HubColors.textDim, height: 1.5),
          ),
        ],
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(false),
          ),
          HubPrimaryButton(
            label: 'Install',
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (confirmed == true) await state.installUpdate();
  }

  Future<void> _editFallbackChain() async {
    final controller = TextEditingController(
      text: widget.state.modelFallbackChain.join(', '),
    );
    final value = await showDialog<String>(
      context: context,
      builder: (context) => HubDialog(
        title: 'Fallback chain',
        subtitle:
            'Model labels tried in order after a retryable provider failure. '
            'Comma-separated; unknown labels are ignored.',
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            style: hubText(13),
            decoration: _fieldDecoration('Gemini 3 Flash, GPT-4o mini'),
          ),
        ],
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(),
          ),
          HubPrimaryButton(
            label: 'Save',
            onTap: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
    if (value == null) return;
    final requested = value
        .split(',')
        .map((label) => label.trim())
        .where((label) => label.isNotEmpty)
        .toList();
    final known = {for (final model in widget.state.models) model.label};
    widget.state.setModelFallbackChain(requested);
    final dropped = requested.where((l) => !known.contains(l)).toList();
    if (mounted) {
      setState(() {});
      if (dropped.isNotEmpty) {
        await _info(
          'Fallback chain',
          'Ignored unknown model label${dropped.length == 1 ? '' : 's'}: '
              '${dropped.join(', ')}.',
        );
      }
    }
  }

  Future<void> _editUpdateUrl() async {
    final controller = TextEditingController(
      text: widget.state.updateManifestUrl,
    );
    final value = await showDialog<String>(
      context: context,
      builder: (context) => HubDialog(
        title: 'Update manifest URL',
        subtitle: 'HTTPS URL of an update manifest with version and url keys.',
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            style: hubText(13),
            decoration: _fieldDecoration(
              'https://example.com/antigravity.json',
            ),
          ),
        ],
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(),
          ),
          HubPrimaryButton(
            label: 'Save',
            onTap: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
    if (value != null) {
      widget.state.updateManifestUrl = value.trim();
      if (mounted) setState(() {});
    }
  }

  double _estimatedCost() {
    var total = 0.0;
    for (final entry in widget.state.hub.usageByModel.entries) {
      total += entry.value.cost(entry.key);
    }
    return total;
  }

  String _budgetLabel(int value) => value <= 0
      ? 'Unlimited'
      : value >= 1000000
      ? '${(value / 1000000).toStringAsFixed(value % 1000000 == 0 ? 0 : 1)}M'
      : '${(value / 1000).round()}k';

  int _parseCompact(String choice) {
    if (choice == 'Unlimited') return 0;
    final lower = choice.toLowerCase();
    if (lower.endsWith('m')) {
      return ((double.tryParse(lower.substring(0, lower.length - 1)) ?? 0) *
              1000000)
          .round();
    }
    if (lower.endsWith('k')) {
      return ((double.tryParse(lower.substring(0, lower.length - 1)) ?? 0) *
              1000)
          .round();
    }
    return int.tryParse(choice) ?? 0;
  }

  Future<void> _setBudget(
    List<String> options,
    void Function(String choice) apply,
  ) async {
    final picked = await _pickOption(options);
    if (picked == null) return;
    apply(picked);
    if (mounted) setState(() {});
  }

  Future<String?> _pickOption(List<String> options) async {
    return showMenu<String>(
      context: context,
      color: HubColors.menu,
      position: RelativeRect.fromLTRB(
        MediaQuery.sizeOf(context).width / 2,
        MediaQuery.sizeOf(context).height / 2,
        40,
        40,
      ),
      items: [
        for (final option in options)
          PopupMenuItem(
            value: option,
            height: 34,
            child: Text(option, style: hubText(12.5)),
          ),
      ],
    );
  }

  Future<void> _editGatewayTimeout() async {
    final controller = TextEditingController(
      text: '${widget.state.settings.gatewayTimeoutSeconds}',
    );
    final value = await showDialog<String>(
      context: context,
      builder: (context) => HubDialog(
        title: 'Request timeout',
        subtitle: 'Seconds per model attempt (20–600).',
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            style: hubText(13),
            decoration: _fieldDecoration('180'),
          ),
        ],
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(),
          ),
          HubPrimaryButton(
            label: 'Save',
            onTap: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
    final seconds = int.tryParse(value?.trim() ?? '');
    if (seconds != null) {
      widget.state.setGatewayTimeoutSeconds(seconds);
      if (mounted) setState(() {});
    }
  }

  Future<void> _manageWorkspaceRoots() async {
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: HubColors.panel,
          title: Text('Workspace roots', style: hubText(15)),
          content: SizedBox(
            width: 560,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Primary: ${widget.state.settings.workspacePath}',
                  style: hubText(11.5, color: HubColors.textDim),
                ),
                const SizedBox(height: 10),
                if (widget.state.extraWorkspaceRoots.isEmpty)
                  Text(
                    'No extra roots yet. Add another folder from this '
                    'monorepo; it gets its own rules and is searchable.',
                    style: hubText(11.5, color: HubColors.textFaint),
                  )
                else
                  for (final root in widget.state.extraWorkspaceRoots)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(root.name, style: hubText(12.5)),
                                Text(
                                  root.path,
                                  overflow: TextOverflow.ellipsis,
                                  style: hubText(
                                    11,
                                    color: HubColors.textFaint,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          HubGhostButton(
                            label: 'Remove',
                            onTap: () {
                              widget.state.removeWorkspaceRoot(root.id);
                              setDialogState(() {});
                              setState(() {});
                            },
                          ),
                        ],
                      ),
                    ),
                const SizedBox(height: 10),
                HubPrimaryButton(
                  label: 'Add root',
                  onTap: () async {
                    final added = await _addWorkspaceRootDialog();
                    if (!added) return;
                    setDialogState(() {});
                    setState(() {});
                  },
                ),
              ],
            ),
          ),
          actions: [
            HubGhostButton(
              label: 'Done',
              onTap: () => Navigator.of(dialog).pop(),
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<bool> _addWorkspaceRootDialog() async {
    final path = TextEditingController();
    final name = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: HubColors.panel,
        title: Text('Add workspace root', style: hubText(15)),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: path,
                autofocus: true,
                style: hubText(10.5),
                decoration: _fieldDecoration('/path/to/another/folder'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: name,
                style: hubText(10.5),
                decoration: _fieldDecoration('Name (optional)'),
              ),
            ],
          ),
        ),
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(false),
          ),
          HubPrimaryButton(
            label: 'Add',
            onTap: () {
              final error = widget.state.addWorkspaceRoot(
                path.text,
                name: name.text,
              );
              if (error.isNotEmpty) {
                ScaffoldMessenger.maybeOf(
                  context,
                )?.showSnackBar(SnackBar(content: Text(error)));
                return;
              }
              Navigator.of(context).pop(true);
            },
          ),
        ],
      ),
    );
    path.dispose();
    name.dispose();
    return result == true;
  }

  Future<void> _migrateSecrets() async {
    final moved = await widget.state.migrateSecretsToKeyring();
    if (!mounted) return;
    setState(() {});
    final message = moved
        ? 'Credentials moved to ${widget.state.secretsDescription}.'
        : 'Nothing to migrate, or no encrypted backend is available '
              '(${widget.state.secretsDescription}).';
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _createSupportBundle() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: HubColors.panel,
        title: Text('Create support bundle?', style: hubText(15)),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Included: app version, OS, settings, run journal, usage '
                'counters, permissions and the 10 most recent tool-output logs.',
                style: hubText(12.5, color: HubColors.textDim),
              ),
              const SizedBox(height: 8),
              Text(
                'Not included: conversations, API keys, the credential vault, '
                'MCP OAuth tokens and unsaved editor buffers. Included text is '
                'redacted before zipping. Nothing is uploaded.',
                style: hubText(12.5, color: HubColors.textDim),
              ),
            ],
          ),
        ),
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(false),
          ),
          HubGhostButton(
            label: 'Create bundle',
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final result = await widget.state.createSupportBundle();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: HubColors.panel,
        title: Text('Support bundle created', style: hubText(15)),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(result.path, style: hubText(12.5)),
              const SizedBox(height: 8),
              Text(
                '${(result.bytes / 1024).toStringAsFixed(1)} KiB · '
                '${result.entries.length} files · '
                '${result.redactions} redaction(s)',
                style: hubText(12, color: HubColors.textDim),
              ),
              const SizedBox(height: 8),
              Text(
                result.entries.join(', '),
                style: hubText(11.5, color: HubColors.textFaint),
              ),
            ],
          ),
        ),
        actions: [
          HubGhostButton(
            label: 'Close',
            onTap: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Future<void> _checkWorkspaceHealth() async {
    final checks = await widget.state.workspaceHealth();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: HubColors.panel,
        title: Text('Workspace health', style: hubText(15)),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                WorkspaceHealth.summary(checks),
                style: hubText(12.5, color: HubColors.textDim),
              ),
              const SizedBox(height: 12),
              for (final check in checks)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        check.ok
                            ? Icons.check_circle_outline
                            : Icons.error_outline,
                        size: 15,
                        color: check.ok ? HubColors.green : HubColors.red,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(check.label, style: hubText(12.5)),
                            Text(
                              check.detail,
                              style: hubText(11.5, color: HubColors.textDim),
                            ),
                            if (check.hint.isNotEmpty)
                              Text(
                                check.hint,
                                style: hubText(11.5, color: HubColors.amber),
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
          HubGhostButton(
            label: 'Close',
            onTap: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Future<void> _rotateSecrets() async {
    final ok = await widget.state.rotateCredentialKey();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Credential key rotated; existing secrets were re-encrypted.'
              : 'No rotating backend is active (${widget.state.secretsDescription}).',
        ),
      ),
    );
  }

  List<Widget> _appearance() => [
    _title(
      'Appearance',
      "Configure the agent's visual theme and display preferences.",
    ),
    _section('Chat'),
    HubCard(
      children: [
        _segmentedRow(
          label: 'Conversation steps',
          description: 'Choose how much detail is shown during a conversation.',
          options: const [('Default', 'Default'), ('Verbose', 'Verbose')],
          value: _steps,
          onChanged: (v) => setState(() => _steps = v),
        ),
      ],
    ),
    _section('Appearance'),
    HubCard(
      children: [
        HubSettingRow(
          label: 'Theme',
          description:
              'System follows the desktop setting; light and dark '
              'use the same layout and tokens.',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (value, icon) in const [
                ('system', Icons.brightness_auto_outlined),
                ('light', Icons.light_mode_outlined),
                ('dark', Icons.dark_mode_outlined),
              ])
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: GestureDetector(
                    onTap: () {
                      widget.state.setThemeMode(value);
                      setState(() {});
                    },
                    child: Container(
                      width: 30,
                      height: 26,
                      decoration: BoxDecoration(
                        color: widget.state.settings.themeMode == value
                            ? HubColors.hover
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Icon(icon, size: 15, color: HubColors.textDim),
                    ),
                  ),
                ),
            ],
          ),
        ),
        _divider(),
        _segmentedRow(
          label: 'Contrast',
          description:
              'Strong raises dim text and outlines for better '
              'readability; every panel reads the same tokens.',
          options: const [('default', 'Default'), ('strong', 'Strong')],
          value: widget.state.settings.uiContrast == 'strong'
              ? 'Strong'
              : 'Default',
          onChanged: (v) {
            widget.state.setUiContrast(v.toLowerCase());
            setState(() {});
          },
        ),
        _divider(),
        HubSettingRow(
          label: 'Reduce motion',
          description:
              'Disables transition animations across the app (also honours the '
              'OS reduced-motion preference).',
          trailing: HubSwitch(
            value: widget.state.settings.reduceMotion,
            onChanged: (v) {
              widget.state.setReduceMotion(v);
              setState(() {});
            },
          ),
        ),
        _divider(),
        _dropdownRow(
          'Font',
          'Applied to the hub, panels and dialogs. System is the bundled '
              'default (Liberation Sans).',
          widget.state.settings.uiFont,
          const ['System', 'Google Sans', 'Roboto', 'Inter', 'Liberation Sans'],
          (v) {
            widget.state.setUiFont(v);
            setState(() {});
          },
        ),
        _divider(),
        _dropdownRow(
          'Font size',
          'Scales every panel; 14px is the default (matches Antigravity).',
          '${widget.state.settings.uiFontSize}px',
          const ['12px', '13px', '14px', '15px', '16px'],
          (v) {
            widget.state.setUiFontSize(
              int.tryParse(v.replaceAll('px', '')) ?? 14,
            );
            setState(() {});
          },
        ),
      ],
    ),
    _section('Theme tokens'),
    HubCard(
      children: [
        _swatchRow('Background', _hex(HubColors.canvas), HubColors.canvas),
        _divider(),
        _swatchRow('Foreground', _hex(HubColors.text), HubColors.text),
        _divider(),
        _swatchRow('Accent', _hex(HubColors.accent), HubColors.accent),
        _divider(),
        HubSettingRow(
          label: 'Audit',
          description:
              'Panels, dialogs, editor, terminal, git, agents and inbox all '
              'read these tokens; a contrast change applies immediately.',
          trailing: Icon(
            Icons.chevron_right,
            size: 16,
            color: HubColors.textDim,
          ),
          onTap: () => _info(
            'Theme audit',
            'The app renders one palette at a time (single-window). '
                'Settings geometry, semantic status colors and syntax '
                'highlighting have light variants; literal colors outside the '
                'palette are listed in docs/theme.md.',
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Advanced Settings',
          trailing: Icon(
            Icons.chevron_right,
            size: 16,
            color: HubColors.textDim,
          ),
          onTap: () => _info(
            'Advanced Settings',
            'Appearance is stored in settings.json as themeMode '
                '(system|light|dark), uiContrast (default|strong), uiFont and '
                'uiFontSize. An unknown or missing value falls back to dark.',
          ),
        ),
      ],
    ),
  ];

  final _shortcutSearch = TextEditingController();
  String _shortcutQuery = '';

  /// The shipped shortcut table, section for section.
  static const _shortcutGroups = <(String, List<(String, List<String>)>)>[
    (
      'Navigation',
      [
        ('Open Conversation Picker', ['Ctrl+K']),
        ('Open File Search', ['Ctrl+P']),
        ('Open Command Palette', ['Ctrl+Shift+P']),
        ('New Conversation', ['Ctrl+Shift+O', 'Ctrl+Shift+L']),
        ('Select Previous Conversation', ['Alt+Up']),
        ('Select Next Conversation', ['Alt+Down']),
        ('Move Conversation Up', ['Alt+Shift+Up']),
        ('Move Conversation Down', ['Alt+Shift+Down']),
        ('Previous Side Panel Tab', ['Ctrl+Shift+,']),
        ('Next Side Panel Tab', ['Ctrl+Shift+.']),
        ('Open Keyboard Shortcuts', ['Ctrl+Shift+/']),
        ('Open Settings', ['Ctrl+,']),
        ('Open Conversation in New Tab', ['Ctrl+Click', 'Middle Click']),
      ],
    ),
    (
      'Conversation',
      [
        ('Focus Input', ['Ctrl+I']),
        ('Jump to Previous Prompt', ['Ctrl+Alt+[']),
        ('Jump to Next Prompt', ['Ctrl+Alt+]']),
        ('Cancel Generation', ['Ctrl+D']),
        ('Toggle Model Selector', ['Ctrl+/']),
        ('Toggle Project Selector', ['Ctrl+;']),
        ('Toggle Environment Selector', ['Ctrl+.']),
        ('Start Voice Recording', ['Ctrl+M']),
        ('Find in Conversation', ['Ctrl+F']),
        ('Find in Pane', ['Ctrl+F']),
        ('Add to Chat/Quote', ['Ctrl+I']),
        ('Comment on Selection', ['C', 'Ctrl+Alt+M']),
        ('Split Conversation Horizontally', ['Ctrl+D']),
        ('Split Conversation Vertically', ['Ctrl+Shift+D']),
        ('Pin / Unpin Conversation', ['Alt+Shift+P']),
        ('Archive This Conversation', ['Ctrl+Alt+A']),
      ],
    ),
    (
      'Layout Controls',
      [
        ('Toggle Sidebar', ['Ctrl+B']),
        ('Toggle Side Panel', ['Ctrl+Alt+B']),
        ('Toggle Overview Panel', ['Ctrl+Alt+O']),
        ('Toggle Terminal', ['Ctrl+J', 'Ctrl+`']),
        ('Split Terminal', ['Ctrl+Shift+5']),
        ('New Terminal Tab', ['Ctrl+Shift+`']),
        ('Terminal: Add to Chat', ['Ctrl+L']),
        ('Terminal: Select All', ['Ctrl+Shift+A']),
      ],
    ),
  ];

  Future<void> _recordShortcut(ShortcutAction action) async {
    final map = ShortcutMap(widget.state.settings.shortcutOverrides);
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _ShortcutRecorder(
        action: action,
        map: map,
        customized: map.isCustomized(action.id),
      ),
    );
    if (result == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (result.isEmpty) {
      widget.state.resetShortcut(action.id);
      setState(() {});
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${action.label} reset to '
            '${action.defaultBinding}.',
          ),
        ),
      );
      return;
    }
    final problem = widget.state.setShortcut(action.id, result);
    setState(() {});
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          problem ??
              '${action.label} is now $result. '
                  'Shortcuts are checked for conflicts before saving.',
        ),
      ),
    );
  }

  /// One row per remappable action. The keycap is the button: clicking it
  /// opens the recorder, and a customized row grows a reset button.
  Widget _shortcutRow(ShortcutAction action, ShortcutMap map) {
    final binding = map.bindingFor(action);
    final customized = map.isCustomized(action.id);
    return HubSettingRow(
      label: action.label,
      eyebrow: customized ? 'Customized' : null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (customized)
            HubIconButton(
              icon: Icons.restart_alt,
              size: 14,
              box: 26,
              tooltip: 'Reset to ${action.defaultBinding}',
              onTap: () {
                widget.state.resetShortcut(action.id);
                setState(() {});
              },
            ),
          const SizedBox(width: 4),
          Tooltip(
            message: 'Record a new shortcut for ${action.label}',
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => _recordShortcut(action),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                child: _keycaps(binding),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _shortcuts() {
    final map = ShortcutMap(widget.state.settings.shortcutOverrides);
    final query = _shortcutQuery.trim().toLowerCase();
    bool matchesAction(ShortcutAction action) =>
        query.isEmpty ||
        action.label.toLowerCase().contains(query) ||
        action.section.toLowerCase().contains(query) ||
        map.bindingFor(action).toLowerCase().contains(query);
    bool matchesFixed((String, List<String>) row) =>
        query.isEmpty ||
        row.$1.toLowerCase().contains(query) ||
        row.$2.any((keys) => keys.toLowerCase().contains(query));

    // Remappable actions, grouped by their section.
    final remappable = <Widget>[];
    for (final section in {for (final a in kShortcutActions) a.section}) {
      final visible = kShortcutActions
          .where((a) => a.section == section && matchesAction(a))
          .toList();
      if (visible.isEmpty) continue;
      remappable
        ..add(_section(section))
        ..add(
          HubCard(
            children: [
              for (var i = 0; i < visible.length; i++) ...[
                if (i > 0) _divider(),
                _shortcutRow(visible[i], map),
              ],
            ],
          ),
        );
    }

    // Everything else is widget-local and stays fixed.
    final remappableLabels = {for (final a in kShortcutActions) a.label};
    final fixed = <Widget>[];
    for (final (section, rows) in _shortcutGroups) {
      final visible = rows
          .where((row) => !remappableLabels.contains(row.$1))
          .where(matchesFixed)
          .toList();
      if (visible.isEmpty) continue;
      fixed.add(_section(section));
      fixed.add(
        HubCard(
          children: [
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) _divider(),
              HubSettingRow(
                label: visible[i].$1,
                trailing: _keycapStack(visible[i].$2),
              ),
            ],
          ],
        ),
      );
    }

    final customized = map.customizedCount;
    return [
      _title(
        'Shortcuts',
        'Click a keycap to record a new combination. Changes apply '
            'immediately and conflicts are refused. Editor, terminal and '
            'composer keys are fixed.',
        customized > 0
            ? HubGhostButton(
                label: 'Reset all ($customized)',
                onTap: () {
                  widget.state.resetAllShortcuts();
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('All shortcuts reset.')),
                  );
                },
              )
            : null,
      ),
      _shortcutSearchField(),
      const SizedBox(height: 20),
      if (remappable.isEmpty && fixed.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            'No shortcuts match "$_shortcutQuery".',
            style: hubText(13, color: HubColors.textDim),
          ),
        )
      else ...[
        ...remappable,
        if (fixed.isNotEmpty) ...[
          _section('Fixed'),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'These keys are handled inside the panel that owns them and are '
              'not remappable yet.',
              style: hubText(12, color: HubColors.textDim),
            ),
          ),
          ...fixed,
        ],
      ],
    ];
  }

  Widget _shortcutSearchField() => SizedBox(
    height: 34,
    child: TextField(
      controller: _shortcutSearch,
      style: hubText(13),
      cursorColor: HubColors.text,
      onChanged: (value) => setState(() => _shortcutQuery = value),
      decoration: InputDecoration(
        hintText: 'Search shortcuts...',
        hintStyle: hubText(13, color: HubColors.textFaint),
        prefixIcon: Icon(Icons.search, size: 15, color: HubColors.textDim),
        prefixIconConstraints: const BoxConstraints(minWidth: 36),
        filled: true,
        fillColor: HubColors.input,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: HubColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: HubColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: HubColors.accent),
        ),
      ),
    ),
  );

  /// Rows bind more than one combination in the shipped app; stack them so the
  /// card keeps a single row height rhythm.
  Widget _keycapStack(List<String> bindings) {
    if (bindings.length == 1) return _keycaps(bindings.first);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < bindings.length; i++) ...[
          if (i > 0) const SizedBox(height: 4),
          _keycaps(bindings[i]),
        ],
      ],
    );
  }

  Widget _modelSection({
    required String id,
    required String title,
    required IconData icon,
    required String summary,
    required List<Widget> children,
  }) {
    final open = _openModelSections.contains(id);
    final motion = hubMotion(context, 190);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AnimatedContainer(
        duration: hubMotion(context, 180),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: HubColors.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: open ? HubColors.borderHi : HubColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ModelSectionBar(
              key: ValueKey('model-section-$id'),
              title: title,
              summary: summary,
              icon: icon,
              open: open,
              onTap: () {
                setState(() {
                  if (open) {
                    _openModelSections.remove(id);
                  } else {
                    _openModelSections.add(id);
                  }
                });
              },
            ),
            ClipRect(
              child: AnimatedSize(
                duration: motion,
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: open
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: HubColors.border,
                          ),
                          ...children,
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _models() {
    final usage = widget.state.hub.usage;
    final models = widget.state.models;
    final customModels = widget.state.settings.customModels;
    return [
      _title(
        'Models & Usage',
        'Manage your model quota and credits.',
        HubIconButton(
          icon: Icons.refresh,
          size: 14,
          tooltip: 'Refresh usage',
          onTap: () async {
            await widget.state.reloadUsage();
            if (mounted) setState(() {});
          },
        ),
      ),
      _modelSection(
        id: 'quota',
        title: 'Model Quota',
        icon: Icons.data_usage,
        summary: modelQualifiedName(widget.state.selectedModel),
        children: [
          HubSettingRow(
            label: modelQualifiedName(widget.state.selectedModel),
            eyebrow: 'Selected model',
            description:
                'Capabilities: '
                '${profileFor(widget.state.selectedModel).description}. A model without '
                'tool calls answers in text only; switch models to edit files.',
            trailing: Icon(Icons.memory, size: 15, color: HubColors.textDim),
          ),
          _divider(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  usage.total == 0
                      ? 'No quota information available.'
                      : '${_thousands(usage.total)} tokens used this session',
                  style: hubText(13, color: HubColors.textDim),
                ),
                if (usage.total > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    'input ${_thousands(usage.input)} \u00b7 '
                    'output ${_thousands(usage.output)} \u00b7 '
                    'cached ${_thousands(usage.cached)} \u00b7 '
                    '${usage.calls} calls',
                    style: hubText(12, color: HubColors.textFaint),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'estimated \$${_estimatedCost().toStringAsFixed(2)} at catalog '
                    'prices; provider billing is authoritative',
                    style: hubText(12, color: HubColors.textFaint),
                  ),
                  if (widget.state.sessionTokens > 0)
                    Text(
                      'this app run: ${_thousands(widget.state.sessionTokens)} '
                      'tokens, \$${widget.state.sessionCost.toStringAsFixed(2)}',
                      style: hubText(12, color: HubColors.textFaint),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
      _modelSection(
        id: 'budgets',
        title: 'Budgets',
        icon: Icons.savings_outlined,
        summary: 'Session token, cost and per-turn limits',
        children: [
          HubSettingRow(
            label: 'Session token budget',
            description:
                'Hard stop before a request once this many tokens have '
                'been reported since the app started. Additive across models '
                'and subagents.',
            trailing: HubValueChip(
              label: _budgetLabel(widget.state.settings.sessionTokenBudget),
              onTap: () => _setBudget(
                const ['Unlimited', '250k', '500k', '1M', '2M', '5M'],
                (choice) =>
                    widget.state.setSessionTokenBudget(_parseCompact(choice)),
              ),
            ),
          ),
          _divider(),
          HubSettingRow(
            label: 'Session cost budget',
            description:
                'Stops the run before the estimated spend passes this '
                'figure. Uses the catalog prices, so treat it as a guard rail, '
                'not a bill.',
            trailing: HubValueChip(
              label: widget.state.settings.sessionCostBudget <= 0
                  ? 'Unlimited'
                  : '\$${widget.state.settings.sessionCostBudget.toStringAsFixed(2)}',
              onTap: () => _setBudget(
                const ['Unlimited', '\$1', '\$5', '\$10', '\$25', '\$50'],
                (choice) => widget.state.setSessionCostBudget(
                  choice == 'Unlimited'
                      ? 0
                      : double.tryParse(choice.replaceAll('\$', '')) ?? 0,
                ),
              ),
            ),
          ),
          _divider(),
          HubSettingRow(
            label: 'Per-turn token budget',
            description:
                'Pre-flight estimate for one request: history, system '
                'prompt and attached context. An oversized turn stops before it '
                'is sent and suggests compacting.',
            trailing: HubValueChip(
              label: _budgetLabel(widget.state.settings.turnTokenBudget),
              onTap: () => _setBudget(
                const ['Unlimited', '32k', '64k', '128k', '256k', '512k'],
                (choice) =>
                    widget.state.setTurnTokenBudget(_parseCompact(choice)),
              ),
            ),
          ),
        ],
      ),
      _modelSection(
        id: 'available',
        title: 'Available Models',
        icon: Icons.memory_outlined,
        summary: '${models.length} model${models.length == 1 ? '' : 's'}',
        children: [
          for (var i = 0; i < models.length; i++) ...[
            if (i > 0) _divider(),
            HubSettingRow(
              label: modelQualifiedName(models[i]),
              description: models[i].modelId,
              trailing: widget.state.selectedModel.label == models[i].label
                  ? Icon(Icons.check, size: 16, color: HubColors.accent)
                  : null,
              onTap: () {
                widget.state.selectModel(models[i]);
                setState(() {});
              },
            ),
          ],
        ],
      ),
      _modelSection(
        id: 'custom',
        title: 'Custom Models',
        icon: Icons.tune,
        summary: customModels.isEmpty
            ? 'None configured'
            : '${customModels.length} configured',
        children: [
          if (customModels.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'No custom models yet. Add any OpenAI-compatible endpoint '
                      'or a Gemini model by id.',
                      style: hubText(13, color: HubColors.textDim),
                    ),
                  ),
                  HubGhostButton(label: 'Add model', onTap: _addModel),
                ],
              ),
            )
          else ...[
            for (var i = 0; i < customModels.length; i++) ...[
              if (i > 0) _divider(),
              HubSettingRow(
                label: customModels[i].label,
                description: _modelDescription(customModels[i]),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HubIconButton(
                      icon:
                          widget.state.settings.modelApiKeys[customModels[i]
                                  .label] !=
                              null
                          ? Icons.key
                          : Icons.key_outlined,
                      tooltip: 'API key for this model',
                      onTap: () => _setModelKey(customModels[i]),
                    ),
                    const SizedBox(width: 2),
                    HubIconButton(
                      icon: Icons.edit_outlined,
                      tooltip: 'Edit model',
                      onTap: () => _addModel(existing: customModels[i]),
                    ),
                    const SizedBox(width: 2),
                    HubIconButton(
                      icon: Icons.delete_outline,
                      tooltip: 'Remove model',
                      onTap: () {
                        widget.state.removeCustomModel(customModels[i].label);
                        setState(() {});
                      },
                    ),
                  ],
                ),
              ),
            ],
            _divider(),
            HubSettingRow(
              label: 'Add model',
              description: 'Register another endpoint or model id.',
              trailing: HubGhostButton(label: 'Add', onTap: _addModel),
            ),
          ],
        ],
      ),
      _modelSection(
        id: 'api',
        title: 'API Access',
        icon: Icons.key_outlined,
        summary: 'Defaults for models without their own key',
        children: [
          _ApiField(
            label: 'Gemini API key',
            value: widget.state.settings.geminiApiKey,
            hint: 'AIza\u2026',
            secret: true,
            onSave: (value) => widget.state.updateApiKeys(gemini: value.trim()),
          ),
          _divider(),
          _ApiField(
            label: 'OpenAI-compatible base URL',
            value: widget.state.settings.openaiBaseUrl,
            hint: 'https://api.openai.com/v1',
            onSave: (value) =>
                widget.state.updateApiKeys(baseUrl: value.trim()),
          ),
          _divider(),
          _ApiField(
            label: 'OpenAI-compatible API key',
            value: widget.state.settings.openaiApiKey,
            hint: 'sk-\u2026',
            secret: true,
            onSave: (value) => widget.state.updateApiKeys(openai: value.trim()),
          ),
        ],
      ),
      _modelSection(
        id: 'semantic',
        title: 'Semantic search index',
        icon: Icons.manage_search,
        summary: widget.state.settings.semanticIndexEnabled
            ? 'Enabled \u00b7 opt-in local store'
            : 'Off \u00b7 opt-in local store',
        children: [
          HubSettingRow(
            label: 'Semantic search index',
            description:
                'Off by default. When enabled, semantic_search embeds '
                'workspace chunks through the OpenAI-compatible /embeddings '
                'endpoint and stores vectors locally in '
                '.antigravity/embeddings.json. Nothing is sent or written '
                'while this is off.',
            trailing: HubSwitch(
              value: widget.state.settings.semanticIndexEnabled,
              onChanged: (v) {
                widget.state.setSemanticIndexEnabled(v);
                setState(() {});
              },
            ),
          ),
          _divider(),
          _ApiField(
            label: 'Embedding model',
            value: widget.state.settings.embeddingModel,
            hint: 'text-embedding-3-small',
            onSave: (value) => widget.state.setEmbeddingModel(value),
          ),
          _divider(),
          HubSettingRow(
            label: 'Local index',
            description: 'Delete vectors from this workspace.',
            trailing: HubGhostButton(
              label: 'Clear',
              onTap: () async {
                final message = await widget.state.clearSemanticIndex();
                if (!mounted) return;
                ScaffoldMessenger.maybeOf(
                  context,
                )?.showSnackBar(SnackBar(content: Text(message)));
                setState(() {});
              },
            ),
          ),
        ],
      ),
    ];
  }

  Future<void> _setModelKey(ModelInfo model) async {
    final value = await HubApiKeyDialog.show(
      context,
      title: '${model.label} API key',
      subtitle:
          'Saved for this model only. Leave empty to fall back to the global '
          'key in API Access.',
      current: widget.state.settings.modelApiKeys[model.label] ?? '',
    );
    if (value == null) return;
    widget.state.setModelApiKey(model.label, value);
    setState(() {});
  }

  /// Grouped digits, so a six-figure token count stays readable.
  static String _thousands(int value) {
    final digits = value.abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return '${value < 0 ? '-' : ''}$buffer';
  }

  String _modelDescription(ModelInfo model) {
    final provider = model.provider == 'gemini'
        ? 'Gemini'
        : 'OpenAI-compatible';
    final endpoint = model.provider == 'gemini'
        ? 'gemini-api:/models/${model.modelId}'
        : model.modelId;
    final base = model.baseUrl == null || model.baseUrl!.isEmpty
        ? ''
        : ' · ${model.baseUrl}';
    return '$provider · $endpoint$base';
  }

  Future<void> _addModel({ModelInfo? existing}) async {
    final result = await showDialog<(ModelInfo, String)>(
      context: context,
      builder: (context) => _CustomModelDialog(
        existing: existing,
        existingKey: existing == null
            ? ''
            : widget.state.settings.modelApiKeys[existing.label] ?? '',
      ),
    );
    if (result == null) return;
    final (model, key) = result;
    if (existing != null && existing.label != model.label) {
      widget.state.removeCustomModel(existing.label);
      widget.state.setModelApiKey(existing.label, '');
    }
    widget.state.addCustomModel(model);
    widget.state.setModelApiKey(model.label, key);
    setState(() {});
  }

  List<Widget> _plugins() {
    final servers = widget.state.settings.mcpServers;
    final usage = widget.state.hub.usage;
    return [
      _title(
        'Plugins',
        'Configure default behaviors, skills, and MCP servers. Learn more.',
      ),
      _section('Token Usage'),
      HubCard(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'The breakdown below shows token usage from customizations '
                  'like rules, skills, and MCP. If a budget is exceeded, large '
                  'rules are demoted to path pointers and large customizations '
                  'are excluded automatically.',
                  style: hubText(12.5, color: HubColors.textDim, height: 1.5),
                ),
                const SizedBox(height: 10),
                Text(
                  usage.total == 0
                      ? 'There are no customizations enabled.'
                      : '${_thousands(usage.total)} tokens from rules, skills, '
                            'and MCP.',
                  style: hubText(13, color: HubColors.textBody),
                ),
              ],
            ),
          ),
        ],
      ),
      _section(
        'Installed MCP Servers',
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HubIconButton(
              icon: Icons.health_and_safety_outlined,
              size: 14,
              tooltip: 'Check MCP health',
              onTap: () async {
                final messenger = ScaffoldMessenger.maybeOf(context);
                final results = await widget.state.checkMcpHealth();
                if (!mounted) return;
                setState(() {});
                messenger?.showSnackBar(
                  SnackBar(
                    content: Text(
                      results.isEmpty
                          ? 'No enabled MCP servers to check.'
                          : results.entries
                                .map((entry) => '${entry.key}: ${entry.value}')
                                .join(' · '),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(width: 4),
            HubIconButton(
              icon: Icons.refresh,
              size: 14,
              tooltip: 'Reconnect MCP servers',
              onTap: () async {
                await widget.state.refreshMcp();
                if (mounted) setState(() {});
              },
            ),
            const SizedBox(width: 4),
            HubGhostButton(label: 'Import', onTap: _importMcp),
            const SizedBox(width: 6),
            HubGhostButton(label: 'Add MCP  +', onTap: _addMcp),
          ],
        ),
      ),
      HubCard(
        children: [
          if (servers.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 26),
              child: Column(
                children: [
                  Text(
                    'No MCP servers installed',
                    style: hubText(13.5, color: HubColors.textBody),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Use Add MCP to browse the store.',
                    style: hubText(12.5, color: HubColors.textDim),
                  ),
                ],
              ),
            )
          else
            for (var i = 0; i < servers.length; i++) ...[
              if (i > 0) _divider(),
              HubSettingRow(
                label: servers[i].name,
                description: _mcpCommand(servers[i]),
                descriptionMaxLines: 1,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _mcpStatus(servers[i]),
                    const SizedBox(width: 14),
                    HubSwitch(
                      value: servers[i].enabled,
                      onChanged: (enabled) {
                        widget.state.setMcpEnabled(servers[i].name, enabled);
                        setState(() {});
                      },
                    ),
                    const SizedBox(width: 6),
                    HubIconButton(
                      icon: Icons.delete_outline,
                      tooltip: 'Remove server',
                      onTap: () {
                        widget.state.removeMcpServer(servers[i].name);
                        setState(() {});
                      },
                    ),
                  ],
                ),
              ),
            ],
        ],
      ),
      _section('Plugins'),
      HubCard(
        children: [
          HubSettingRow(
            label: 'Build With Google plugins',
            description:
                'Browse and enable plugins from the Build With Google catalog.',
            trailing: HubGhostButton(
              label: 'Customize',
              onTap: () => _info(
                'Build With Google plugins',
                'The catalog needs a Google account; local plugins are listed above.',
              ),
            ),
          ),
        ],
      ),
    ];
  }

  /// `command args` for stdio servers, the URL for HTTP ones.
  String _mcpCommand(McpServerConfig config) {
    if (config.isHttp) return config.url.trim();
    if (config.command.isEmpty) return 'MCP server';
    final args = config.args.isEmpty ? '' : ' ${config.args.join(' ')}';
    return '${config.command}$args';
  }

  /// Live connection state, straight from the running `McpManager`, so the row
  /// flips to Connected the moment the handshake finishes.
  Widget _mcpStatus(McpServerConfig config) {
    McpServerState? live;
    for (final state in widget.state.mcp.servers) {
      if (state.config.name == config.name) live = state;
    }
    final status = live?.status ?? (config.enabled ? 'connecting' : 'disabled');
    switch (status) {
      case 'ready':
        final tools = live?.tools.length ?? 0;
        return HubStatusDot(
          color: HubColors.green,
          label: tools == 0 ? 'Connected' : 'Connected · $tools tools',
        );
      case 'connecting':
        return HubStatusDot(color: HubColors.amber, label: 'Connecting');
      case 'error':
        return HubStatusDot(
          color: HubColors.red,
          label: 'Error',
          tooltip: live?.error ?? 'The server could not be started.',
        );
      case 'invalid':
        return HubStatusDot(
          color: HubColors.red,
          label: 'Invalid',
          tooltip: live?.error ?? 'The server configuration is incomplete.',
        );
      default:
        return HubStatusDot(color: HubColors.textFaint, label: 'Disabled');
    }
  }

  List<Widget> _browser() => [
    _title(
      'Browser',
      'Configure built-in browser, link opening, and browser subagent preferences.',
    ),
    _section('Browser Subagent'),
    HubCard(
      children: [
        _dropdownRow(
          'Browser JavaScript execution policy',
          'Controls whether the agent can run custom JavaScript to automate complex browser actions.',
          _jsPolicy,
          const ['Disabled', 'Ask', 'Allowed'],
          (v) => setState(() => _jsPolicy = v),
        ),
        _divider(),
        HubSettingRow(
          label: 'Browser actuation rules',
          description: _browserDomainSummary(),
          trailing: HubGhostButton(label: 'Edit', onTap: _editBrowserDomains),
        ),
      ],
    ),
    _section('Browser Network'),
    HubCard(
      children: [
        HubSettingRow(
          label: 'Browser proxy',
          description: _browserProxySummary(),
          descriptionMaxLines: 3,
          trailing: HubGhostButton(label: 'Edit', onTap: _editBrowserProxy),
        ),
        _divider(),
        HubSettingRow(
          label: 'Basic authentication',
          description: _browserBasicAuthSummary(),
          descriptionMaxLines: 3,
          trailing: HubGhostButton(label: 'Edit', onTap: _editBrowserBasicAuth),
        ),
        _divider(),
        HubSettingRow(
          label: 'Client certificates',
          description: _browserClientCertificateSummary(),
          descriptionMaxLines: 3,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              HubGhostButton(
                label: 'Edit',
                onTap: _editBrowserClientCertificates,
              ),
              const SizedBox(width: 6),
              HubGhostButton(
                label: 'Apply policy',
                onTap: _applyBrowserClientCertificatePolicy,
              ),
            ],
          ),
        ),
      ],
    ),
    _section('Local Browser Session'),
    HubCard(
      children: [
        _segmentedRow(
          label: 'Browser tools',
          description: 'Expose browser tools to the agent.',
          options: [
            (widget.state.settings.browserEnabled ? 'On' : 'Off', 'On'),
            ('Off', 'Off'),
          ],
          value: widget.state.settings.browserEnabled ? 'On' : 'Off',
          onChanged: (v) {
            widget.state.setBrowserEnabled(v == 'On');
            setState(() {});
          },
        ),
        _divider(),
        _segmentedRow(
          label: 'Run headless',
          description: 'Launch Chromium without a visible window.',
          options: [
            (widget.state.settings.browserHeadless ? 'On' : 'Off', 'On'),
            ('Off', 'Off'),
          ],
          value: widget.state.settings.browserHeadless ? 'On' : 'Off',
          onChanged: (v) {
            widget.state.setBrowserHeadless(v == 'On');
            setState(() {});
          },
        ),
        _divider(),
        _segmentedRow(
          label: 'Persistent profile',
          description:
              'Reuses cookies, logins and site storage between launches. '
              'Anyone who can open this machine can use those sessions. Off '
              'gives a clean temporary profile that is deleted on close.',
          options: [
            (
              widget.state.settings.browserPersistentProfile ? 'On' : 'Off',
              'On',
            ),
            ('Off', 'Off'),
          ],
          value: widget.state.settings.browserPersistentProfile ? 'On' : 'Off',
          onChanged: (v) {
            widget.state.setBrowserPersistentProfile(v == 'On');
            setState(() {});
          },
        ),
        _divider(),
        HubSettingRow(
          label: 'Profile directory',
          description: widget.state.settings.browserProfileDir.isEmpty
              ? '<workspace>/.antigravity/browser-profile'
              : widget.state.settings.browserProfileDir,
          trailing: HubGhostButton(
            label: 'Change',
            onTap: _editBrowserProfileDir,
          ),
        ),
        _divider(),
        HubSettingRow(
          label: 'Chromium executable',
          description: widget.state.settings.browserExecutable.isEmpty
              ? 'Auto-detected'
              : widget.state.settings.browserExecutable,
          trailing: HubGhostButton(label: 'Change', onTap: _editBrowserPath),
        ),
      ],
    ),
  ];

  List<Widget> _feedbackTab() {
    final user = hubUser();
    const types = [
      'Bug Report',
      'Feature Request',
      'Auth and Billing',
      'Remote Control Issue',
      'General Feedback',
    ];
    return [
      _title('Give Feedback'),
      _section('Feedback Type'),
      for (final type in types)
        InkWell(
          onTap: () => setState(() => _feedbackType = type),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(
                  _feedbackType == type
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                  size: 16,
                  color: _feedbackType == type
                      ? HubColors.accent
                      : HubColors.textFaint,
                ),
                const SizedBox(width: 10),
                Text(type, style: hubText(13)),
              ],
            ),
          ),
        ),
      const SizedBox(height: 26),
      _section('Description'),
      Text(
        'Please describe the issue in detail. The more actionable your '
        'feedback, the quicker our team can address your request. Some '
        'helpful information includes:',
        style: hubText(12.5, color: HubColors.textDim, height: 1.6),
      ),
      const SizedBox(height: 6),
      for (final item in const [
        'Steps to reproduce the issue',
        'Expected behavior',
        'Actual behavior',
        'Any error messages',
        'Any relevant information',
      ])
        Padding(
          padding: const EdgeInsets.only(left: 6, bottom: 3),
          child: Text(
            '•  $item',
            style: hubText(12.5, color: HubColors.textDim, height: 1.5),
          ),
        ),
      const SizedBox(height: 12),
      SizedBox(
        height: 200,
        child: TextField(
          controller: _feedback,
          maxLines: null,
          expands: true,
          textAlignVertical: TextAlignVertical.top,
          style: hubText(13),
          decoration: _fieldDecoration('Describe the bug you encountered...'),
        ),
      ),
      const SizedBox(height: 26),
      _section('Steps to Reproduce'),
      SizedBox(
        height: 140,
        child: TextField(
          controller: _stepsToReproduce,
          maxLines: null,
          expands: true,
          textAlignVertical: TextAlignVertical.top,
          style: hubText(13),
          decoration: _fieldDecoration(
            'Step-by-step instructions to reproduce the bug...',
          ),
        ),
      ),
      const SizedBox(height: 18),
      Row(
        children: [
          Expanded(
            child: Text(
              'Send feedback as ${user.email}',
              style: hubText(12, color: HubColors.textDim),
            ),
          ),
          HubPrimaryButton(
            label: 'Submit',
            onTap: () {
              widget.state.hub.inbox.add(
                title: 'Feedback: $_feedbackType',
                body: [
                  _feedback.text,
                  _stepsToReproduce.text,
                ].where((text) => text.trim().isNotEmpty).join('\n\n'),
                kind: 'feedback',
                source: hubUser().email,
              );
              widget.state.automationChanged();
              _info('Feedback submitted', 'Saved locally to the inbox.');
            },
          ),
        ],
      ),
    ];
  }

  String _feedbackType = 'Bug Report';
  final _feedback = TextEditingController();
  final _stepsToReproduce = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    _shortcutSearch.dispose();
    _feedback.dispose();
    _stepsToReproduce.dispose();
    super.dispose();
  }

  Widget _dropdownRow(
    String label,
    String? description,
    String value,
    List<String> options,
    ValueChanged<String> onChanged,
  ) {
    return HubSettingRow(
      label: label,
      description: description,
      trailing: HubValueChip(
        label: value,
        onTap: () async {
          final picked = await showMenu<String>(
            context: context,
            color: HubColors.menu,
            position: RelativeRect.fromLTRB(
              MediaQuery.sizeOf(context).width / 2,
              MediaQuery.sizeOf(context).height / 2,
              40,
              40,
            ),
            items: [
              for (final option in options)
                PopupMenuItem(
                  value: option,
                  height: 34,
                  child: Text(option, style: hubText(12.5)),
                ),
            ],
          );
          if (picked != null) onChanged(picked);
        },
      ),
    );
  }

  Widget _openChip(VoidCallback onTap) =>
      HubGhostButton(label: 'Open', onTap: onTap);

  static String _hex(Color color) =>
      '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

  Widget _swatchRow(String label, String hex, Color color) => HubSettingRow(
    label: label,
    trailing: HubValueChip(
      label: hex,
      chevron: false,
      leading: Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: HubColors.borderHi),
        ),
      ),
    ),
  );

  static const _keyGlyphs = {'Up': '↑', 'Down': '↓', 'Left': '←', 'Right': '→'};

  Widget _keycaps(String keys) {
    final parts = [for (final key in keys.split('+')) _keyGlyphs[key] ?? key];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Text('+', style: hubText(11, color: HubColors.textFaint)),
            ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: HubColors.cardHi,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: HubColors.borderHi),
            ),
            child: Text(
              parts[i],
              style: hubText(11, color: HubColors.textBody),
            ),
          ),
        ],
      ],
    );
  }

  Widget _divider() => Divider(
    height: 1,
    thickness: 1,
    indent: 16,
    endIndent: 16,
    color: HubColors.cardHi,
  );

  InputDecoration _fieldDecoration(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: hubText(12.5, color: HubColors.textFaint),
    filled: true,
    fillColor: HubColors.input,
    isDense: true,
    contentPadding: const EdgeInsets.all(12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: HubColors.borderHi),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: HubColors.borderHi),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: HubColors.accent),
    ),
  );

  Future<void> _editEgressList({
    required String title,
    required String subtitle,
    required String current,
    required void Function(String) onSave,
  }) async {
    final controller = TextEditingController(text: current);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => HubDialog(
        title: title,
        subtitle: subtitle,
        width: 520,
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            minLines: 6,
            maxLines: 12,
            style: hubText(12).copyWith(fontFamily: 'monospace'),
            decoration: _fieldDecoration('example.com\n*.example.org'),
          ),
        ],
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(),
          ),
          HubPrimaryButton(
            label: 'Save',
            onTap: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value != null) {
      onSave(value);
      if (mounted) setState(() {});
    }
  }

  Future<void> _editEgressProxy() async {
    final controller = TextEditingController(
      text: widget.state.settings.egressProxy,
    );
    final value = await showDialog<String>(
      context: context,
      builder: (context) => HubDialog(
        title: 'Proxy',
        subtitle:
            'host:port or http://host:port. Proxy authentication is not '
            'supported; requests go direct when the value is invalid.',
        width: 480,
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            style: hubText(13).copyWith(fontFamily: 'monospace'),
            decoration: _fieldDecoration('127.0.0.1:8080'),
          ),
        ],
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(),
          ),
          HubPrimaryButton(
            label: 'Save',
            onTap: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value != null) {
      widget.state.setEgressProxy(value);
      if (mounted) setState(() {});
    }
  }

  /// Error variant of [_info]: classifies the failure and offers copy/open
  /// logs instead of dumping a raw exception string.
  Future<void> _report(String title, Object error, {String? contextLabel}) {
    return showErrorDialog(
      context,
      ActionableError.from(error, context: contextLabel),
      logsPath: widget.state.settingsStore.storage.directoryPath ?? '',
      contextLabel: contextLabel ?? title,
      title: title,
    );
  }

  Future<void> _info(String title, String body) async {
    await showDialog<void>(
      context: context,
      builder: (context) => HubDialog(
        title: title,
        width: 460,
        children: [
          Text(body, style: hubText(13, color: HubColors.textDim, height: 1.5)),
        ],
        actions: [
          HubPrimaryButton(
            label: 'OK',
            onTap: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Future<void> _addMcp() async {
    final name = TextEditingController();
    final command = TextEditingController();
    final args = TextEditingController();
    final env = TextEditingController();
    final url = TextEditingController();
    final headers = TextEditingController();
    final timeout = TextEditingController(text: '30000');
    var transport = 'stdio';
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => HubDialog(
          title: 'Add MCP server',
          subtitle: 'Register a stdio process or a streamable HTTP endpoint.',
          width: 560,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 430),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: name,
                      autofocus: true,
                      style: hubText(13),
                      decoration: _fieldDecoration('Name, e.g. filesystem'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Text(
                          'Transport',
                          style: hubText(12.5, color: HubColors.textDim),
                        ),
                        const Spacer(),
                        HubSegmented<String>(
                          options: const [('stdio', 'stdio'), ('http', 'HTTP')],
                          value: transport,
                          onChanged: (v) => setLocal(() => transport = v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (transport == 'stdio') ...[
                      TextField(
                        controller: command,
                        style: hubText(13),
                        decoration: _fieldDecoration(
                          'Command, e.g. npx (or a full command line)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: args,
                        minLines: 2,
                        maxLines: 4,
                        style: hubText(12.5),
                        decoration: _fieldDecoration(
                          'Arguments, one per line, e.g.\n-y\n@modelcontextprotocol/server-filesystem\n/tmp',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: env,
                        minLines: 1,
                        maxLines: 3,
                        style: hubText(12.5),
                        decoration: _fieldDecoration(
                          'Environment, KEY=VALUE per line (optional)',
                        ),
                      ),
                    ] else ...[
                      TextField(
                        controller: url,
                        style: hubText(13),
                        decoration: _fieldDecoration(
                          'Server URL, e.g. https://example.com/mcp',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: headers,
                        minLines: 1,
                        maxLines: 3,
                        style: hubText(12.5),
                        decoration: _fieldDecoration(
                          'Headers, Key: Value per line (optional)',
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: timeout,
                      style: hubText(13),
                      decoration: _fieldDecoration('Timeout in milliseconds'),
                    ),
                  ],
                ),
              ),
            ),
          ],
          actions: [
            HubGhostButton(
              label: 'Cancel',
              onTap: () => Navigator.of(context).pop(false),
            ),
            HubPrimaryButton(
              label: 'Add',
              onTap: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );
    if (result != true || name.text.trim().isEmpty) return;
    var cmd = command.text.trim();
    var argList = args.text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    // A full command line pasted into Command is split the way the process
    // launcher expects, so `npx -y pkg` works without filling Arguments.
    if (transport == 'stdio' && argList.isEmpty && cmd.contains(' ')) {
      final parts = splitCommandLine(cmd);
      if (parts.isNotEmpty) {
        cmd = parts.first;
        argList = parts.sublist(1);
      }
    }
    widget.state.addOrUpdateMcpServer(
      McpServerConfig(
        name: name.text.trim(),
        transport: transport,
        command: cmd,
        args: argList,
        env: _parseEnv(env.text),
        url: url.text.trim(),
        headers: _parseHeaders(headers.text),
        timeoutMs: int.tryParse(timeout.text.trim()) ?? 30000,
      ),
    );
    setState(() {});
  }

  Map<String, String> _parseEnv(String text) {
    final result = <String, String>{};
    for (final line in text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final index = trimmed.indexOf('=');
      if (index <= 0) continue;
      result[trimmed.substring(0, index).trim()] = trimmed
          .substring(index + 1)
          .trim();
    }
    return result;
  }

  Map<String, String> _parseHeaders(String text) {
    final result = <String, String>{};
    for (final line in text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final index = trimmed.indexOf(':');
      if (index <= 0) continue;
      result[trimmed.substring(0, index).trim()] = trimmed
          .substring(index + 1)
          .trim();
    }
    return result;
  }

  Future<void> _importMcp() async {
    final controller = TextEditingController();
    String? error;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => HubDialog(
          title: 'Import MCP servers',
          subtitle:
              'Paste an mcpServers JSON block from another client, or a single server object.',
          width: 560,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              minLines: 8,
              maxLines: 12,
              style: hubText(12),
              decoration: _fieldDecoration(
                '{\n  "mcpServers": {\n    "filesystem": {"command": "npx", "args": ["-y", "@modelcontextprotocol/server-filesystem", "/tmp"]}\n  }\n}',
              ),
            ),
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(error!, style: hubText(12, color: HubColors.red)),
            ],
          ],
          actions: [
            HubGhostButton(
              label: 'Cancel',
              onTap: () => Navigator.of(context).pop(false),
            ),
            HubPrimaryButton(
              label: 'Import',
              onTap: () {
                try {
                  parseMcpConfigJson(controller.text);
                } catch (e) {
                  final issue = ActionableError.from(e, context: 'MCP config');
                  setLocal(
                    () => error = '${issue.cause}\nNext: ${issue.nextStep}',
                  );
                  return;
                }
                Navigator.of(context).pop(true);
              },
            ),
          ],
        ),
      ),
    );
    if (result != true) return;
    try {
      final configs = parseMcpConfigJson(controller.text);
      for (final config in configs) {
        widget.state.addOrUpdateMcpServer(config);
      }
      setState(() {});
    } catch (e) {
      if (mounted) {
        await _report('Import MCP servers', e, contextLabel: 'MCP import');
      }
    }
  }

  String _browserDomainSummary() {
    final allowed = widget.state.settings.browserAllowedDomains.trim();
    final blocked = widget.state.settings.browserBlockedDomains.trim();
    if (allowed.isEmpty && blocked.isEmpty) {
      return 'Any http/https page is reachable. Restrict allowed or blocked '
          'domains for agent browser runs.';
    }
    String listed(String value) =>
        value.replaceAll(RegExp(r'[\n,]+'), ', ').trim();
    final parts = <String>[];
    if (allowed.isNotEmpty) parts.add('Allow: ${listed(allowed)}');
    if (blocked.isNotEmpty) parts.add('Block: ${listed(blocked)}');
    return parts.join(' · ');
  }

  Future<void> _editBrowserDomains() async {
    final allowed = TextEditingController(
      text: widget.state.settings.browserAllowedDomains,
    );
    final blocked = TextEditingController(
      text: widget.state.settings.browserBlockedDomains,
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => HubDialog(
        title: 'Browser actuation rules',
        subtitle:
            'One host pattern per line or comma: example.com, *.example.com, '
            'example.com:8443. Blocked wins. An empty allow list permits every '
            'host that is not blocked.',
        children: [
          TextField(
            controller: allowed,
            maxLines: 4,
            decoration: const InputDecoration(
              labelText: 'Allowed domains (empty = all)',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: blocked,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Blocked domains'),
          ),
        ],
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(false),
          ),
          HubPrimaryButton(
            label: 'Save',
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (saved == true) {
      widget.state.setBrowserAllowedDomains(allowed.text);
      widget.state.setBrowserBlockedDomains(blocked.text);
      setState(() {});
    }
  }

  Future<void> _editBrowserProfileDir() async {
    final controller = TextEditingController(
      text: widget.state.settings.browserProfileDir,
    );
    final value = await showDialog<String>(
      context: context,
      builder: (context) => HubDialog(
        title: 'Profile directory',
        subtitle:
            'Directory used when Persistent profile is on. Leave empty for '
            '<workspace>/.antigravity/browser-profile.',
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Path'),
          ),
        ],
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(),
          ),
          HubPrimaryButton(
            label: 'Save',
            onTap: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
    if (value != null) {
      widget.state.setBrowserProfileDir(value.trim());
      setState(() {});
    }
  }

  String _browserProxySummary() {
    final info = widget.state.browserProxyConfig;
    if (info.invalid.isNotEmpty) return info.invalid;
    if (widget.state.settings.browserProxy.trim().isEmpty) {
      return info.proxy.isEmpty
          ? 'Direct connection. Empty follows the Network permissions proxy.'
          : 'Following the Network permissions proxy: ${info.proxy}. '
                'Loopback stays direct.';
    }
    final user = widget.state.settings.browserProxyUsername.trim();
    return 'Proxy ${info.proxy}${user.isEmpty ? '' : ' as $user'}. '
        'Loopback stays direct; credentials are offered on proxy auth '
        'challenges.';
  }

  String _browserBasicAuthSummary() {
    final hosts = widget.state.settings.browserBasicAuthHosts.trim();
    final user = widget.state.settings.browserBasicAuthUsername.trim();
    if (hosts.isEmpty || user.isEmpty) {
      return 'No HTTP basic-auth credentials. Add host patterns and a '
          'username to answer 401 challenges automatically.';
    }
    return 'User $user for: ${hosts.replaceAll(RegExp(r'[\n,]+'), ', ')}. '
        'Other hosts are cancelled instead of prompting.';
  }

  String _browserClientCertificateSummary() {
    final urls = widget.state.settings.browserClientCertificateUrls.trim();
    if (urls.isEmpty) {
      return 'No auto-selected client certificates. Add http(s) origin '
          'patterns and apply Chromium\'s AutoSelectCertificateForUrls policy.';
    }
    final issuer = widget.state.settings.browserClientCertificateIssuer.trim();
    final patterns = urls
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty && !line.startsWith('#'))
        .length;
    return '$patterns origin pattern${patterns == 1 ? '' : 's'}'
        '${issuer.isEmpty ? '' : ' · issuer CN $issuer'}. '
        'Apply writes the Chromium managed policy for Linux.';
  }

  Future<void> _editBrowserProxy() async {
    final proxy = TextEditingController(
      text: widget.state.settings.browserProxy,
    );
    final username = TextEditingController(
      text: widget.state.settings.browserProxyUsername,
    );
    final password = TextEditingController(
      text: widget.state.settings.browserProxyPassword,
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => HubDialog(
        title: 'Browser proxy',
        subtitle:
            'host:port or http://host:port. Leave empty to follow the Network '
            'permissions proxy. Proxy URLs with embedded credentials are '
            'rejected; use the fields below so the password goes to the '
            'credential vault.',
        children: [
          TextField(
            controller: proxy,
            autofocus: true,
            style: hubText(13).copyWith(fontFamily: 'monospace'),
            decoration: _fieldDecoration('127.0.0.1:8080'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: username,
            style: hubText(13),
            decoration: _fieldDecoration('Proxy username (optional)'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: password,
            obscureText: true,
            style: hubText(13),
            decoration: _fieldDecoration('Proxy password (optional)'),
          ),
        ],
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(false),
          ),
          HubPrimaryButton(
            label: 'Save',
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    final proxyValue = proxy.text;
    final userValue = username.text;
    final passValue = password.text;
    proxy.dispose();
    username.dispose();
    password.dispose();
    if (saved == true) {
      widget.state.setBrowserProxy(proxyValue);
      widget.state.setBrowserProxyCredentials(
        username: userValue,
        password: passValue,
      );
      if (mounted) setState(() {});
    }
  }

  Future<void> _editBrowserBasicAuth() async {
    final hosts = TextEditingController(
      text: widget.state.settings.browserBasicAuthHosts,
    );
    final username = TextEditingController(
      text: widget.state.settings.browserBasicAuthUsername,
    );
    final password = TextEditingController(
      text: widget.state.settings.browserBasicAuthPassword,
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => HubDialog(
        title: 'HTTP basic authentication',
        subtitle:
            'One host pattern per line or comma: example.com, *.example.com, '
            'example.com:8443. Credentials are only sent to matching 401 '
            'challenges; other hosts are cancelled. Password is stored in the '
            'credential vault.',
        children: [
          TextField(
            controller: hosts,
            maxLines: 3,
            style: hubText(12).copyWith(fontFamily: 'monospace'),
            decoration: _fieldDecoration('example.com\n*.internal.test'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: username,
            style: hubText(13),
            decoration: _fieldDecoration('Username'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: password,
            obscureText: true,
            style: hubText(13),
            decoration: _fieldDecoration('Password'),
          ),
        ],
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(false),
          ),
          HubPrimaryButton(
            label: 'Save',
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    final hostValue = hosts.text;
    final userValue = username.text;
    final passValue = password.text;
    hosts.dispose();
    username.dispose();
    password.dispose();
    if (saved == true) {
      widget.state.setBrowserBasicAuth(
        hosts: hostValue,
        username: userValue,
        password: passValue,
      );
      if (mounted) setState(() {});
    }
  }

  Future<void> _editBrowserClientCertificates() async {
    final urls = TextEditingController(
      text: widget.state.settings.browserClientCertificateUrls,
    );
    final issuer = TextEditingController(
      text: widget.state.settings.browserClientCertificateIssuer,
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => HubDialog(
        title: 'Client certificates',
        subtitle:
            'One http(s) origin pattern per line (https://example.com or '
            'https://[*.]example.com). Apply writes Chromium\'s '
            'AutoSelectCertificateForUrls managed policy so the installed '
            'client certificate is selected without a prompt. The certificate '
            'itself must already be in the OS/browser certificate store.',
        children: [
          TextField(
            controller: urls,
            autofocus: true,
            maxLines: 4,
            style: hubText(12).copyWith(fontFamily: 'monospace'),
            decoration: _fieldDecoration('https://internal.example.com'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: issuer,
            style: hubText(13),
            decoration: _fieldDecoration('Issuer CN filter (optional)'),
          ),
        ],
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(false),
          ),
          HubPrimaryButton(
            label: 'Save',
            onTap: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    final urlValue = urls.text;
    final issuerValue = issuer.text;
    urls.dispose();
    issuer.dispose();
    if (saved == true) {
      widget.state.setBrowserClientCertificateUrls(urlValue);
      widget.state.setBrowserClientCertificateIssuer(issuerValue);
      if (mounted) setState(() {});
    }
  }

  Future<void> _applyBrowserClientCertificatePolicy() async {
    final message = await widget.state.applyBrowserClientCertificatePolicy();
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
    setState(() {});
  }

  Future<void> _editBrowserPath() async {
    final controller = TextEditingController(
      text: widget.state.settings.browserExecutable,
    );
    final value = await showDialog<String>(
      context: context,
      builder: (context) => HubDialog(
        title: 'Chromium executable',
        subtitle: 'Leave empty to auto-detect a local Chromium build.',
        children: [
          TextField(
            controller: controller,
            autofocus: true,
            style: hubText(13),
            decoration: _fieldDecoration('/usr/bin/chromium'),
          ),
        ],
        actions: [
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(),
          ),
          HubPrimaryButton(
            label: 'Save',
            onTap: () => Navigator.of(context).pop(controller.text),
          ),
        ],
      ),
    );
    if (value != null) {
      widget.state.setBrowserExecutable(value.trim());
      setState(() {});
    }
  }
}

/// Add/edit form for a BYOM model. Returns the [ModelInfo] to register.
class _CustomModelDialog extends StatefulWidget {
  final ModelInfo? existing;

  /// Per-model credential already saved for [existing], shown prefilled so the
  /// edit dialog reflects the stored key.
  final String existingKey;

  const _CustomModelDialog({this.existing, this.existingKey = ''});

  @override
  State<_CustomModelDialog> createState() => _CustomModelDialogState();
}

class _CustomModelDialogState extends State<_CustomModelDialog> {
  late final TextEditingController _label = TextEditingController(
    text: widget.existing?.label ?? '',
  );
  late final TextEditingController _modelId = TextEditingController(
    text: widget.existing?.modelId ?? '',
  );
  late final TextEditingController _baseUrl = TextEditingController(
    text: widget.existing?.baseUrl ?? '',
  );
  late final TextEditingController _context = TextEditingController(
    text: (widget.existing?.contextTokens ?? 128000).toString(),
  );
  late final TextEditingController _apiKey = TextEditingController(
    text: widget.existingKey,
  );
  bool _obscureKey = true;
  late String _provider = widget.existing?.provider == 'gemini'
      ? 'gemini'
      : 'openai';
  String? _error;

  @override
  void dispose() {
    _label.dispose();
    _modelId.dispose();
    _baseUrl.dispose();
    _context.dispose();
    _apiKey.dispose();
    super.dispose();
  }

  Future<void> _pasteKey() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = (data?.text ?? '').trim();
    if (text.isEmpty) return;
    _apiKey.text = text;
    setState(() {});
  }

  void _save() {
    final label = _label.text.trim();
    final id = _modelId.text.trim();
    final base = _baseUrl.text.trim();
    final contextTokens = int.tryParse(_context.text.trim());
    if (label.isEmpty) {
      setState(() => _error = 'A model name is required.');
      return;
    }
    if (id.isEmpty) {
      setState(() => _error = 'A model id is required.');
      return;
    }
    if (contextTokens == null || contextTokens <= 0) {
      setState(() => _error = 'Enter a positive context size.');
      return;
    }
    if (_provider == 'openai' && base.isEmpty) {
      setState(() => _error = 'An OpenAI-compatible endpoint is required.');
      return;
    }
    Navigator.of(context).pop((
      ModelInfo(
        label: label,
        modelId: id,
        provider: _provider,
        group: 'Custom',
        contextTokens: contextTokens,
        maxTokensUntilCompaction: contextTokens,
        isCustom: true,
        baseUrl: _provider == 'openai' ? base : null,
      ),
      _apiKey.text.trim(),
    ));
  }

  InputDecoration _decoration(String hint) => InputDecoration(
    hintText: hint,
    hintStyle: hubText(12.5, color: HubColors.textFaint),
    filled: true,
    fillColor: HubColors.input,
    isDense: true,
    contentPadding: const EdgeInsets.all(11),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: HubColors.borderHi),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide(color: HubColors.accent),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return HubDialog(
      title: editing ? 'Edit custom model' : 'Add custom model',
      subtitle:
          'Point the agent at any OpenAI-compatible endpoint or Gemini '
          'model id. Leave the key empty to use the API Access default.',
      width: 560,
      children: [
        TextField(
          controller: _label,
          autofocus: true,
          style: hubText(13),
          decoration: _decoration('Display name, e.g. DeepSeek V4 Flash'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _modelId,
          style: hubText(13),
          decoration: _decoration(
            'Model id, e.g. deepseek/deepseek-v4.1-flash',
          ),
        ),
        const SizedBox(height: 10),
        HubSegmented<String>(
          options: const [
            ('openai', 'OpenAI-compatible'),
            ('gemini', 'Gemini'),
          ],
          value: _provider,
          onChanged: (value) => setState(() => _provider = value),
        ),
        const SizedBox(height: 10),
        if (_provider == 'openai') ...[
          TextField(
            controller: _baseUrl,
            style: hubText(13),
            decoration: _decoration('Base URL, e.g. https://api.openai.com/v1'),
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: _context,
          style: hubText(13),
          keyboardType: TextInputType.number,
          decoration: _decoration('Context window in tokens'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _apiKey,
          style: hubText(13),
          obscureText: _obscureKey,
          cursorColor: HubColors.text,
          decoration:
              _decoration(
                'API key for this model (optional; defaults to API Access)',
              ).copyWith(
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HubIconButton(
                      icon: _obscureKey
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      tooltip: _obscureKey ? 'Show key' : 'Hide key',
                      onTap: () => setState(() => _obscureKey = !_obscureKey),
                    ),
                    HubIconButton(
                      icon: Icons.content_paste,
                      tooltip: 'Paste from clipboard',
                      onTap: _pasteKey,
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: hubText(12.5, color: HubColors.red)),
        ],
      ],
      actions: [
        HubGhostButton(
          label: 'Cancel',
          onTap: () => Navigator.of(context).pop(),
        ),
        HubPrimaryButton(label: editing ? 'Save' : 'Add', onTap: _save),
      ],
    );
  }
}

/// A settings row holding a credential or URL. Saves on submit or when the
/// check button is pressed, and shows an indicator while the text is unsaved.
class _ApiField extends StatefulWidget {
  final String label;
  final String value;
  final String hint;
  final bool secret;
  final ValueChanged<String> onSave;

  const _ApiField({
    required this.label,
    required this.value,
    required this.hint,
    required this.onSave,
    this.secret = false,
  });

  @override
  State<_ApiField> createState() => _ApiFieldState();
}

class _ApiFieldState extends State<_ApiField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _dirty => _controller.text.trim() != widget.value;

  void _save() {
    widget.onSave(_controller.text.trim());
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(widget.label, style: hubText(13))),
              HubIconButton(
                icon: Icons.content_paste,
                tooltip: 'Paste from clipboard',
                onTap: () async {
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  final text = (data?.text ?? '').trim();
                  if (text.isEmpty) return;
                  _controller.text = text;
                  setState(() {});
                  _save();
                },
              ),
              if (_dirty) HubGhostButton(label: 'Save', onTap: _save),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _controller,
            obscureText: widget.secret,
            style: hubText(12.5),
            cursorColor: HubColors.text,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _save(),
            decoration: InputDecoration(
              hintText: widget.hint,
              hintStyle: hubText(12, color: HubColors.textFaint),
              filled: true,
              fillColor: HubColors.input,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 9,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: HubColors.borderHi),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: HubColors.accent),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Records a new key combination for one action.
///
/// The dialog owns validation so the user sees the conflict before saving; the
/// app state validates again, which keeps a malformed value out of settings.json
/// even if it arrives from another caller.
class _ShortcutRecorder extends StatefulWidget {
  final ShortcutAction action;
  final ShortcutMap map;
  final bool customized;

  const _ShortcutRecorder({
    required this.action,
    required this.map,
    required this.customized,
  });

  @override
  State<_ShortcutRecorder> createState() => _ShortcutRecorderState();
}

class _ShortcutRecorderState extends State<_ShortcutRecorder> {
  String _captured = '';
  String? _problem;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.handled;
    final key = event.logicalKey;
    if (ShortcutBinding.isModifier(key)) return KeyEventResult.handled;
    if (key == LogicalKeyboardKey.escape &&
        !HardwareKeyboard.instance.isControlPressed &&
        !HardwareKeyboard.instance.isAltPressed &&
        !HardwareKeyboard.instance.isMetaPressed) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    final keyboard = HardwareKeyboard.instance;
    final binding = ShortcutBinding(
      key,
      control: keyboard.isControlPressed,
      shift: keyboard.isShiftPressed,
      alt: keyboard.isAltPressed,
      meta: keyboard.isMetaPressed,
    );
    setState(() {
      _captured = binding.label;
      _problem = validateShortcut(widget.action.id, binding.label, widget.map);
    });
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final ready = _captured.isNotEmpty && _problem == null;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: HubDialog(
        title: 'Record shortcut',
        subtitle: widget.action.label,
        width: 420,
        children: [
          Text(
            'Press the combination you want. It is applied when you save.',
            style: hubText(12.5, color: HubColors.textDim),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            decoration: BoxDecoration(
              color: HubColors.input,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _problem == null
                    ? HubColors.border
                    : HubColors.red.withValues(alpha: 0.6),
              ),
            ),
            child: Column(
              children: [
                Text(
                  _captured.isEmpty ? 'Waiting for a key...' : _captured,
                  style: hubText(
                    15,
                    color: HubColors.textBody,
                    weight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Default: ${widget.action.defaultBinding}',
                  style: hubText(11.5, color: HubColors.textFaint),
                ),
              ],
            ),
          ),
          if (_problem != null) ...[
            const SizedBox(height: 10),
            Text(_problem!, style: hubText(12, color: HubColors.red)),
          ],
          const SizedBox(height: 12),
          Text(
            'Esc cancels. Ctrl/Alt/Cmd is required for letters, digits and '
            'punctuation so typing in a field is never intercepted.',
            style: hubText(11.5, color: HubColors.textFaint),
          ),
        ],
        actions: [
          if (widget.customized)
            HubGhostButton(
              label: 'Reset',
              onTap: () => Navigator.of(context).pop(''),
            ),
          HubGhostButton(
            label: 'Cancel',
            onTap: () => Navigator.of(context).pop(),
          ),
          HubPrimaryButton(
            label: 'Save',
            onTap: ready ? () => Navigator.of(context).pop(_captured) : null,
          ),
        ],
      ),
    );
  }
}

/// Header bar for a collapsible Models settings section.
class _ModelSectionBar extends StatefulWidget {
  final String title;
  final String summary;
  final IconData icon;
  final bool open;
  final VoidCallback onTap;

  const _ModelSectionBar({
    super.key,
    required this.title,
    required this.summary,
    required this.icon,
    required this.open,
    required this.onTap,
  });

  @override
  State<_ModelSectionBar> createState() => _ModelSectionBarState();
}

class _ModelSectionBarState extends State<_ModelSectionBar> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final motion = hubMotion(context, 150);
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
        child: Semantics(
          button: true,
          expanded: widget.open,
          label: widget.title,
          child: AnimatedContainer(
            duration: motion,
            curve: Curves.easeOut,
            color: _pressed
                ? HubColors.selected
                : (_hover ? HubColors.hover : Colors.transparent),
            padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: hubMotion(context, 180),
                  curve: Curves.easeOut,
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: widget.open
                        ? HubColors.accentSoft
                        : HubColors.cardHi,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: widget.open
                          ? HubColors.accent.withValues(alpha: 0.35)
                          : HubColors.border,
                    ),
                  ),
                  child: Icon(
                    widget.icon,
                    size: 15,
                    color: widget.open ? HubColors.accent : HubColors.textDim,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.title,
                        style: hubText(
                          13.5,
                          weight: FontWeight.w500,
                          color: HubColors.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: hubText(11.5, color: HubColors.textDim),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedRotation(
                  turns: widget.open ? 0.5 : 0,
                  duration: hubMotion(context, 170),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    Icons.expand_more,
                    size: 18,
                    color: _hover ? HubColors.textBody : HubColors.textDim,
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

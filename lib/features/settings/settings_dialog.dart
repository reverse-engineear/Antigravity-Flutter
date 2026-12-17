import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/state/app_state.dart';
import '../../core/services/flags.dart';
import '../../core/services/ssh.dart';
import '../../core/services/updates.dart';
import '../../core/services/workspace_fs.dart';
import '../../core/theme.dart';
import '../automation/automation_panels.dart';
import '../computer/computer_panel.dart';
import '../ssh/ssh_panel.dart';
import '../../core/ui/common.dart';

Future<void> showSettingsDialog(BuildContext context, AppState state) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (context) => SettingsDialog(state: state),
  );
}

class SettingsDialog extends StatefulWidget {
  final AppState state;

  const SettingsDialog({super.key, required this.state});

  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends State<SettingsDialog> {
  late final TextEditingController _workspace;
  late final TextEditingController _remoteHost;
  late final TextEditingController _remoteDistro;
  late final TextEditingController _remoteContainer;
  late WorkspaceKind _kind;
  List<String> _detected = const [];
  bool _detecting = false;
  late final TextEditingController _gemini;
  late final TextEditingController _openai;
  late final TextEditingController _baseUrl;
  late final TextEditingController _browserExe;
  late final TextEditingController _rules;
  late final TextEditingController _updateUrl;

  @override
  void initState() {
    super.initState();
    final settings = widget.state.settings;
    _workspace = TextEditingController(text: settings.workspacePath);
    _remoteHost = TextEditingController(text: settings.workspaceHost);
    _remoteDistro = TextEditingController(text: settings.workspaceDistro);
    _remoteContainer =
        TextEditingController(text: settings.workspaceContainer);
    _kind = WorkspaceKind.values.firstWhere(
      (kind) => kind.name == settings.workspaceKind,
      orElse: () => WorkspaceKind.local,
    );
    _gemini = TextEditingController(text: settings.geminiApiKey);
    _openai = TextEditingController(text: settings.openaiApiKey);
    _baseUrl = TextEditingController(text: settings.openaiBaseUrl);
    _browserExe = TextEditingController(text: settings.browserExecutable);
    _rules = TextEditingController(text: settings.globalRules);
    _updateUrl = TextEditingController(
      text: widget.state.updateManifestUrl,
    );
    if (_kind != WorkspaceKind.local) _detect();
  }

  /// Lists SSH hosts, WSL distributions or containers so the target can be
  /// picked instead of typed.
  Future<void> _detect() async {
    if (!mounted) return;
    setState(() {
      _detecting = true;
      _detected = const [];
    });
    List<String> found = const [];
    switch (_kind) {
      case WorkspaceKind.ssh:
        final manager = SshManager();
        await manager.load();
        found = manager.hosts.map((host) => host.alias).toList();
      case WorkspaceKind.wsl:
        found = await detectWslDistros();
      case WorkspaceKind.container:
        found = await detectContainers();
      case WorkspaceKind.local:
        found = const [];
    }
    if (!mounted) return;
    setState(() {
      _detecting = false;
      _detected = found;
    });
  }

  @override
  void dispose() {
    _workspace.dispose();
    _remoteHost.dispose();
    _remoteDistro.dispose();
    _remoteContainer.dispose();
    _gemini.dispose();
    _openai.dispose();
    _baseUrl.dispose();
    _browserExe.dispose();
    _rules.dispose();
    _updateUrl.dispose();
    super.dispose();
  }

  void _apply() {
    _applyValues();
    Navigator.of(context).pop();
  }

  /// Writes every field to the app without closing the dialog, so "Test
  /// connection" can use the values that were just typed.
  void _applyValues() {
    widget.state.updateWorkspaceTarget(
      kind: _kind,
      path: _workspace.text,
      host: _remoteHost.text,
      distro: _remoteDistro.text,
      container: _remoteContainer.text,
    );
    widget.state.updateApiKeys(
      gemini: _gemini.text.trim(),
      openai: _openai.text.trim(),
      baseUrl: _baseUrl.text.trim().isEmpty
          ? 'https://api.openai.com/v1'
          : _baseUrl.text.trim(),
    );
    widget.state.setBrowserExecutable(_browserExe.text);
    widget.state.setGlobalRules(_rules.text.trim());
    widget.state
      ..updateManifestUrl = _updateUrl.text.trim()
      ..refreshHubCredentials();
  }

  Future<void> _checkUpdates(AppState state) async {
    final url = _updateUrl.text.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Set an update manifest URL first.')),
      );
      return;
    }
    try {
      final info = await UpdateService().check(url, kAppVersion);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            info == null
                ? 'Antigravity $kAppVersion is up to date.'
                : 'Update available: ${info.version}${info.notes.isEmpty ? '' : ' · ${info.notes}'}',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Update check failed: $error')),
      );
    }
  }

  ({String status, String? error, int toolCount})? _liveFor(String name) {
    for (final server in widget.state.mcp.servers) {
      if (server.config.name == name) {
        return (
          status: server.status,
          error: server.error,
          toolCount: server.tools.length,
        );
      }
    }
    return null;
  }

  Future<void> _editServer([McpServerConfig? existing]) async {
    final result = await showDialog<McpServerConfig>(
      context: context,
      barrierColor: Colors.black54,
      builder: (context) => McpServerDialog(initial: existing),
    );
    if (result != null) widget.state.addOrUpdateMcpServer(result);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.state,
      builder: (context, _) {
        final state = widget.state;
        final servers = state.settings.mcpServers;
        return Dialog(
          backgroundColor: AgColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: AgColors.border),
          ),
          child: SizedBox(
            width: 600,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 8, 12),
                  child: Row(
                    children: [
                      const Text(
                        'Settings',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      IconSquareButton(
                        icon: Icons.close,
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, thickness: 1, color: AgColors.border),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Card(
                          title: 'Workspace',
                          subtitle:
                              'Tools resolve relative paths against this directory.',
                          child: TextField(
                            controller: _workspace,
                            style: const TextStyle(fontSize: 12.5),
                            decoration: const InputDecoration(
                              hintText: '/path/to/your/project',
                            ),
                          ),
                        ),
                        _Card(
                          title: 'Remote workspace',
                          subtitle:
                              'Run the agent, editor and terminal against a checkout on an SSH host, a WSL distribution or a running container. File tools, search and the tree use the far side; git and the browser stay local.',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              DropdownButtonFormField<WorkspaceKind>(
                                value: _kind,
                                dropdownColor: AgColors.surface,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AgColors.text,
                                ),
                                decoration: const InputDecoration(
                                  labelText: 'Connection',
                                  isDense: true,
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: WorkspaceKind.local,
                                    child: Text('Local folder'),
                                  ),
                                  DropdownMenuItem(
                                    value: WorkspaceKind.ssh,
                                    child: Text('SSH host'),
                                  ),
                                  DropdownMenuItem(
                                    value: WorkspaceKind.wsl,
                                    child: Text('WSL distribution'),
                                  ),
                                  DropdownMenuItem(
                                    value: WorkspaceKind.container,
                                    child: Text('Docker container'),
                                  ),
                                ],
                                onChanged: (kind) {
                                  if (kind == null) return;
                                  setState(() => _kind = kind);
                                  _detect();
                                },
                              ),
                              if (_kind == WorkspaceKind.ssh) ...[
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _remoteHost,
                                  style: const TextStyle(fontSize: 12.5),
                                  decoration: const InputDecoration(
                                    hintText: 'Host alias from ~/.ssh/config',
                                  ),
                                ),
                              ],
                              if (_kind == WorkspaceKind.wsl) ...[
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _remoteDistro,
                                  style: const TextStyle(fontSize: 12.5),
                                  decoration: const InputDecoration(
                                    hintText: 'Distribution (blank = default)',
                                  ),
                                ),
                              ],
                              if (_kind == WorkspaceKind.container) ...[
                                const SizedBox(height: 8),
                                TextField(
                                  controller: _remoteContainer,
                                  style: const TextStyle(fontSize: 12.5),
                                  decoration: const InputDecoration(
                                    hintText: 'Container name or id',
                                  ),
                                ),
                              ],
                              if (_detecting)
                                const Padding(
                                  padding: EdgeInsets.only(top: 8),
                                  child: LinearProgressIndicator(minHeight: 2),
                                )
                              else if (_detected.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      for (final name in _detected)
                                        ActionChip(
                                          label: Text(
                                            name,
                                            style:
                                                const TextStyle(fontSize: 11),
                                          ),
                                          visualDensity:
                                              VisualDensity.compact,
                                          onPressed: () => setState(() {
                                            switch (_kind) {
                                              case WorkspaceKind.ssh:
                                                _remoteHost.text = name;
                                              case WorkspaceKind.wsl:
                                                _remoteDistro.text = name;
                                              case WorkspaceKind.container:
                                                _remoteContainer.text =
                                                    name.split('\t').first;
                                              case WorkspaceKind.local:
                                                break;
                                            }
                                          }),
                                        ),
                                    ],
                                  ),
                                ),
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  // Apply first so the test uses the typed
                                  // values rather than the saved ones.
                                  _applyValues();
                                  final message =
                                      await widget.state.testWorkspaceTarget();
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(message)),
                                  );
                                },
                                icon: const Icon(Icons.cable, size: 14),
                                label: const Text(
                                  'Test connection',
                                  style: TextStyle(fontSize: 11.5),
                                ),
                              ),
                            ],
                          ),
                        ),
                        _Card(
                          title: 'Gemini API key',
                          subtitle:
                              'Used for Gemini models and custom BYOM models. Get one at aistudio.google.com.',
                          child: TextField(
                            controller: _gemini,
                            obscureText: true,
                            style: const TextStyle(fontSize: 12.5),
                            decoration:
                                const InputDecoration(hintText: 'AIza…'),
                          ),
                        ),
                        _Card(
                          title: 'OpenAI-compatible provider',
                          subtitle:
                              'Base URL for GPT-4o or any OpenAI-compatible server (Ollama, LM Studio, vLLM).',
                          child: Column(
                            children: [
                              TextField(
                                controller: _baseUrl,
                                style: const TextStyle(fontSize: 12.5),
                                decoration: const InputDecoration(
                                  hintText: 'https://api.openai.com/v1',
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _openai,
                                obscureText: true,
                                style: const TextStyle(fontSize: 12.5),
                                decoration: const InputDecoration(
                                  hintText: 'sk-…',
                                ),
                              ),
                            ],
                          ),
                        ),
                        _Card(
                          title: 'Agent permissions',
                          subtitle:
                              'When off, every tool call pauses for Allow/Deny in the chat. This includes MCP tools and subagent spawns.',
                          child: Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Auto-approve tool calls',
                                  style: TextStyle(fontSize: 12.5),
                                ),
                              ),
                              Switch(
                                value: state.settings.autoApproveTools,
                                activeTrackColor: AgColors.accent,
                                onChanged: state.setAutoApprove,
                              ),
                            ],
                          ),
                        ),
                        _Card(
                          title: 'Subagents and checkpoints',
                          subtitle:
                              'Subagents get their own context window and run in parallel. Checkpoints snapshot files before edits and shell commands so a turn can be rewound.',
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Maximum subagent depth',
                                      style: TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                  DropdownButton<int>(
                                    value: state.settings.maxSubagentDepth,
                                    dropdownColor: AgColors.surfaceHi,
                                    underline: const SizedBox.shrink(),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AgColors.text,
                                    ),
                                    items: const [
                                      DropdownMenuItem(
                                        value: 0,
                                        child: Text('Off'),
                                      ),
                                      DropdownMenuItem(
                                        value: 1,
                                        child: Text('1 level'),
                                      ),
                                      DropdownMenuItem(
                                        value: 2,
                                        child: Text('2 levels'),
                                      ),
                                      DropdownMenuItem(
                                        value: 3,
                                        child: Text('3 levels'),
                                      ),
                                    ],
                                    onChanged: (value) {
                                      if (value != null) {
                                        state.setSubagentDepth(value);
                                      }
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Enable checkpoints',
                                      style: TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                  Switch(
                                    value: state.settings.checkpointsEnabled,
                                    activeTrackColor: AgColors.accent,
                                    onChanged: state.setCheckpointsEnabled,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        _Card(
                          title: 'Browser subagent',
                          subtitle:
                              'Browser subagents drive a real headless Chromium over the DevTools protocol: navigate, read the DOM, click, type and screenshot. Chrome or Chromium must be installed.',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Enable browser subagent',
                                      style: TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                  Switch(
                                    value: state.settings.browserEnabled,
                                    activeTrackColor: AgColors.accent,
                                    onChanged: state.setBrowserEnabled,
                                  ),
                                ],
                              ),
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Headless (no visible window)',
                                      style: TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                  Switch(
                                    value: state.settings.browserHeadless,
                                    activeTrackColor: AgColors.accent,
                                    onChanged: state.setBrowserHeadless,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              const _FieldLabel(
                                'Chrome executable (optional)',
                              ),
                              TextField(
                                controller: _browserExe,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontFamily: 'monospace',
                                ),
                                decoration: const InputDecoration(
                                  hintText:
                                      'Auto-detect (google-chrome, chromium, Chrome.app)',
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: switch (state.browserStatus) {
                                        'running' => AgColors.green,
                                        'starting' => AgColors.amber,
                                        'error' => AgColors.red,
                                        _ => AgColors.textFaint,
                                      },
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      state.browserError ??
                                          'Browser ${state.browserStatus}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: AgColors.textFaint,
                                      ),
                                    ),
                                  ),
                                  if (state.browserActive)
                                    TextButton(
                                      onPressed: state.closeBrowser,
                                      style: TextButton.styleFrom(
                                        foregroundColor: AgColors.textDim,
                                        visualDensity: VisualDensity.compact,
                                        padding: EdgeInsets.zero,
                                      ),
                                      child: const Text(
                                        'Stop browser',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        _Card(
                          title: 'Keyboard shortcuts',
                          subtitle:
                              'Composer and workspace shortcuts. On macOS, Cmd works wherever Ctrl is listed.',
                          child: Column(
                            children: [
                              const _ShortcutRow(
                                  'Ctrl/Cmd+K', 'Command palette'),
                              const _ShortcutRow(
                                  'Ctrl/Cmd+J', 'Toggle terminal'),
                              const _ShortcutRow(
                                  'Ctrl/Cmd+S', 'Save the active editor tab'),
                              const _ShortcutRow('Enter', 'Send the message'),
                              const _ShortcutRow(
                                  'Shift+Enter', 'New line in the composer'),
                              const _ShortcutRow(
                                  '@', 'Mention a workspace file'),
                              _ShortcutRow(
                                  '/', 'Composer command (/help lists them)'),
                            ],
                          ),
                        ),
                        _Card(
                          title: 'Rules & completion',
                          subtitle:
                              'Global rules are injected into every turn and override defaults. Workspace AGENTS.md and .antigravity/rules.md are added automatically and listed in the Agent panel.',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const _FieldLabel('Global rules'),
                              TextField(
                                controller: _rules,
                                minLines: 3,
                                maxLines: 8,
                                style: const TextStyle(
                                  fontSize: 12,
                                  height: 1.5,
                                ),
                                decoration: const InputDecoration(
                                  hintText:
                                      'Always run the formatter. Prefer small diffs. '
                                      'Never edit generated files.',
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Inline code completion',
                                      style: TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                  Switch(
                                    value: state.settings.completionEnabled,
                                    activeTrackColor: AgColors.accent,
                                    onChanged: state.setCompletionEnabled,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        _Card(
                          title: 'Language servers',
                          subtitle:
                              'The editor starts a language server per file type: diagnostics, completion, hover, definition, references, symbols and formatting. Built-in servers are started lazily; a missing binary only disables that language. Add your own in .antigravity/lsp.json.',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Format on save',
                                      style: TextStyle(fontSize: 12.5),
                                    ),
                                  ),
                                  Switch(
                                    value: state.settings.formatOnSave,
                                    activeTrackColor: AgColors.accent,
                                    onChanged: state.setFormatOnSave,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final config in state.lsp.configs
                                      .where((config) => config.isValid))
                                    _ServerChip(
                                      name: config.name,
                                      running: state.lsp.runningServers
                                          .contains(config.name),
                                      failure:
                                          state.lsp.failureFor(config.name),
                                      blocked:
                                          state.lsp.isBlocked(config.name),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: state.restartLsp,
                                    icon: const Icon(Icons.refresh, size: 14),
                                    label: const Text(
                                      'Restart servers',
                                      style: TextStyle(fontSize: 11.5),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      state.lsp.errorCount + state.lsp.warningCount == 0
                                          ? 'No problems reported by open files.'
                                          : '${state.lsp.errorCount} errors, '
                                              '${state.lsp.warningCount} warnings '
                                              'across open files.',
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        color: AgColors.textFaint,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        _Card(
                          title: 'MCP servers',
                          subtitle:
                              'Connect Model Context Protocol servers over stdio or streamable HTTP. Their tools become mcp__server__tool and follow the same approval gate.',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final server in servers)
                                _McpServerRow(
                                  config: server,
                                  live: _liveFor(server.name),
                                  signedIn: state.mcpSignedIn(server.name),
                                  onSignIn: () async {
                                    final message = await state
                                        .authorizeMcp(server.name);
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context)
                                        .showSnackBar(SnackBar(
                                      content: Text(message),
                                    ));
                                  },
                                  onSignOut: () async {
                                    await state.signOutMcp(server.name);
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context)
                                        .showSnackBar(SnackBar(
                                      content: Text(
                                        'Signed out of ${server.name}.',
                                      ),
                                    ));
                                  },
                                  onEdit: () => _editServer(server.copy()),
                                  onDelete: () =>
                                      state.removeMcpServer(server.name),
                                ),
                              if (servers.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.only(bottom: 8),
                                  child: Text(
                                    'No servers configured.',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: AgColors.textFaint,
                                    ),
                                  ),
                                ),
                              Row(
                                children: [
                                  TextButton.icon(
                                    onPressed: () => _editServer(),
                                    style: TextButton.styleFrom(
                                      foregroundColor: AgColors.accent,
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                    ),
                                    icon: const Icon(Icons.add, size: 15),
                                    label: const Text(
                                      'Add server',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  const Spacer(),
                                  TextButton(
                                    onPressed: state.refreshMcp,
                                    style: TextButton.styleFrom(
                                      foregroundColor: AgColors.textDim,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    child: const Text(
                                      'Reconnect all',
                                      style: TextStyle(fontSize: 11.5),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        _Card(
                          title: 'Automation & integrations',
                          subtitle:
                              'Schedules, memory, permissions, background messages and remote access. '
                              'Feature flags mirror the shipped client and can be overridden here.',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  TextButton.icon(
                                    onPressed: () =>
                                        showAutomationCenter(context, state),
                                    style: TextButton.styleFrom(
                                      foregroundColor: AgColors.accent,
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                    ),
                                    icon: const Icon(Icons.inbox_outlined,
                                        size: 15),
                                    label: const Text('Automation center',
                                        style: TextStyle(fontSize: 12)),
                                  ),
                                  TextButton.icon(
                                    onPressed: () =>
                                        showBattleDialog(context, state),
                                    style: TextButton.styleFrom(
                                      foregroundColor: AgColors.textDim,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    icon: const Icon(Icons.compare_arrows,
                                        size: 15),
                                    label: const Text('Model battle',
                                        style: TextStyle(fontSize: 12)),
                                  ),
                                  TextButton.icon(
                                    onPressed: () =>
                                        showComputerPanel(context, state),
                                    style: TextButton.styleFrom(
                                      foregroundColor: AgColors.textDim,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    icon: const Icon(Icons.desktop_windows_outlined,
                                        size: 15),
                                    label: const Text('Computer use',
                                        style: TextStyle(fontSize: 12)),
                                  ),
                                  TextButton.icon(
                                    onPressed: () =>
                                        showSshPanel(context, state),
                                    style: TextButton.styleFrom(
                                      foregroundColor: AgColors.textDim,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    icon: const Icon(Icons.dns_outlined,
                                        size: 15),
                                    label: const Text('Remote (SSH)',
                                        style: TextStyle(fontSize: 12)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 14,
                                runSpacing: 2,
                                children: [
                                  for (final flag in FeatureFlags.defaults.keys)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Switch(
                                          value: state.hub.flags.isEnabled(flag),
                                          activeTrackColor: AgColors.accent,
                                          onChanged: (value) {
                                            state.hub.flags.set(flag, value);
                                            state.automationChanged();
                                          },
                                        ),
                                        Text(
                                          flag,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AgColors.textDim,
                                          ),
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _updateUrl,
                                      style: const TextStyle(fontSize: 12),
                                      decoration: const InputDecoration(
                                        isDense: true,
                                        labelText: 'Update manifest URL',
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  TextButton(
                                    onPressed: () => _checkUpdates(state),
                                    style: TextButton.styleFrom(
                                      foregroundColor: AgColors.accent,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    child: const Text(
                                      'Check updates',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () async {
                                      final sent = await state.hub.notifier
                                          .send(
                                        'Antigravity',
                                        'Desktop notifications are working.',
                                      );
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(content: Text(sent)),
                                      );
                                    },
                                    style: TextButton.styleFrom(
                                      foregroundColor: AgColors.textDim,
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    child: const Text(
                                      'Test notification',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Antigravity Flutter clone · v$kAppVersion · models, permissions, MCP, subagents, artifacts, git and workspace tools modeled on the Antigravity app.',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: AgColors.textFaint.withValues(alpha: 0.9),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1, thickness: 1, color: AgColors.border),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                  child: Row(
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
                        onPressed: _apply,
                        style: FilledButton.styleFrom(
                          backgroundColor: AgColors.accent,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 9,
                          ),
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _McpServerRow extends StatelessWidget {
  final McpServerConfig config;
  final ({String status, String? error, int toolCount})? live;
  final bool signedIn;
  final Future<void> Function() onSignIn;
  final Future<void> Function() onSignOut;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _McpServerRow({
    required this.config,
    required this.live,
    this.signedIn = false,
    required this.onSignIn,
    required this.onSignOut,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final status = live?.status ?? (config.enabled ? 'connecting' : 'disabled');
    final color = switch (status) {
      'ready' => AgColors.green,
      'connecting' => AgColors.amber,
      'error' || 'invalid' => AgColors.red,
      _ => AgColors.textFaint,
    };
    final detail = switch (status) {
      'ready' => '${live?.toolCount ?? 0} tools · ${config.transport}',
      'error' || 'invalid' => live?.error ?? 'connection failed',
      'disabled' => 'disabled',
      'connecting' => 'connecting…',
      _ => config.transport,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
      decoration: BoxDecoration(
        color: AgColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AgColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  config.name,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AgColors.textFaint,
                  ),
                ),
              ],
            ),
          ),
          if (config.isHttp)
            IconButton(
              tooltip: signedIn
                  ? 'Signed in — press to sign out'
                  : 'Sign in with OAuth',
              onPressed: () => signedIn ? onSignOut() : onSignIn(),
              visualDensity: VisualDensity.compact,
              iconSize: 14,
              color: signedIn ? AgColors.green : AgColors.textDim,
              icon: Icon(signedIn ? Icons.key : Icons.key_outlined),
            ),
          IconButton(
            tooltip: 'Edit',
            onPressed: onEdit,
            visualDensity: VisualDensity.compact,
            iconSize: 14,
            color: AgColors.textDim,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: 'Remove',
            onPressed: onDelete,
            visualDensity: VisualDensity.compact,
            iconSize: 14,
            color: AgColors.textDim,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
    );
  }
}

class McpServerDialog extends StatefulWidget {
  final McpServerConfig? initial;

  const McpServerDialog({super.key, this.initial});

  @override
  State<McpServerDialog> createState() => _McpServerDialogState();
}

class _McpServerDialogState extends State<McpServerDialog> {
  late final TextEditingController _name;
  late final TextEditingController _command;
  late final TextEditingController _args;
  late final TextEditingController _env;
  late final TextEditingController _url;
  late final TextEditingController _headers;
  late final TextEditingController _timeout;
  late String _transport;
  late bool _enabled;

  @override
  void initState() {
    super.initState();
    final config = widget.initial ??
        McpServerConfig(name: '', command: '', transport: 'stdio');
    _name = TextEditingController(text: config.name);
    _command = TextEditingController(text: config.command);
    _args = TextEditingController(text: config.args.join('\n'));
    _env = TextEditingController(
      text: config.env.entries.map((e) => '${e.key}=${e.value}').join('\n'),
    );
    _url = TextEditingController(text: config.url);
    _headers = TextEditingController(
      text:
          config.headers.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
    );
    _timeout = TextEditingController(text: '${config.timeoutMs}');
    _transport = config.transport;
    _enabled = config.enabled;
  }

  @override
  void dispose() {
    _name.dispose();
    _command.dispose();
    _args.dispose();
    _env.dispose();
    _url.dispose();
    _headers.dispose();
    _timeout.dispose();
    super.dispose();
  }

  Map<String, String> _parsePairs(String text, {bool colon = false}) {
    final result = <String, String>{};
    for (final line in text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final index = colon ? trimmed.indexOf(':') : trimmed.indexOf('=');
      if (index <= 0) continue;
      result[trimmed.substring(0, index).trim()] =
          trimmed.substring(index + 1).trim();
    }
    return result;
  }

  void _save() {
    final config = McpServerConfig(
      name: _name.text.trim(),
      transport: _transport,
      command: _command.text.trim(),
      args: _args.text
          .split('\n')
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList(),
      env: _parsePairs(_env.text),
      url: _url.text.trim(),
      headers: _parsePairs(_headers.text, colon: true),
      enabled: _enabled,
      timeoutMs: int.tryParse(_timeout.text.trim()) ?? 30000,
    );
    Navigator.of(context).pop(config);
  }

  @override
  Widget build(BuildContext context) {
    final isHttp = _transport == 'http';
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AgColors.border),
      ),
      child: SizedBox(
        width: 540,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 8, 12),
              child: Row(
                children: [
                  Text(
                    widget.initial == null
                        ? 'Add MCP server'
                        : 'Edit MCP server',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 1, color: AgColors.border),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _FieldLabel('Name'),
                    TextField(
                      controller: _name,
                      style: const TextStyle(fontSize: 12.5),
                      decoration: const InputDecoration(
                        hintText: 'filesystem',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const _FieldLabel('Transport'),
                        const Spacer(),
                        DropdownButton<String>(
                          value: _transport,
                          dropdownColor: AgColors.surfaceHi,
                          underline: const SizedBox.shrink(),
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AgColors.text,
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'stdio',
                              child: Text('stdio (local process)'),
                            ),
                            DropdownMenuItem(
                              value: 'http',
                              child: Text('streamable HTTP'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _transport = value);
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (!isHttp) ...[
                      const _FieldLabel('Command'),
                      TextField(
                        controller: _command,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontFamily: 'monospace',
                        ),
                        decoration: const InputDecoration(
                          hintText: 'npx',
                        ),
                      ),
                      const SizedBox(height: 10),
                      const _FieldLabel('Arguments (one per line)'),
                      TextField(
                        controller: _args,
                        minLines: 2,
                        maxLines: 5,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontFamily: 'monospace',
                        ),
                        decoration: const InputDecoration(
                          hintText:
                              '-y\n@modelcontextprotocol/server-filesystem\n/path',
                        ),
                      ),
                      const SizedBox(height: 10),
                      const _FieldLabel('Environment (KEY=VALUE per line)'),
                      TextField(
                        controller: _env,
                        minLines: 1,
                        maxLines: 4,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontFamily: 'monospace',
                        ),
                        decoration: const InputDecoration(
                          hintText: 'GITHUB_TOKEN=…',
                        ),
                      ),
                    ] else ...[
                      const _FieldLabel('Server URL'),
                      TextField(
                        controller: _url,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontFamily: 'monospace',
                        ),
                        decoration: const InputDecoration(
                          hintText: 'https://example.com/mcp',
                        ),
                      ),
                      const SizedBox(height: 10),
                      const _FieldLabel('Headers (Name: value per line)'),
                      TextField(
                        controller: _headers,
                        minLines: 1,
                        maxLines: 4,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontFamily: 'monospace',
                        ),
                        decoration: const InputDecoration(
                          hintText: 'Authorization: Bearer …',
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const _FieldLabel('Request timeout (ms)'),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 100,
                          child: TextField(
                            controller: _timeout,
                            style: const TextStyle(fontSize: 12.5),
                            decoration:
                                const InputDecoration(hintText: '30000'),
                          ),
                        ),
                        const Spacer(),
                        const Text(
                          'Enabled',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        const SizedBox(width: 6),
                        Switch(
                          value: _enabled,
                          activeTrackColor: AgColors.accent,
                          onChanged: (value) =>
                              setState(() => _enabled = value),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const Divider(height: 1, thickness: 1, color: AgColors.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
              child: Row(
                children: [
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AgColors.textDim,
                      visualDensity: VisualDensity.compact,
                    ),
                    child:
                        const Text('Cancel', style: TextStyle(fontSize: 12.5)),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: _save,
                    style: FilledButton.styleFrom(
                      backgroundColor: AgColors.accent,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 9,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: const Text('Save server'),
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

class _FieldLabel extends StatelessWidget {
  final String text;

  const _FieldLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Text(
          text,
          style: const TextStyle(
            fontSize: 11,
            color: AgColors.textDim,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
}

class _Card extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget child;

  const _Card({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AgColors.canvas,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AgColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: const TextStyle(
              fontSize: 11,
              color: AgColors.textFaint,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _ShortcutRow extends StatelessWidget {
  final String keys;
  final String action;

  const _ShortcutRow(this.keys, this.action);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 150,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: AgColors.surface,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: AgColors.border),
              ),
              child: Text(
                keys,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10.5,
                  color: AgColors.textDim,
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              action,
              style: const TextStyle(fontSize: 11.5, color: AgColors.textDim),
            ),
          ),
        ],
      ),
    );
  }
}

/// One configured language server with its live state.
class _ServerChip extends StatelessWidget {
  final String name;
  final bool running;
  final String? failure;
  final bool blocked;

  const _ServerChip({
    required this.name,
    required this.running,
    required this.failure,
    this.blocked = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = running
        ? AgColors.green
        : failure == null
            ? AgColors.textFaint
            : AgColors.amber;
    final label = running
        ? 'running'
        : failure == null
            ? 'idle'
            : blocked
                ? 'crashed'
                : 'unavailable';
    final hint = lspInstallHint(name);
    return Tooltip(
      message: [
        failure ?? 'Starts the first time a matching file is opened.',
        hint,
      ].join('\n\n'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: AgColors.canvas,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AgColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 6, color: color),
            const SizedBox(width: 5),
            Text(
              name,
              style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(fontSize: 9.5, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/state/app_state.dart';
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

  @override
  State<HubSettingsModal> createState() => _HubSettingsModalState();
}

class _HubSettingsModalState extends State<HubSettingsModal> {
  static const _tabs = [
    'General',
    'Appearance',
    'Shortcuts',
    'Models',
    'Plugins',
    'Browser',
    'Give Feedback',
  ];

  late int _tab = widget.initialTab.clamp(0, 6);

  // Appearance state, mirroring the shipped controls.
  String _steps = 'Default';
  String _theme = 'Dark';
  String _contrast = 'Default';
  String _font = 'Google Sans';
  String _fontSize = '14px';
  String _preset = 'Default Dark';
  String _queued = 'Queue';
  String _sendKey = 'Enter';
  String _presetSecurity = 'Custom';
  String _outsidePolicy = 'Always Ask';
  String _terminalAuto = 'Inherit Global';
  String _jsPolicy = 'Disabled';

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
          child: Container(
            width: 1020,
            height: 720,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: const Color(0xFF0C0C0E),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF2A2A2E)),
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
            child: Text('Settings',
                style: hubText(12.5, color: HubColors.textDim)),
          ),
          for (var i = 0; i < _tabs.length; i++)
            if (_tabs[i] != 'Give Feedback')
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                child: HubRow(
                  label: _tabs[i],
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
              onTap: () => setState(() => _tab = 6),
            ),
          ),
          const SizedBox(height: 8),
          const Divider(height: 1, thickness: 1, color: Color(0xFF232326)),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Color(0xFF2C2C31),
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
                      Text(user.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: hubText(13.5)),
                      Text(user.email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: hubText(12, color: HubColors.textDim)),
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
            padding: const EdgeInsets.fromLTRB(100, 30, 100, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: _tabContent(),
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

  List<Widget> _tabContent() {
    switch (_tab) {
      case 0:
        return _general();
      case 1:
        return _appearance();
      case 2:
        return _shortcuts();
      case 3:
        return _models();
      case 4:
        return _plugins();
      case 5:
        return _browser();
      default:
        return _feedbackTab();
    }
  }

  Widget _title(String title, String subtitle) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: hubText(20, weight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(subtitle, style: hubText(13, color: HubColors.textDim)),
          const SizedBox(height: 24),
        ],
      );

  Widget _section(String label) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(label, style: hubText(13.5, weight: FontWeight.w500)),
      );

  Widget _segmentedRow({
    required String label,
    String? description,
    required List<(String, String)> options,
    required String value,
    required ValueChanged<String> onChanged,
  }) =>
      HubSettingRow(
        label: label,
        description: description,
        trailing: HubSegmented<String>(
          options: options,
          value: value,
          onChanged: onChanged,
        ),
      );

  List<Widget> _general() => [
        _title('General',
            'Configure agent execution, queued message delivery, and permissions.'),
        _section('Global Permissions'),
        HubCard(children: [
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
            description:
                'Modify permissions for file, terminal, and MCP tools.',
            trailing: _openChip(() {
              widget.state.setAutoApprove(!widget.state.settings.autoApproveTools);
              setState(() {});
            }),
          ),
        ]),
        _section('Network Permissions'),
        HubCard(children: [
          HubSettingRow(
            label: 'Network access rules',
            description: 'Configure allowed and denied URLs for reading.',
            trailing: _openChip(() => _info('Network access rules',
                'Allowed and denied URL rules are enforced by the tool policy.')),
          ),
        ]),
        _section('Terminal & Tooling Permissions'),
        HubCard(children: [
          HubSettingRow(
            label: 'Commands outside sandbox',
            description: 'Configure allowed commands outside the sandbox.',
            trailing: _openChip(() => _info('Commands outside sandbox',
                'Commands run in the workspace sandbox unless allowlisted.')),
          ),
        ]),
        _section('Input Box'),
        HubCard(children: [
          _segmentedRow(
            label: 'Queued messages',
            description: 'Configure when follow-up messages are sent.',
            options: const [('Queue', 'Queue'), ('Send Immediately', 'Send Immediately')],
            value: _queued,
            onChanged: (v) => setState(() => _queued = v),
          ),
          _divider(),
          _segmentedRow(
            label: 'Keyboard shortcuts',
            description:
                'Choose which key sends a message in the chat composer.',
            options: const [('Enter', 'Enter'), ('Ctrl+Enter', 'Ctrl+Enter')],
            value: _sendKey,
            onChanged: (v) => setState(() => _sendKey = v),
          ),
          _divider(),
          HubSettingRow(
            label: 'Voice mode',
            description: 'Microphone',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const HubValueChip(label: 'System default', chevron: false),
                const SizedBox(width: 8),
                HubGhostButton(
                  label: 'Test',
                  onTap: () => _info(
                      'Voice mode', 'No microphone capture backend is enabled.'),
                ),
              ],
            ),
          ),
        ]),
      ];

  List<Widget> _appearance() => [
        _title('Appearance',
            "Configure the agent's visual theme and display preferences."),
        _section('Chat'),
        HubCard(children: [
          _segmentedRow(
            label: 'Conversation steps',
            description: 'Choose how much detail is shown during a conversation.',
            options: const [('Default', 'Default'), ('Verbose', 'Verbose')],
            value: _steps,
            onChanged: (v) => setState(() => _steps = v),
          ),
        ]),
        _section('Appearance'),
        HubCard(children: [
          HubSettingRow(
            label: 'Theme',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (value, icon) in const [
                  ('System', Icons.brightness_auto_outlined),
                  ('Light', Icons.light_mode_outlined),
                  ('Dark', Icons.dark_mode_outlined),
                ])
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: GestureDetector(
                      onTap: () => setState(() => _theme = value),
                      child: Container(
                        width: 30,
                        height: 26,
                        decoration: BoxDecoration(
                          color: _theme == value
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
            options: const [('Default', 'Default'), ('Strong', 'Strong')],
            value: _contrast,
            onChanged: (v) => setState(() => _contrast = v),
          ),
          _divider(),
          _dropdownRow(
            'Font',
            null,
            _font,
            const ['Google Sans', 'Roboto', 'Inter', 'System'],
            (v) => setState(() => _font = v),
          ),
          _divider(),
          _dropdownRow(
            'Font size',
            null,
            _fontSize,
            const ['12px', '13px', '14px', '15px', '16px'],
            (v) => setState(() => _fontSize = v),
          ),
        ]),
        _section('Dark Theme'),
        HubCard(children: [
          _dropdownRow(
            'Preset',
            null,
            _preset,
            const ['Default Dark', 'Dimmed', 'High Contrast'],
            (v) => setState(() => _preset = v),
          ),
          _divider(),
          _swatchRow('Background', '#070708', const Color(0xFF070708)),
          _divider(),
          _swatchRow('Foreground', '#FFFFFF', Colors.white),
          _divider(),
          _swatchRow('Accent', '#2F71E3', HubColors.accent),
          _divider(),
          HubSettingRow(
            label: 'Code Preview',
            trailing: const Icon(Icons.chevron_right,
                size: 16, color: HubColors.textDim),
            onTap: () => _info('Code Preview',
                'Inline code previews use the accent and mono font above.'),
          ),
        ]),
      ];

  List<Widget> _shortcuts() {
    const groups = {
      'Navigation': [
        ('Open Conversation Picker', 'Ctrl+K'),
        ('Open File Search', 'Ctrl+P'),
        ('Open Command Palette', 'Ctrl+Shift+P'),
        ('New Conversation', 'Ctrl+Shift+O'),
        ('Select Previous Conversation', 'Alt+Up'),
        ('Select Next Conversation', 'Alt+Down'),
        ('Move Conversation Up', 'Alt+Shift+Up'),
        ('Move Conversation Down', 'Alt+Shift+Down'),
        ('Previous Side Panel Tab', 'Ctrl+Shift+,'),
        ('Next Side Panel Tab', 'Ctrl+Shift+.'),
        ('Open Keyboard Shortcuts', 'Ctrl+Shift+/'),
        ('Open Settings', 'Ctrl+,'),
        ('Open Conversation in New Tab', 'Ctrl+Click'),
      ],
      'Conversation': [
        ('Focus Input', 'Ctrl+I'),
        ('Jump to Previous Prompt', 'Ctrl+Alt+Up'),
        ('Send Message', 'Enter'),
        ('Newline', 'Shift+Enter'),
        ('Stop Generation', 'Escape'),
      ],
    };
    return [
      _title('Shortcuts', 'Keyboard shortcuts for quick navigation and control.'),
      for (final entry in groups.entries) ...[
        _section(entry.key),
        HubCard(children: [
          for (var i = 0; i < entry.value.length; i++) ...[
            if (i > 0) _divider(),
            HubSettingRow(
              label: entry.value[i].$1,
              trailing: _keycaps(entry.value[i].$2),
            ),
          ],
        ]),
      ],
    ];
  }

  List<Widget> _models() {
    final usage = widget.state.hub.usage;
    final models = widget.state.models;
    return [
      _title('Models & Usage', 'Manage your model quota and credits.'),
      _section('Model Quota'),
      HubCard(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                usage.total == 0
                    ? 'No quota information available.'
                    : '${usage.total} tokens used this session',
                style: hubText(13, color: HubColors.textDim),
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: usage.total == 0 ? 0 : 0.18,
                  minHeight: 6,
                  backgroundColor: const Color(0xFF242428),
                  valueColor:
                      const AlwaysStoppedAnimation<Color>(HubColors.accent),
                ),
              ),
            ],
          ),
        ),
      ]),
      _section('Available Models'),
      HubCard(children: [
        for (var i = 0; i < models.length; i++) ...[
          if (i > 0) _divider(),
          HubSettingRow(
            label: models[i].label,
            description: models[i].provider,
            trailing: widget.state.selectedModel.label == models[i].label
                ? const Icon(Icons.check, size: 16, color: HubColors.accent)
                : null,
            onTap: () {
              widget.state.selectModel(models[i]);
              setState(() {});
            },
          ),
        ],
      ]),
      _section('Custom Models'),
      HubCard(children: [
        if (widget.state.settings.customModels.isEmpty)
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
          for (var i = 0;
              i < widget.state.settings.customModels.length;
              i++) ...[
            if (i > 0) _divider(),
            HubSettingRow(
              label: widget.state.settings.customModels[i].label,
              description: _modelDescription(
                  widget.state.settings.customModels[i]),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  HubIconButton(
                    icon: widget.state.settings.modelApiKeys[
                                widget.state.settings.customModels[i].label] !=
                            null
                        ? Icons.key
                        : Icons.key_outlined,
                    tooltip: 'API key for this model',
                    onTap: () =>
                        _setModelKey(widget.state.settings.customModels[i]),
                  ),
                  const SizedBox(width: 2),
                  HubIconButton(
                    icon: Icons.edit_outlined,
                    tooltip: 'Edit model',
                    onTap: () =>
                        _addModel(existing: widget.state.settings.customModels[i]),
                  ),
                  const SizedBox(width: 2),
                  HubIconButton(
                    icon: Icons.delete_outline,
                    tooltip: 'Remove model',
                    onTap: () {
                      widget.state.removeCustomModel(
                          widget.state.settings.customModels[i].label);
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
      ]),
      _section('API Access (defaults for models without their own key)'),
      HubCard(children: [
        _ApiField(
          label: 'Gemini API key',
          value: widget.state.settings.geminiApiKey,
          hint: 'AIza…',
          secret: true,
          onSave: (value) =>
              widget.state.updateApiKeys(gemini: value.trim()),
        ),
        _divider(),
        _ApiField(
          label: 'OpenAI-compatible base URL',
          value: widget.state.settings.openaiBaseUrl,
          hint: 'https://api.openai.com/v1',
          onSave: (value) => widget.state.updateApiKeys(baseUrl: value.trim()),
        ),
        _divider(),
        _ApiField(
          label: 'OpenAI-compatible API key',
          value: widget.state.settings.openaiApiKey,
          hint: 'sk-…',
          secret: true,
          onSave: (value) => widget.state.updateApiKeys(openai: value.trim()),
        ),
      ]),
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

  String _modelDescription(ModelInfo model) {
    final provider =
        model.provider == 'gemini' ? 'Gemini' : 'OpenAI-compatible';
    final endpoint =
        model.provider == 'gemini' ? 'gemini-api:/models/${model.modelId}' : model.modelId;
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
      _title('Plugins',
          'Configure default behaviors, skills, and MCP servers. Learn more.'),
      _section('Token Usage'),
      HubCard(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            usage.total == 0
                ? 'There are no customizations enabled.'
                : '${usage.total} tokens from rules, skills, and MCP.',
            style: hubText(13, color: HubColors.textDim),
          ),
        ),
      ]),
      _section('Installed MCP Servers'),
      HubCard(children: [
        if (servers.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: Text('No MCP servers installed',
                      style: hubText(13, color: HubColors.textDim)),
                ),
                HubGhostButton(label: 'Add MCP', onTap: _addMcp),
              ],
            ),
          )
        else
          for (var i = 0; i < servers.length; i++) ...[
            if (i > 0) _divider(),
            HubSettingRow(
              label: servers[i].name,
              description: servers[i].command.isEmpty
                  ? 'MCP server'
                  : '${servers[i].command} ${servers[i].args.join(' ')}',
              trailing: HubIconButton(
                icon: Icons.delete_outline,
                tooltip: 'Remove server',
                onTap: () {
                  widget.state.removeMcpServer(servers[i].name);
                  setState(() {});
                },
              ),
            ),
          ],
      ]),
      _section('Plugins'),
      HubCard(children: [
        HubSettingRow(
          label: 'Build With Google plugins',
          description:
              'Browse and enable plugins from the Build With Google catalog.',
          trailing: HubGhostButton(
            label: 'Customize',
            onTap: () => _info('Build With Google plugins',
                'The catalog needs a Google account; local plugins are listed above.'),
          ),
        ),
      ]),
    ];
  }

  List<Widget> _browser() => [
        _title('Browser',
            'Configure built-in browser, link opening, and browser subagent preferences.'),
        _section('Browser Subagent'),
        HubCard(children: [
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
            description:
                'Configure allowed and denied URLs for the browser subagent (invoked with /browser). Requires Google Chrome.',
            trailing: HubGhostButton(
              label: 'Edit',
              onTap: () => _info('Browser actuation rules',
                  'Allowed and denied URL patterns for the browser subagent.'),
            ),
          ),
        ]),
        _section('Local Browser Session'),
        HubCard(children: [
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
          HubSettingRow(
            label: 'Chromium executable',
            description: widget.state.settings.browserExecutable.isEmpty
                ? 'Auto-detected'
                : widget.state.settings.browserExecutable,
            trailing: HubGhostButton(
              label: 'Change',
              onTap: _editBrowserPath,
            ),
          ),
        ]),
      ];

  List<Widget> _feedbackTab() {
    final user = hubUser();
    return [
      _title('Give Feedback', ''),
      _section('Feedback Type'),
      HubCard(children: [
        for (final type in const [
          'Bug Report',
          'Feature Request',
          'Auth and Billing',
          'Remote Control Issue',
          'General Feedback',
        ])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
      ]),
      _section('Description'),
      HubCard(children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Please describe the issue in detail. The more actionable your feedback, the quicker our team can address your request.',
                style: hubText(12.5, color: HubColors.textDim, height: 1.5),
              ),
              const SizedBox(height: 12),
              TextField(
                maxLines: 5,
                style: hubText(13),
                decoration: _fieldDecoration('Steps to reproduce, expected, actual'),
              ),
            ],
          ),
        ),
      ]),
      Row(
        children: [
          Expanded(
            child: Text('Send feedback as ${user.email}',
                style: hubText(12, color: HubColors.textDim)),
          ),
          HubPrimaryButton(
            label: 'Submit',
            onTap: () {
              widget.state.hub.inbox.add(
                title: 'Feedback: $_feedbackType',
                body: _feedback.text,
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

  Widget _openChip(VoidCallback onTap) => HubGhostButton(
        label: 'Open',
        onTap: onTap,
      );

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
              border: Border.all(color: const Color(0xFF3A3A40)),
            ),
          ),
        ),
      );

  Widget _keycaps(String keys) {
    final parts = keys.split('+');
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
              color: const Color(0xFF1A1A1D),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0xFF2E2E33)),
            ),
            child: Text(parts[i],
                style: hubText(11, color: HubColors.textBody)),
          ),
        ],
      ],
    );
  }

  Widget _divider() => const Divider(
        height: 1,
        thickness: 1,
        indent: 16,
        endIndent: 16,
        color: Color(0xFF212124),
      );

  InputDecoration _fieldDecoration(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: hubText(12.5, color: HubColors.textFaint),
        filled: true,
        fillColor: const Color(0xFF141416),
        isDense: true,
        contentPadding: const EdgeInsets.all(12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0xFF2E2E33)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0xFF2E2E33)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: HubColors.accent),
        ),
      );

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
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => HubDialog(
        title: 'Add MCP server',
        subtitle: 'Launch a stdio MCP server for this workspace.',
        children: [
          TextField(
            controller: name,
            autofocus: true,
            style: hubText(13),
            decoration: _fieldDecoration('Name'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: command,
            style: hubText(13),
            decoration: _fieldDecoration('Command, e.g. npx'),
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
    );
    if (result == true && name.text.trim().isNotEmpty) {
      widget.state.addOrUpdateMcpServer(
        McpServerConfig(
          name: name.text.trim(),
          command: command.text.trim(),
        ),
      );
      setState(() {});
    }
  }

  Future<void> _editBrowserPath() async {
    final controller =
        TextEditingController(text: widget.state.settings.browserExecutable);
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
  late final TextEditingController _label =
      TextEditingController(text: widget.existing?.label ?? '');
  late final TextEditingController _modelId = TextEditingController(
      text: widget.existing?.modelId ?? '');
  late final TextEditingController _baseUrl = TextEditingController(
      text: widget.existing?.baseUrl ?? '');
  late final TextEditingController _context = TextEditingController(
      text: (widget.existing?.contextTokens ?? 128000).toString());
  late final TextEditingController _apiKey =
      TextEditingController(text: widget.existingKey);
  bool _obscureKey = true;
  late String _provider =
      widget.existing?.provider == 'gemini' ? 'gemini' : 'openai';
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
        fillColor: const Color(0xFF141416),
        isDense: true,
        contentPadding: const EdgeInsets.all(11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0xFF2E2E33)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: HubColors.accent),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return HubDialog(
      title: editing ? 'Edit custom model' : 'Add custom model',
      subtitle: 'Point the agent at any OpenAI-compatible endpoint or Gemini '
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
          decoration: _decoration('Model id, e.g. deepseek/deepseek-v4.1-flash'),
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
          decoration: _decoration(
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
          Text(_error!, style: hubText(12.5, color: const Color(0xFFD98A8A))),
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
  late final TextEditingController _controller =
      TextEditingController(text: widget.value);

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
              fillColor: const Color(0xFF141416),
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFF2E2E33)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: HubColors.accent),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

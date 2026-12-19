import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/services/diagnostics.dart';
import '../../core/state/app_state.dart';
import '../../core/services/locale.dart';
import '../hub/hub_ui.dart';

/// First-run setup: choose a workspace, connect a provider, pick a sample task.
///
/// The wizard replaces the shell until [AppState.completeOnboarding] is called.
/// It never starts a run and never sends the sample prompt: the chosen task is
/// placed in the composer as a draft, so the first network call is still the
/// user's decision.
class OnboardingWizard extends StatefulWidget {
  final AppState state;

  /// Test seam: production uses [AppState.updateWorkspace], which starts the
  /// workspace filesystem, git and LSP. Widget tests replace it so no process
  /// or timer outlives the test.
  final void Function(String path)? onWorkspace;

  const OnboardingWizard({super.key, required this.state, this.onWorkspace});

  @override
  State<OnboardingWizard> createState() => _OnboardingWizardState();
}

enum _TestState { idle, testing, success, failure }

class _OnboardingWizardState extends State<OnboardingWizard> {
  int _step = 0;
  String? _error;
  bool _missingFolder = false;

  late final TextEditingController _workspace;
  late final TextEditingController _key;
  late final TextEditingController _baseUrl;
  late final TextEditingController _sample;

  String _provider = 'gemini';
  _TestState _test = _TestState.idle;
  String _testDetail = '';
  int _modelCount = 0;

  @override
  void initState() {
    super.initState();
    final saved = widget.state.settings.workspacePath.trim();
    final home = Platform.environment['HOME'] ?? Directory.current.path;
    _workspace = TextEditingController(text: saved.isEmpty ? home : saved);
    _key = TextEditingController(
      text: widget.state.settings.geminiApiKey.trim().isEmpty
          ? widget.state.settings.openaiApiKey
          : widget.state.settings.geminiApiKey,
    );
    _baseUrl = TextEditingController(text: widget.state.settings.openaiBaseUrl);
    _sample = TextEditingController();
  }

  List<(String, String)> _samplesFor(BuildContext context) {
    final l10n = appL10n(context);
    return [
      (l10n.sampleExplainLabel, l10n.sampleExplainPrompt),
      (l10n.sampleTestsLabel, l10n.sampleTestsPrompt),
      (l10n.sampleReadmeLabel, l10n.sampleReadmePrompt),
      (l10n.sampleBugLabel, l10n.sampleBugPrompt),
    ];
  }

  bool _sampleSeeded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_sampleSeeded) {
      _sampleSeeded = true;
      _sample.text = appL10n(context).sampleExplainPrompt;
    }
  }

  @override
  void dispose() {
    _workspace.dispose();
    _key.dispose();
    _baseUrl.dispose();
    _sample.dispose();
    super.dispose();
  }

  ModelInfo get _model {
    if (_provider == 'gemini') {
      return kBuiltinModels.firstWhere((m) => m.provider == 'gemini');
    }
    if (_provider == 'local') {
      return kBuiltinModels.firstWhere((m) => m.label == 'Local model');
    }
    return kBuiltinModels.firstWhere((m) => m.label == 'GPT-4o mini');
  }

  bool get _needsKey => _provider != 'local';

  /// Creates the folder and proves it is writable before adopting it. A
  /// read-only workspace would fail on the first tool call, so it is caught
  /// here with an explanation instead.
  String? _workspaceProblem(String path) {
    final dir = Directory(path);
    if (File(path).existsSync()) return 'That path is a file, not a folder.';
    if (!dir.existsSync()) return 'missing';
    try {
      dir.createSync(recursive: true);
      final probe = File('${dir.path}/.antigravity-write-test');
      probe.writeAsStringSync('ok');
      probe.deleteSync();
    } catch (e) {
      return ActionableError.from(e, context: 'workspace folder').cause;
    }
    return null;
  }

  void _applyWorkspace({bool create = false}) {
    final path = _workspace.text.trim();
    if (path.isEmpty) {
      setState(() => _error = 'Enter the folder the agent should work in.');
      return;
    }
    final problem = _workspaceProblem(path);
    if (problem == 'missing') {
      if (!create) {
        setState(() {
          _missingFolder = true;
          _error = 'That folder does not exist yet.';
        });
        return;
      }
      try {
        Directory(path).createSync(recursive: true);
      } catch (e) {
        setState(() => _error = ActionableError.from(e).cause);
        return;
      }
    } else if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final adopt = widget.onWorkspace ?? widget.state.updateWorkspace;
    adopt(path);
    setState(() {
      _error = null;
      _missingFolder = false;
      _step = 1;
    });
  }

  void _saveProvider({bool test = false}) {
    final key = _key.text.trim();
    final base = _baseUrl.text.trim();
    if (_provider == 'openai' && !_isTrustedBase(base)) {
      setState(() => _error = 'Use an HTTPS base URL (or a loopback address).');
      return;
    }
    widget.state.updateApiKeys(
      gemini: _provider == 'gemini' ? key : null,
      openai: _provider == 'gemini' ? null : key,
      baseUrl: _provider == 'gemini' ? null : base,
    );
    widget.state.selectModel(_model);
    if (!test) {
      setState(() {
        _error = null;
        _step = 2;
      });
    }
  }

  bool _isTrustedBase(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasScheme) return false;
    if (uri.scheme == 'https') return true;
    if (uri.scheme != 'http') return false;
    return uri.host == 'localhost' ||
        uri.host == '127.0.0.1' ||
        uri.host == '::1';
  }

  Future<void> _testConnection() async {
    if (_provider == 'openai' && !_isTrustedBase(_baseUrl.text.trim())) {
      setState(() => _error = 'Use an HTTPS base URL (or a loopback address).');
      return;
    }
    setState(() {
      _error = null;
      _test = _TestState.testing;
      _testDetail = '';
    });
    _saveProvider(test: true);
    await widget.state.refreshModels();
    if (!mounted) return;
    final failure = widget.state.modelError;
    setState(() {
      if (failure == null) {
        _modelCount = widget.state.remoteModels.length;
        _test = _TestState.success;
        _testDetail = _modelCount == 0
            ? 'Connected. The provider listed no models; you can still use a '
                  'known model id.'
            : 'Connected. $_modelCount model${_modelCount == 1 ? '' : 's'} '
                  'available.';
      } else {
        _test = _TestState.failure;
        final issue = ActionableError.fromMessage(
          failure,
          context: 'connection test',
        );
        _testDetail = '${issue.cause}\nNext: ${issue.nextStep}';
      }
    });
  }

  void _finish() {
    // Save whatever is in the provider step even if "Test" was never pressed;
    // the key is validated by the first real request and everything is
    // editable in Settings > Models.
    _saveProvider();
    final prompt = _sample.text.trim();
    if (prompt.isNotEmpty) widget.state.seedPrompt(prompt);
    widget.state.completeOnboarding();
  }

  void _skip() {
    widget.state.completeOnboarding();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: HubColors.canvas,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(28, 28, 28, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(),
                  const SizedBox(height: 26),
                  Expanded(
                    child: SingleChildScrollView(
                      child: switch (_step) {
                        0 => _workspaceStep(),
                        1 => _providerStep(),
                        _ => _sampleStep(),
                      },
                    ),
                  ),
                  const SizedBox(height: 18),
                  _footer(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: HubColors.accent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: const Icon(Icons.auto_awesome, size: 17, color: Colors.white),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              appL10n(context).onboardingTitle,
              style: hubText(18, weight: FontWeight.w600),
            ),
            Text(
              appL10n(context).onboardingSubtitle,
              style: hubText(12, color: HubColors.textDim),
            ),
          ],
        ),
        const Spacer(),
        for (var i = 0; i < 3; i++) ...[
          _StepDot(index: i, active: _step == i, done: _step > i),
          if (i < 2) const SizedBox(width: 6),
        ],
      ],
    );
  }

  Widget _footer() {
    final isLast = _step == 2;
    return Row(
      children: [
        if (_step == 0)
          HubGhostButton(label: appL10n(context).onboardingLater, onTap: _skip)
        else
          HubGhostButton(
            label: appL10n(context).back,
            onTap: () => setState(() {
              _error = null;
              _test = _TestState.idle;
              _step--;
            }),
          ),
        const Spacer(),
        if (_step == 1)
          HubGhostButton(
            label: appL10n(context).skipForNow,
            onTap: () => setState(() {
              _error = null;
              _step = 2;
            }),
          ),
        if (_step == 1) const SizedBox(width: 8),
        HubPrimaryButton(
          label: isLast
              ? appL10n(context).startWithTask
              : appL10n(context).continueLabel,
          onTap: switch (_step) {
            0 => () => _applyWorkspace(),
            1 => () => _saveProvider(),
            _ => _finish,
          },
        ),
      ],
    );
  }

  Widget _workspaceStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(appL10n(context).chooseWorkspace),
        _body(appL10n(context).chooseWorkspaceBody),
        const SizedBox(height: 16),
        TextField(
          key: const Key('onboarding-workspace'),
          controller: _workspace,
          style: hubText(13),
          decoration: _decoration(appL10n(context).workspacePathHint),
          onSubmitted: (_) => _applyWorkspace(),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(Icons.folder_outlined, size: 14, color: HubColors.textDim),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                appL10n(context).workspaceStoredNote,
                style: hubText(11.5, color: HubColors.textFaint, height: 1.45),
              ),
            ),
            if (_missingFolder)
              HubGhostButton(
                label: appL10n(context).createFolder,
                onTap: () => _applyWorkspace(create: true),
              ),
          ],
        ),
        if (widget.state.settings.workspacePath.trim().isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            appL10n(
              context,
            ).currentWorkspace(widget.state.settings.workspacePath),
            style: hubText(11.5, color: HubColors.textDim),
          ),
        ],
        if (_error != null) ...[const SizedBox(height: 14), _errorBox(_error!)],
      ],
    );
  }

  Widget _providerStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(appL10n(context).connectProvider),
        _body(appL10n(context).connectProviderBody),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _providerChip(
              'gemini',
              appL10n(context).providerGemini,
              Icons.auto_awesome,
            ),
            _providerChip(
              'openai',
              appL10n(context).providerOpenAi,
              Icons.cloud_outlined,
            ),
            _providerChip(
              'local',
              appL10n(context).providerLocal,
              Icons.computer,
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_provider == 'local') ...[
          TextField(
            key: const Key('onboarding-base'),
            controller: _baseUrl,
            style: hubText(13),
            decoration: _decoration('http://localhost:11434/v1'),
            onChanged: (_) => setState(() => _test = _TestState.idle),
          ),
          const SizedBox(height: 8),
          Text(
            appL10n(context).localBaseNote,
            style: hubText(11.5, color: HubColors.textFaint, height: 1.45),
          ),
        ] else ...[
          if (_provider == 'openai') ...[
            TextField(
              key: const Key('onboarding-base'),
              controller: _baseUrl,
              style: hubText(13),
              decoration: _decoration('https://api.openai.com/v1'),
              onChanged: (_) => setState(() => _test = _TestState.idle),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            key: const Key('onboarding-key'),
            controller: _key,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            style: hubText(13),
            decoration: _decoration(
              _provider == 'gemini'
                  ? appL10n(context).geminiApiKeyHint
                  : appL10n(context).apiKeyHint,
            ),
            onChanged: (_) => setState(() => _test = _TestState.idle),
          ),
          const SizedBox(height: 8),
          Text(
            _provider == 'gemini'
                ? appL10n(context).geminiKeyPrivacy
                : appL10n(context).keyPrivacyBase,
            style: hubText(11.5, color: HubColors.textFaint, height: 1.45),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            HubGhostButton(
              label: _test == _TestState.testing
                  ? appL10n(context).testingLabel
                  : appL10n(context).testConnection,
              onTap: _test == _TestState.testing ? null : _testConnection,
            ),
            if (_needsKey && _key.text.trim().isEmpty && _provider != 'openai')
              Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Text(
                  appL10n(context).noKeyYet,
                  style: hubText(11.5, color: HubColors.textFaint),
                ),
              ),
          ],
        ),
        if (_test == _TestState.testing) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(minHeight: 2),
        ],
        if (_test == _TestState.success || _test == _TestState.failure) ...[
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color:
                  (_test == _TestState.success
                          ? HubColors.green
                          : HubColors.red)
                      .withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color:
                    (_test == _TestState.success
                            ? HubColors.green
                            : HubColors.red)
                        .withValues(alpha: 0.4),
              ),
            ),
            child: Text(
              _testDetail,
              style: hubText(
                11.5,
                color: _test == _TestState.success
                    ? HubColors.green
                    : HubColors.red,
                height: 1.5,
              ),
            ),
          ),
        ],
        if (_error != null) ...[const SizedBox(height: 14), _errorBox(_error!)],
      ],
    );
  }

  Widget _sampleStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _title(appL10n(context).startSample),
        _body(appL10n(context).startSampleBody),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final sample in _samplesFor(context))
              _sampleChip(sample.$1, sample.$2),
          ],
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('onboarding-sample'),
          controller: _sample,
          minLines: 4,
          maxLines: 8,
          style: hubText(13, height: 1.5),
          decoration: _decoration(appL10n(context).sampleFirstHint),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: HubColors.input,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: HubColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _summaryRow(
                appL10n(context).summaryWorkspace,
                widget.state.settings.workspacePath.trim().isEmpty
                    ? appL10n(context).summaryWorkspaceNotSet
                    : widget.state.settings.workspacePath,
              ),
              _summaryRow(
                appL10n(context).summaryProvider,
                _providerLabel(_provider),
              ),
              _summaryRow(appL10n(context).summaryConnection, switch (_test) {
                _TestState.success => appL10n(context).summaryTestedOk,
                _TestState.failure => appL10n(context).summaryTestFailed,
                _ => appL10n(context).summaryNotTested,
              }),
              _summaryRow(
                appL10n(context).summarySafety,
                appL10n(context).summarySafetyValue,
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _providerLabel(String id) => switch (id) {
    'gemini' => appL10n(context).providerLabelGemini(_model.label),
    'local' => appL10n(context).providerLabelLocal(_baseUrl.text.trim()),
    _ => appL10n(context).providerLabelOpenAi(_model.label),
  };

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(label, style: hubText(11.5, color: HubColors.textDim)),
          ),
          Expanded(
            child: Text(
              value,
              style: hubText(11.5, color: HubColors.textBody, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }

  Widget _title(String text) =>
      Text(text, style: hubText(20, weight: FontWeight.w500));

  Widget _body(String text) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      text,
      style: hubText(12.5, color: HubColors.textDim, height: 1.55),
    ),
  );

  Widget _errorBox(String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: HubColors.red.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: HubColors.red.withValues(alpha: 0.4)),
      ),
      child: Text(
        text,
        style: hubText(11.5, color: HubColors.red, height: 1.5),
      ),
    );
  }

  InputDecoration _decoration(String hint) => InputDecoration(
    hintText: hint,
    filled: true,
    fillColor: HubColors.input,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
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
  );

  Widget _providerChip(String id, String label, IconData icon) {
    final active = _provider == id;
    return InkWell(
      onTap: () => setState(() {
        _provider = id;
        _test = _TestState.idle;
        _testDetail = '';
        _error = null;
        if (id == 'local' && _baseUrl.text.trim().isEmpty) {
          _baseUrl.text = 'http://localhost:11434/v1';
        }
      }),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: active ? HubColors.accentSoft : HubColors.input,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? HubColors.accent : HubColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: active ? HubColors.accent : HubColors.textDim,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: hubText(
                12,
                color: active ? HubColors.accent : HubColors.textBody,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sampleChip(String label, String prompt) {
    final active = _sample.text.trim() == prompt;
    return InkWell(
      onTap: () => setState(() {
        _sample.text = prompt;
        _sample.selection = TextSelection.collapsed(
          offset: _sample.text.length,
        );
      }),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: active ? HubColors.accentSoft : HubColors.input,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? HubColors.accent : HubColors.border,
          ),
        ),
        child: Text(
          label,
          style: hubText(
            12,
            color: active ? HubColors.accent : HubColors.textBody,
          ),
        ),
      ),
    );
  }
}

class _StepDot extends StatelessWidget {
  final int index;
  final bool active;
  final bool done;

  const _StepDot({
    required this.index,
    required this.active,
    required this.done,
  });

  @override
  Widget build(BuildContext context) {
    final color = done || active ? HubColors.accent : HubColors.border;
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done || active ? color : Colors.transparent,
        border: Border.all(color: color),
      ),
      child: Text(
        done ? '✓' : '${index + 1}',
        style: hubText(
          10.5,
          color: done || active ? Colors.white : HubColors.textFaint,
          weight: FontWeight.w600,
        ),
      ),
    );
  }
}

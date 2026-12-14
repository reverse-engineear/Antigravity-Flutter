import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models.dart';
import '../services/artifacts.dart';
import '../services/browser.dart';
import '../services/checkpoints.dart';
import '../services/llm.dart';
import '../services/git.dart';
import '../services/mcp.dart';
import '../services/policy.dart';
import '../services/rules.dart';
import '../services/storage.dart';
import '../services/subagent.dart';
import '../services/terminal.dart';
import '../services/tools.dart';
import '../services/workspace.dart';

class PendingApproval {
  final String toolId;
  final Completer<bool> completer;
  PendingApproval(this.toolId, this.completer);
}

T? _firstOrNull<T>(Iterable<T> items) {
  for (final item in items) {
    return item;
  }
  return null;
}

class AppState extends ChangeNotifier {
  final SettingsStore settingsStore;
  final ConversationStore conversationStore;

  AppSettings settings = AppSettings();
  ModelInfo selectedModel = kBuiltinModels.first;

  List<Conversation> get conversations => conversationStore.conversations;
  Conversation? current;

  bool streaming = false;
  bool loadingModels = false;
  bool rightPanelOpen = true;
  String mode = 'Agent';
  String runStatus = 'Ready';
  String? modelError;
  PendingApproval? pendingApproval;

  /// Live MCP connections and their discovered tools.
  final McpManager mcp = McpManager();

  /// Delegated child runs for the current session, newest last.
  final List<SubagentRun> subagentRuns = [];

  /// The shared Chromium tab driven by browser subagents, started lazily.
  BrowserSession? _browser;
  String browserStatus = 'stopped';
  String? browserError;

  /// Editor pane state. The request path + serial tell the pane which file to
  /// open when the agent or an artifact asks for one.
  bool editorOpen = false;
  String? editorRequestPath;
  int editorRequestSerial = 0;

  /// Terminal panel state: one persistent shell per session.
  bool terminalOpen = false;
  final List<String> terminalLog = [];
  TerminalSession? _terminalSession;
  StreamSubscription<String>? _terminalSubscription;

  /// Rules injectable into every turn (global setting + workspace files).
  ProjectRules rules = const ProjectRules();

  /// Source-control snapshot for the Agent panel.
  GitStatus? gitStatus;
  bool gitLoading = false;

  ChangeJournal? _activeJournal;

  List<ModelInfo> remoteModels = [];
  final Debouncer _persistDebounce = Debouncer(
    const Duration(milliseconds: 400),
  );
  RunHandle? _run;
  int _lastNotify = 0;

  AppState(this.settingsStore, this.conversationStore);

  List<ModelInfo> get models {
    final seen = <String>{};
    final all = <ModelInfo>[];
    for (final model in [
      ...kBuiltinModels,
      ...settings.customModels,
      ...remoteModels,
    ]) {
      final key = '${model.provider}|${model.modelId}|${model.label}';
      if (seen.add(key)) all.add(model);
    }
    return all;
  }

  int get estimatedTokens => _estimateTokens(current?.messages ?? const []);

  int compactedCount = 0;

  int _estimateTokens(List<ChatMessage> messages) {
    var chars = 0;
    for (final message in messages) {
      chars += message.text.length + (message.thinking?.length ?? 0);
      for (final call in message.toolCalls) {
        chars += call.output?.length ?? 0;
        chars += call.summary.length;
      }
    }
    return (chars / 4).round();
  }

  /// Drops the oldest messages once the conversation exceeds the model's
  /// compaction budget (the "Max Tokens Until Compaction" field in the custom
  /// model dialog). The first user message is kept as an anchor.
  void _compactIfNeeded(Conversation conversation) {
    final budget = selectedModel.maxTokensUntilCompaction;
    if (budget <= 0) return;
    while (_estimateTokens(conversation.messages) > budget &&
        conversation.messages.length > 4) {
      conversation.messages.removeAt(1);
      compactedCount++;
    }
  }

  Future<void> init() async {
    await settingsStore.load();
    await conversationStore.load();
    settings = settingsStore.settings;
    selectedModel =
        _findModel(settings.defaultModelLabel) ?? kBuiltinModels.first;
    if (conversations.isEmpty) {
      current = _newConversationObject();
      conversations.add(current!);
    } else {
      current = conversations.first;
      selectedModel = _findModel(current!.modelLabel) ?? selectedModel;
    }
    mcp.onChanged = _notifyThrottled;
    unawaited(mcp.sync(settings.mcpServers));
    unawaited(reloadRules());
    unawaited(refreshGit());
    notifyListeners();
  }

  ModelInfo? _findModel(String label) {
    for (final model in models) {
      if (model.label == label) return model;
    }
    return null;
  }

  Conversation _newConversationObject() {
    final conversation = Conversation(
      id: uniqueId(),
      title: 'New conversation',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      workspace: settings.workspacePath,
      modelLabel: selectedModel.label,
    );
    return conversation;
  }

  void newConversation() {
    if (streaming) return;
    final conversation = _newConversationObject();
    conversations.insert(0, conversation);
    current = conversation;
    _persist();
    notifyListeners();
  }

  /// Clears the current conversation in place (the `/clear` command): messages,
  /// tasks, checkpoints and artifacts go; the conversation row stays.
  void clearConversation() {
    if (streaming) return;
    final conversation = current;
    if (conversation == null) return;
    conversation.messages.clear();
    conversation.tasks.clear();
    conversation.checkpoints.clear();
    conversation.artifacts.clear();
    conversation.updatedAt = DateTime.now();
    _persist();
    notifyListeners();
  }

  String conversationTitle(String? id) {
    if (id == null) return '';
    for (final conversation in conversations) {
      if (conversation.id == id) return conversation.title;
    }
    return '';
  }

  void selectConversation(String id) {
    // A run belongs to the conversation it was started from, so switching to
    // another conversation while it streams is safe and matches background
    // agents: the transcript keeps updating when you come back.
    final found = _firstOrNull(conversations.where((c) => c.id == id));
    if (found == null) return;
    current = found;
    final model = _findModel(found.modelLabel);
    if (model != null) selectedModel = model;
    notifyListeners();
  }

  void deleteConversation(String id) {
    if (streaming) return;
    conversations.removeWhere((c) => c.id == id);
    if (current?.id == id) {
      current = _firstOrNull(conversations);
      if (current == null) newConversation();
    }
    _persist();
    notifyListeners();
  }

  void toggleRightPanel() {
    rightPanelOpen = !rightPanelOpen;
    notifyListeners();
  }

  void setMode(String value) {
    mode = value;
    notifyListeners();
  }

  void selectModel(ModelInfo model) {
    if (streaming) return;
    selectedModel = model;
    settings.defaultModelLabel = model.label;
    if (current != null) current!.modelLabel = model.label;
    _persist();
    notifyListeners();
  }

  void updateWorkspace(String path) {
    settings.workspacePath = path;
    if (current != null) current!.workspace = path;
    _persist();
    unawaited(reloadRules());
    unawaited(refreshGit());
    notifyListeners();
  }

  Future<void> refreshGit() async {
    if (gitLoading) return;
    gitLoading = true;
    notifyListeners();
    try {
      gitStatus = await readGitStatus(settings.workspacePath);
    } finally {
      gitLoading = false;
      notifyListeners();
    }
  }

  Future<String?> initGitRepo() async {
    final result = await initRepository(settings.workspacePath);
    await refreshGit();
    return result.ok ? null : result.output;
  }

  Future<String?> stageGit(String path) async {
    final result = await stagePath(settings.workspacePath, path);
    await refreshGit();
    return result.ok ? null : result.output;
  }

  Future<String?> unstageGit(String path) async {
    final result = await unstagePath(settings.workspacePath, path);
    await refreshGit();
    return result.ok ? null : result.output;
  }

  Future<String?> stageAllGit() async {
    final result = await stageAll(settings.workspacePath);
    await refreshGit();
    return result.ok ? null : result.output;
  }

  Future<String?> unstageAllGit() async {
    final result = await unstageAll(settings.workspacePath);
    await refreshGit();
    return result.ok ? null : result.output;
  }

  Future<String?> commitGit(String message) async {
    final result = await commitChanges(settings.workspacePath, message);
    await refreshGit();
    return result.ok ? null : result.output;
  }

  Future<String?> switchGitBranch(String branch) async {
    final result = await switchBranch(settings.workspacePath, branch);
    await refreshGit();
    return result.ok ? null : result.output;
  }

  Future<String?> createGitBranch(String branch) async {
    final result = await createBranch(settings.workspacePath, branch);
    await refreshGit();
    return result.ok ? null : result.output;
  }

  Future<void> reloadRules() async {
    rules =
        await loadProjectRules(settings.workspacePath, settings.globalRules);
    notifyListeners();
  }

  void setGlobalRules(String value) {
    settings.globalRules = value;
    _persist();
    unawaited(reloadRules());
  }

  void setCompletionEnabled(bool value) {
    settings.completionEnabled = value;
    _persist();
    notifyListeners();
  }

  void addCustomModel(ModelInfo model) {
    settings.customModels.removeWhere((m) => m.label == model.label);
    settings.customModels.add(model);
    _persist();
    notifyListeners();
  }

  void removeCustomModel(String label) {
    settings.customModels.removeWhere((m) => m.label == label);
    if (selectedModel.label == label) {
      selectedModel = kBuiltinModels.first;
    }
    _persist();
    notifyListeners();
  }

  void updateApiKeys({String? gemini, String? openai, String? baseUrl}) {
    if (gemini != null) settings.geminiApiKey = gemini;
    if (openai != null) settings.openaiApiKey = openai;
    if (baseUrl != null) settings.openaiBaseUrl = baseUrl;
    _persist();
    notifyListeners();
  }

  void setAutoApprove(bool value) {
    settings.autoApproveTools = value;
    _persist();
    notifyListeners();
  }

  void setCheckpointsEnabled(bool value) {
    settings.checkpointsEnabled = value;
    _persist();
    notifyListeners();
  }

  void setSubagentDepth(int value) {
    settings.maxSubagentDepth = value.clamp(0, 3);
    _persist();
    notifyListeners();
  }

  List<Checkpoint> get checkpoints => current?.checkpoints ?? const [];

  // -------------------------------------------------------------------------
  // Tasks
  // -------------------------------------------------------------------------

  List<TaskItem> get tasks => current?.tasks ?? const [];

  ToolResult _updateTasks(Map<String, dynamic> args) {
    final conversation = current;
    if (conversation == null) {
      return ToolResult('No conversation.', failed: true);
    }
    final raw = args['tasks'];
    if (raw is! List) {
      return ToolResult('update_tasks needs a tasks array.', failed: true);
    }
    final next = parseTaskList(raw);
    conversation.tasks
      ..clear()
      ..addAll(next);
    _persist();
    notifyListeners();
    final done = next.where((t) => t.status == TaskStatus.completed).length;
    return ToolResult(
      'Task list updated: ${next.length} tasks, $done completed.',
    );
  }

  void toggleTask(TaskItem task) {
    task.status = switch (task.status) {
      TaskStatus.pending => TaskStatus.inProgress,
      TaskStatus.inProgress => TaskStatus.completed,
      TaskStatus.completed => TaskStatus.pending,
    };
    _persist();
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Terminal
  // -------------------------------------------------------------------------

  Future<void> toggleTerminal() async {
    terminalOpen = !terminalOpen;
    notifyListeners();
    if (terminalOpen) await _ensureTerminal();
  }

  Future<void> _ensureTerminal() async {
    if (_terminalSession?.running ?? false) return;
    try {
      final session = await TerminalSession.start(cwd: settings.workspacePath);
      _terminalSession = session;
      terminalLog.add(
        '\$ ${Platform.isWindows ? 'cmd' : (Platform.environment['SHELL'] ?? 'sh')} '
        '· ${settings.workspacePath.isEmpty ? Directory.current.path : settings.workspacePath}',
      );
      _terminalSubscription = session.lines.listen((line) {
        terminalLog.add(line);
        if (terminalLog.length > 2000) {
          terminalLog.removeRange(0, terminalLog.length - 2000);
        }
        _notifyThrottled();
      });
      notifyListeners();
    } catch (error) {
      terminalLog.add('Could not start shell: $error');
      notifyListeners();
    }
  }

  Future<void> runTerminal(String command) async {
    if (_terminalSession?.running != true) await _ensureTerminal();
    await _terminalSession?.run(command);
  }

  void clearTerminal() {
    terminalLog.clear();
    notifyListeners();
  }

  Future<void> closeTerminal() async {
    await _terminalSubscription?.cancel();
    _terminalSubscription = null;
    final session = _terminalSession;
    _terminalSession = null;
    await session?.close();
    terminalOpen = false;
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Inline completion
  // -------------------------------------------------------------------------

  bool _completing = false;

  bool get completing => _completing;

  /// Model-backed inline completion (the Supercomplete-style assist): send the
  /// code around the cursor and ask for the insertion only.
  Future<String> completeInline({
    required String path,
    required String before,
    required String after,
  }) async {
    if (!settings.completionEnabled || streaming || _completing) return '';
    _completing = true;
    notifyListeners();
    try {
      final client = LlmService(settings).clientFor(selectedModel);
      final prompt = '''
Complete the code at the cursor. Reply with only the text to insert, no
Markdown fences, no explanation. Match the surrounding style.

File: $path

<before>
${before.length > 6000 ? before.substring(before.length - 6000) : before}
</before>
<after>
${after.length > 3000 ? after.substring(0, 3000) : after}
</after>
''';
      final buffer = StringBuffer();
      await for (final event in client.stream(
        model: selectedModel,
        history: [
          ChatMessage(id: uniqueId(), role: ChatRole.user, text: prompt),
        ],
        systemPrompt:
            'You are a code completion engine. Output only code to insert at '
            'the cursor.',
        tools: const [],
      )) {
        switch (event) {
          case LlmText(:final text):
            buffer.write(text);
          case LlmFailure():
            break;
          default:
            break;
        }
      }
      var text = buffer.toString();
      final fence = RegExp(r'^\s*```[a-zA-Z0-9]*\n([\s\S]*?)\n```\s*$');
      final match = fence.firstMatch(text);
      if (match != null) text = match.group(1) ?? '';
      return text.trimRight();
    } finally {
      _completing = false;
      notifyListeners();
    }
  }

  // -------------------------------------------------------------------------
  // MCP
  // -------------------------------------------------------------------------

  void addOrUpdateMcpServer(McpServerConfig config) {
    settings.mcpServers.removeWhere((s) => s.name == config.name);
    settings.mcpServers.add(config);
    _persist();
    notifyListeners();
    unawaited(restartMcp());
  }

  void removeMcpServer(String name) {
    settings.mcpServers.removeWhere((s) => s.name == name);
    _persist();
    notifyListeners();
    unawaited(restartMcp());
  }

  Future<void> restartMcp() async {
    await mcp.sync(settings.mcpServers);
    notifyListeners();
  }

  /// Forces a reconnect even when the config signature is unchanged.
  Future<void> refreshMcp() async {
    await mcp.refresh();
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Checkpoints
  // -------------------------------------------------------------------------

  Future<void> restoreCheckpoint(Checkpoint checkpoint) async {
    if (streaming) return;
    final conversation = current;
    if (conversation == null) return;
    if (!conversation.checkpoints.contains(checkpoint)) return;
    final result = await CheckpointService.rewind(conversation, checkpoint);
    runStatus = 'Restored · ${result.summary}';
    compactedCount = 0;
    _persist();
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Artifacts and editor
  // -------------------------------------------------------------------------

  List<Artifact> get artifacts => current?.artifacts ?? const [];

  String get _artifactWorkspace => settings.workspacePath.trim().isEmpty
      ? (current?.workspace ?? '')
      : settings.workspacePath;

  String artifactAbsolutePath(Artifact artifact) {
    return resolveInsideWorkspace(_artifactWorkspace, artifact.path) ?? '';
  }

  void toggleEditor() {
    editorOpen = !editorOpen;
    notifyListeners();
  }

  void openInEditor(String path) {
    editorOpen = true;
    editorRequestPath = path;
    editorRequestSerial++;
    notifyListeners();
  }

  void closeEditor() {
    editorOpen = false;
    notifyListeners();
  }

  Future<String?> saveWorkspaceFile(String path, String content) async {
    final error = await writeWorkspaceText(_artifactWorkspace, path, content);
    if (error != null) return error;
    final conversation = current;
    if (conversation != null) {
      final artifact = await ArtifactService.fromPath(
        workspace: _artifactWorkspace,
        path: path,
        tool: 'editor',
      );
      ArtifactService.register(conversation.artifacts, artifact);
      conversation.updatedAt = DateTime.now();
      _persist();
      notifyListeners();
    }
    return null;
  }

  void pinArtifact(Artifact artifact, bool pinned) {
    artifact.pinned = pinned;
    _persist();
    notifyListeners();
  }

  void removeArtifact(Artifact artifact) {
    final conversation = current;
    if (conversation == null) return;
    ArtifactService.remove(conversation.artifacts, artifact.path);
    _persist();
    notifyListeners();
  }

  /// Records files produced by tools so they appear in the Artifacts panel.
  Future<void> _noteArtifact(
    String name,
    Map<String, dynamic> args,
    ToolResult result,
  ) async {
    if (result.failed) return;
    final conversation = current;
    final workspace = _artifactWorkspace;
    if (conversation == null || workspace.trim().isEmpty) return;
    String? path;
    if (name == 'write_file' || name == 'edit_file') {
      path = args['path']?.toString();
    } else if (name == 'browser_screenshot') {
      for (final line in result.output.split('\n')) {
        if (line.startsWith('Artifact: ')) {
          path = line.substring('Artifact: '.length).trim();
          break;
        }
      }
    }
    if (path == null || path.trim().isEmpty) return;
    final artifact = await ArtifactService.fromPath(
      workspace: workspace,
      path: path,
      tool: name,
    );
    ArtifactService.register(conversation.artifacts, artifact);
    notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Browser
  // -------------------------------------------------------------------------

  bool get browserActive => _browser != null;

  Future<BrowserSession> _ensureBrowser() async {
    final existing = _browser;
    if (existing != null) return existing;
    if (!settings.browserEnabled) {
      throw const BrowserException('The browser is disabled in Settings.');
    }
    browserStatus = 'starting';
    browserError = null;
    notifyListeners();
    try {
      final session = await BrowserSession.launch(
        BrowserConfig(
          workspace: _artifactWorkspace,
          executable: settings.browserExecutable,
          headless: settings.browserHeadless,
        ),
      );
      _browser = session;
      browserStatus = 'running';
      notifyListeners();
      return session;
    } catch (error) {
      _browser = null;
      browserStatus = 'error';
      browserError = '$error';
      notifyListeners();
      rethrow;
    }
  }

  Future<void> closeBrowser() async {
    final session = _browser;
    _browser = null;
    browserStatus = 'stopped';
    notifyListeners();
    await session?.close();
  }

  void setBrowserEnabled(bool value) {
    settings.browserEnabled = value;
    if (!value) unawaited(closeBrowser());
    _persist();
    notifyListeners();
  }

  void setBrowserHeadless(bool value) {
    settings.browserHeadless = value;
    _persist();
    notifyListeners();
  }

  void setBrowserExecutable(String value) {
    settings.browserExecutable = value.trim();
    _persist();
    notifyListeners();
  }

  Future<ToolResult> _browserTool(
    String name,
    Map<String, dynamic> args,
  ) async {
    BrowserSession session;
    try {
      session = await _ensureBrowser();
    } catch (error) {
      return ToolResult('$error', failed: true);
    }
    try {
      switch (name) {
        case 'browser_open':
          final url = args['url']?.toString().trim() ?? '';
          if (url.isEmpty) {
            return ToolResult('browser_open needs a url.', failed: true);
          }
          await session.navigate(url);
          final outline = await session.snapshot();
          return ToolResult(_clipBrowser('Opened $url\n\n$outline'));
        case 'browser_snapshot':
          return ToolResult(_clipBrowser(await session.snapshot()));
        case 'browser_click':
          final selector = args['selector']?.toString().trim() ?? '';
          if (selector.isEmpty) {
            return ToolResult('browser_click needs a selector.', failed: true);
          }
          await session.click(selector);
          return ToolResult(
            'Clicked $selector.\n\n${_clipBrowser(await session.snapshot())}',
          );
        case 'browser_type':
          final selector = args['selector']?.toString().trim() ?? '';
          final text = args['text']?.toString() ?? '';
          if (selector.isEmpty) {
            return ToolResult('browser_type needs a selector.', failed: true);
          }
          final submit = args['submit'] == true;
          await session.typeText(selector, text, submit: submit);
          return ToolResult(
            'Typed ${text.length} characters into $selector'
            '${submit ? ' and pressed Enter' : ''}.',
          );
        case 'browser_press':
          final key = args['key']?.toString().trim() ?? '';
          await session.press(key);
          return ToolResult('Pressed $key.');
        case 'browser_eval':
          final expression = args['expression']?.toString() ?? '';
          if (expression.trim().isEmpty) {
            return ToolResult(
              'browser_eval needs an expression.',
              failed: true,
            );
          }
          return ToolResult(_clipBrowser(await session.evaluate(expression)));
        case 'browser_screenshot':
          final path = await session.screenshot(
            label: args['label']?.toString() ?? '',
          );
          final outline = await session.snapshot();
          return ToolResult(
            'Artifact: $path\nSaved a PNG of the viewport.\n\n'
            '${_clipBrowser(outline)}',
          );
        case 'browser_console':
          return ToolResult(_clipBrowser(session.consoleText()));
        default:
          return ToolResult('Unknown browser tool: $name', failed: true);
      }
    } on BrowserException catch (error) {
      browserError = error.message;
      return ToolResult('Browser error: ${error.message}', failed: true);
    } catch (error) {
      browserError = '$error';
      return ToolResult('Browser error: $error', failed: true);
    }
  }

  String _clipBrowser(String text) => text.length <= 20000
      ? text
      : '${text.substring(0, 20000)}\n\u2026 truncated';

  Future<void> refreshModels() async {
    loadingModels = true;
    modelError = null;
    notifyListeners();
    try {
      final client = LlmService(settings).clientFor(selectedModel);
      final fetched = await client.listModels(selectedModel);
      remoteModels = fetched;
    } catch (e) {
      modelError = e.toString();
    } finally {
      loadingModels = false;
      notifyListeners();
    }
  }

  void resolveApproval(bool approved) {
    final pending = pendingApproval;
    pendingApproval = null;
    pending?.completer.complete(approved);
    notifyListeners();
  }

  void stop() {
    _run?.cancel();
    pendingApproval?.completer.complete(false);
    pendingApproval = null;
    for (final run in subagentRuns) {
      if (run.status == SubagentStatus.running) {
        run.status = SubagentStatus.cancelled;
        run.finishedAt ??= DateTime.now();
      }
    }
    streaming = false;
    runStatus = 'Stopped';
    _persist();
    notifyListeners();
  }

  Future<void> send(
    String text, {
    List<Attachment> attachments = const [],
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || streaming) return;
    final conversation = current ?? (current = _newConversationObject());
    if (!conversations.contains(conversation)) {
      conversations.insert(0, conversation);
    }

    conversation.messages.add(
      ChatMessage(
        id: uniqueId(),
        role: ChatRole.user,
        text: trimmed,
        attachments: attachments,
      ),
    );
    if (conversation.messages.where((m) => m.role == ChatRole.user).length ==
        1) {
      conversation.title =
          trimmed.length > 58 ? '${trimmed.substring(0, 58)}\u2026' : trimmed;
    }
    conversation.updatedAt = DateTime.now();
    _persist();
    notifyListeners();

    await _runAgent(conversation);
    unawaited(refreshGit());
  }

  List<ToolSpec> _toolSpecs(int depth) => [
        // The visible task list belongs to the parent conversation; children
        // return findings in their transcript instead.
        ...(depth == 0
            ? kToolSpecs
            : kToolSpecs.where((spec) => spec.name != 'update_tasks')),
        ...mcp.toolSpecs,
        if (depth < settings.maxSubagentDepth) kSpawnSubagentSpec,
      ];

  List<ToolSpec> _toolSpecsFor(SubagentKind kind, int depth) =>
      kind == SubagentKind.browser
          ? [
              ...kBrowserToolSpecs,
              kToolSpecs.firstWhere((spec) => spec.name == 'read_file'),
            ]
          : _toolSpecs(depth);

  static bool _isMutating(ToolCallRecord call) => isMutatingTool(call.name);

  /// Reads never need a prompt; Accept-edits auto-approves file edits; every
  /// other mutating tool follows the global auto-approve setting.
  bool _needsApproval(ToolCallRecord call) => needsApproval(
        mode: mode,
        autoApprove: settings.autoApproveTools,
        toolName: call.name,
      );

  /// Commands and MCP tools can write anywhere, so their checkpoint needs a
  /// bounded workspace snapshot; direct file tools only need their target.
  static bool _mayWriteAnywhere(ToolCallRecord call) =>
      call.name == 'run_command' ||
      call.name == 'spawn_subagent' ||
      call.name.startsWith('mcp__');

  Future<ToolResult> _executeTool(
    String name,
    Map<String, dynamic> args,
    int depth,
    ToolRunner runner,
  ) async {
    final ToolResult result;
    if (name == 'update_tasks') {
      result = depth == 0
          ? _updateTasks(args)
          : ToolResult(
              'Only the parent agent maintains the visible task list. '
              'Return your findings in your final message.',
            );
    } else if (name == 'spawn_subagent') {
      result = await _spawnSubagents(args, depth);
    } else if (name.startsWith('browser_')) {
      result = await _browserTool(name, args);
    } else if (name.startsWith('mcp__')) {
      result = await mcp.call(name, args);
    } else {
      result = await runner.run(name, args);
    }
    await _noteArtifact(name, args, result);
    return result;
  }

  Future<ToolResult> _spawnSubagents(
    Map<String, dynamic> args,
    int depth,
  ) async {
    if (depth >= settings.maxSubagentDepth) {
      return ToolResult(
        'Subagent depth limit (${settings.maxSubagentDepth}) reached. '
        'Do this work yourself instead of delegating.',
        failed: true,
      );
    }
    final raw = args['tasks'];
    final tasks = <SubagentTask>[];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is! Map) continue;
        final prompt = entry['prompt']?.toString().trim() ?? '';
        if (prompt.isEmpty) continue;
        final kind = entry['kind']?.toString() == 'browser'
            ? SubagentKind.browser
            : SubagentKind.general;
        tasks.add(
          SubagentTask(
            title: entry['title']?.toString().trim() ?? '',
            prompt: prompt,
            kind: kind,
          ),
        );
        if (tasks.length >= 4) break;
      }
    }
    if (tasks.isEmpty) {
      return ToolResult('No subagent tasks provided.', failed: true);
    }

    SubagentRunner runnerFor(SubagentKind kind) => SubagentRunner(
          settings: settings,
          model: selectedModel,
          workspace: settings.workspacePath,
          rules: rules.compose(),
          conversationId: current?.id,
          depth: depth + 1,
          maxSteps: kind == SubagentKind.browser ? 14 : 10,
          toolSpecs: _toolSpecsFor(kind, depth + 1),
          isCancelled: () => _run?.cancelled ?? false,
          onUpdate: (run) {
            if (!subagentRuns.contains(run)) {
              subagentRuns.add(run);
              while (subagentRuns.length > 32) {
                subagentRuns.removeAt(0);
              }
            }
            _notifyThrottled();
          },
          execute: (name, callArgs) => _executeTool(
            name,
            callArgs,
            depth + 1,
            ToolRunner(settings.workspacePath, journal: _activeJournal),
          ),
        );

    runStatus = tasks.length == 1
        ? 'Running subagent'
        : 'Running ${tasks.length} subagents';
    notifyListeners();

    // General subagents run in parallel; browser subagents share one tab, so
    // they run one after another while the general batch is in flight.
    final generalTasks = tasks.where((t) => t.kind != SubagentKind.browser);
    final browserTasks =
        tasks.where((t) => t.kind == SubagentKind.browser).toList();
    final generalFuture = runnerFor(SubagentKind.general).runAll(
      generalTasks.toList(),
    );
    final browserFuture = () async {
      final results = <SubagentRun>[];
      final runner = runnerFor(SubagentKind.browser);
      for (final task in browserTasks) {
        results.add(await runner.run(task));
        if (_run?.cancelled ?? false) break;
      }
      return results;
    }();
    final generalRuns = await generalFuture;
    final browserRuns = await browserFuture;
    var generalIndex = 0;
    var browserIndex = 0;
    final runs = <SubagentRun>[
      for (final task in tasks)
        if (task.kind == SubagentKind.browser)
          browserRuns[browserIndex++]
        else
          generalRuns[generalIndex++],
    ];

    final buffer = StringBuffer();
    for (final run in runs) {
      buffer.writeln(
        '### ${run.title} \u2014 ${run.statusLabel} \u00b7 '
        '${run.elapsed.inSeconds}s \u00b7 ${run.steps} steps',
      );
      if (run.error != null) buffer.writeln('Error: ${run.error}');
      final output = run.output.trim();
      buffer.writeln(output.isEmpty ? '(no output)' : output);
      buffer.writeln();
    }
    runStatus = 'Working';
    notifyListeners();
    final text = buffer.toString().trim();
    return ToolResult(
      text.length <= 30000
          ? text
          : '${text.substring(0, 30000)}\n\u2026 truncated',
      failed: runs.every((r) => r.status == SubagentStatus.failed),
    );
  }

  int _lastUserIndex(Conversation conversation) {
    for (var i = conversation.messages.length - 1; i >= 0; i--) {
      if (conversation.messages[i].role == ChatRole.user) return i;
    }
    return 0;
  }

  String _checkpointLabel(List<ToolCallRecord> calls) {
    if (calls.length == 1) {
      final call = calls.single;
      final summary = call.summary;
      final detail =
          summary.length > 60 ? '${summary.substring(0, 60)}\u2026' : summary;
      return 'Before ${call.name}${detail.isEmpty ? '' : ' \u00b7 $detail'}';
    }
    return 'Before ${calls.length} tool calls';
  }

  Future<void> _recordCheckpoint(
    Conversation conversation,
    List<ToolCallRecord> mutating,
    ChangeJournal journal,
    List<CheckpointFile>? snapshot,
  ) async {
    if (!settings.checkpointsEnabled || mutating.isEmpty) return;
    final records = journal.records.values;
    if (records.isEmpty && snapshot == null) return;
    final files = <CheckpointFile>[
      ...?snapshot,
      for (final record in records)
        CheckpointFile(
          path: record.path,
          existed: record.existed,
          content: record.content ?? '',
          complete: record.complete,
        ),
    ];
    final seen = <String>{};
    files.retainWhere((file) => seen.add(file.path));
    files.sort((a, b) => a.path.compareTo(b.path));
    if (files.isEmpty) return;
    conversation.checkpoints.add(
      Checkpoint(
        id: uniqueId(),
        label: _checkpointLabel(mutating),
        messageIndex: _lastUserIndex(conversation),
        createdAt: DateTime.now(),
        files: files,
        workspaceSnapshot: mutating.any(_mayWriteAnywhere),
      ),
    );
    CheckpointService.prune(conversation);
  }

  Future<void> _runAgent(Conversation conversation) async {
    streaming = true;
    runStatus = 'Working';
    notifyListeners();

    final run = RunHandle();
    _run = run;
    final service = LlmService(settings);
    final runner = ToolRunner(settings.workspacePath);
    final client = service.clientFor(selectedModel);

    try {
      for (var step = 0; step < 14; step++) {
        if (run.cancelled) break;

        _compactIfNeeded(conversation);

        final assistant = ChatMessage(
          id: uniqueId(),
          role: ChatRole.assistant,
          modelLabel: selectedModel.label,
        );
        conversation.messages.add(assistant);
        final history = conversation.messages.sublist(
          0,
          conversation.messages.length - 1,
        );
        final textBuffer = StringBuffer();
        final thinkingBuffer = StringBuffer();
        final calls = <ToolCallRecord>[];
        var failed = false;

        notifyListeners();
        await for (final event in client.stream(
          model: selectedModel,
          history: history,
          systemPrompt: _systemPrompt(),
          tools: _toolSpecs(0),
        )) {
          if (run.cancelled) break;
          switch (event) {
            case LlmText(:final text):
              textBuffer.write(text);
              assistant.text = textBuffer.toString();
              runStatus = 'Streaming';
              _notifyThrottled();
            case LlmThinking(:final text):
              thinkingBuffer.write(text);
              assistant.thinking = thinkingBuffer.toString();
              _notifyThrottled();
            case LlmToolCall(:final id, :final name, :final args):
              calls.add(ToolCallRecord(id: id, name: name, args: args));
              _notifyThrottled();
            case LlmDone():
              break;
            case LlmFailure(:final message):
              failed = true;
              assistant.isError = true;
              assistant.text =
                  textBuffer.isEmpty ? message : '$textBuffer\n\n$message';
              runStatus = 'Error';
              break;
          }
        }

        assistant.toolCalls = calls;
        assistant.text = textBuffer.toString();
        if (failed) break;

        if (run.cancelled) break;
        if (calls.isEmpty) break;

        final mutating = mode == 'Plan'
            ? <ToolCallRecord>[]
            : calls.where(_isMutating).toList();
        final journal = ChangeJournal();
        List<CheckpointFile>? snapshot;
        if (settings.checkpointsEnabled && mutating.isNotEmpty) {
          if (mutating.any(_mayWriteAnywhere)) {
            snapshot = await CheckpointService.snapshotWorkspace(
              settings.workspacePath,
            );
            if (run.cancelled) break;
          }
          runner.journal = journal;
          _activeJournal = journal;
        }

        try {
          for (final call in calls) {
            if (run.cancelled) break;

            if (mode == 'Plan' && planModeBlocks(call.name)) {
              call.status = ToolStatus.denied;
              call.output = 'Plan mode is read-only.';
              conversation.messages.add(
                ChatMessage(
                  id: uniqueId(),
                  role: ChatRole.tool,
                  toolCallId: call.id,
                  toolName: call.name,
                  text: 'Plan mode is read-only. Present the change as a plan '
                      'for the user to approve by switching modes.',
                ),
              );
              notifyListeners();
              continue;
            }

            if (_needsApproval(call)) {
              runStatus = 'Waiting for approval';
              final completer = Completer<bool>();
              pendingApproval = PendingApproval(call.id, completer);
              notifyListeners();
              final approved = await completer.future;
              pendingApproval = null;
              if (!approved) {
                call.status = ToolStatus.denied;
                call.output = 'Denied by user.';
                conversation.messages.add(
                  ChatMessage(
                    id: uniqueId(),
                    role: ChatRole.tool,
                    toolCallId: call.id,
                    toolName: call.name,
                    text:
                        'The user denied this tool call. Do not retry it; ask how to proceed.',
                  ),
                );
                notifyListeners();
                continue;
              }
            }

            call.status = ToolStatus.running;
            runStatus = 'Running ${call.name}';
            notifyListeners();
            final stopwatch = Stopwatch()..start();
            final result = await _executeTool(call.name, call.args, 0, runner);
            stopwatch.stop();
            call
              ..duration = stopwatch.elapsed
              ..output = result.output
              ..diff = result.diff
              ..exitCode = result.exitCode
              ..status = result.failed ? ToolStatus.failed : ToolStatus.done;
            conversation.messages.add(
              ChatMessage(
                id: uniqueId(),
                role: ChatRole.tool,
                toolCallId: call.id,
                toolName: call.name,
                text: result.output,
              ),
            );
            notifyListeners();
          }
        } finally {
          await _recordCheckpoint(conversation, mutating, journal, snapshot);
          runner.journal = null;
          _activeJournal = null;
        }
        if (run.cancelled) break;

        runStatus = 'Working';
        notifyListeners();
      }
    } finally {
      streaming = false;
      if (runStatus != 'Error' && runStatus != 'Stopped') runStatus = 'Ready';
      conversation.updatedAt = DateTime.now();
      _persist();
      notifyListeners();
    }
  }

  void _notifyThrottled() {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastNotify < 55) return;
    _lastNotify = now;
    notifyListeners();
  }

  String _systemPrompt() {
    final workspace = settings.workspacePath.isEmpty
        ? Directory.current.path
        : settings.workspacePath;
    final mcpNames =
        mcp.servers.where((s) => s.ready).map((s) => s.config.name);
    final mcpLine = mcpNames.isEmpty
        ? 'No MCP servers are connected.'
        : 'Connected MCP servers: ${mcpNames.join(', ')}. Their tools are '
            'prefixed mcp__server__tool.';
    final rulesText = rules.isEmpty
        ? ''
        : '\nProject and user rules (follow these; they override defaults):\n'
            '${rules.compose()}\n';
    final modeLine = switch (mode) {
      'Plan' =>
        '\nYou are in Plan mode. Do not modify files or run commands that '
            'change the workspace. Investigate, then present a concrete plan '
            '(update_tasks can record the steps) and wait for the user to '
            'switch modes before executing it.\n',
      'Accept-edits' =>
        '\nYou are in Accept-edits mode. File writes and edits are applied '
            'without prompting; commands and MCP tools still need approval.\n',
      _ => '\nYou are in Agent mode: inspect, act, and verify with tools.\n',
    };
    return '''
You are Antigravity, an agentic coding assistant running inside a desktop app.

Workspace: $workspace

You can inspect and modify files, run shell commands, call MCP tools,
maintain a visible task list, and delegate independent investigations to
subagents. A subagent spawned with
kind "browser" drives a real Chromium tab (browser_open, browser_snapshot,
browser_click, browser_type, browser_eval, browser_screenshot); use it for web
research, local app checks, and anything that needs a rendered page.
Generated or edited files appear in the Artifacts panel.
$mcpLine
$rulesText$modeLine
Guidelines:
- Read a file before editing it. Prefer small, exact edits over full rewrites.
- Run commands when you need ground truth; never claim a command succeeded without the result.
- Tool calls may require user approval. If one is denied, adapt rather than repeating it.
- For multi-step work, call update_tasks early and keep the list current.
- When the user writes @path, read that file before answering.
- Use spawn_subagent for parallel, self-contained exploration; give each child a complete brief and expect a compact report. Do not delegate trivial work.
- For a web page, delegate to a browser subagent instead of guessing from memory; it reports the URL and page outline it actually saw.
- When a task produces a useful file, mention its workspace-relative path so it is easy to find in Artifacts.
- MCP tools may have side effects; read their descriptions before calling them.
- Answer in GitHub-flavored Markdown. Use fenced code blocks with language tags.
- Be concise and concrete. When you finish a task, summarize what changed.
''';
  }

  void _persist() {
    _persistDebounce.run(() {
      settingsStore.save();
      conversationStore.save();
    });
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _persistDebounce.dispose();
    unawaited(mcp.dispose());
    unawaited(closeBrowser());
    unawaited(closeTerminal());
    super.dispose();
  }
}

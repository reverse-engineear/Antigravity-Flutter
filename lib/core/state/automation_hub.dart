import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../services/agent_defs.dart';
import '../services/computer.dart';
import '../services/cost.dart';
import '../services/flags.dart';
import '../services/hooks.dart';
import '../services/imagegen.dart';
import '../services/inbox.dart';
import '../services/memory.dart';
import '../services/notebook.dart';
import '../services/notify.dart';
import '../services/permissions.dart';
import '../services/schedules.dart';
import '../services/skills.dart';
import '../services/storage.dart';
import '../services/tools.dart';
import '../services/websearch.dart';
import '../services/workflow.dart';

/// Owns every service that outlives a single turn and routes the automation
/// tool family to it. Keeping this out of the widget layer is what lets the
/// same behavior run in tests and in the agent loop.
class AutomationHub {
  final PermissionStore permissions = PermissionStore();
  final ScheduleStore schedules = ScheduleStore();
  final MemoryStore memory = MemoryStore();
  final InboxStore inbox = InboxStore();
  final AgentLibrary agents = AgentLibrary();
  final SkillLibrary skills = SkillLibrary();
  final TokenUsage usage = TokenUsage();

  /// Per-model totals so the Usage tab can price each model separately.
  final Map<String, TokenUsage> usageByModel = {};

  /// Per-day, per-model buckets (`YYYY-MM-DD` local date → model id → usage).
  /// Kept to the most recent [usageHistoryDays] days.
  final Map<String, Map<String, TokenUsage>> usageByDay = {};
  static const int usageHistoryDays = 60;

  /// Local calendar day key used by the daily usage buckets.
  static String usageDayKey(DateTime when) {
    final local = when.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-'
        '${two(local.day)}';
  }

  final DesktopNotifier notifier = DesktopNotifier();
  final ComputerDriver computer = createComputerDriver();
  FeatureFlags flags = FeatureFlags();

  final WebGateway web;
  final http.Client httpClient;

  /// Called after a mutation that should be persisted and mirrored in the UI.
  void Function()? onChanged;

  /// Set by the UI. Without a responder, a permission request is denied rather
  /// than silently granted.
  Future<bool> Function(String scope, String reason, bool persistent)?
  onPermissionRequest;

  AutomationHub({http.Client? client})
    : httpClient = client ?? http.Client(),
      web = WebGateway(client: client ?? http.Client());

  String workspace = '';

  /// Live-view state for the computer-use overlay: where the agent last put the
  /// pointer and the newest screenshot it took.
  ({int x, int y})? lastCursorPoint;
  DateTime? lastCursorAt;
  String? lastScreenshotPath;

  String get artifactsDir =>
      workspace.trim().isEmpty ? '' : '$workspace/.antigravity/artifacts';

  Future<HookRunner> hooksFor(String workspacePath) async {
    final runner = HookRunner(workspacePath);
    return runner;
  }

  // -------------------------------------------------------------------------
  // Persistence
  // -------------------------------------------------------------------------

  Future<void> load(Storage storage) async {
    permissions.load(await storage.readJson('permissions.json'));
    schedules.load(await storage.readJson('schedules.json'));
    memory.load(await storage.readJson('memory.json'));
    inbox.load(await storage.readJson('inbox.json'));
    agents.load(await storage.readJson('agents.json'));
    flags = FeatureFlags.fromJson(await storage.readJson('flags.json'));
    usage.reset();
    usageByModel.clear();
    usageByDay.clear();
    final storedUsage = await storage.readJson('usage.json');
    _applyUsage(usage, storedUsage);
    final models = storedUsage?['models'];
    if (models is Map) {
      for (final entry in models.entries) {
        final perModel = TokenUsage();
        _applyUsage(
          perModel,
          entry.value is Map
              ? (entry.value as Map).cast<String, dynamic>()
              : null,
        );
        usageByModel[entry.key.toString()] = perModel;
      }
    }
    final days = storedUsage?['days'];
    if (days is Map) {
      for (final day in days.entries) {
        if (day.value is! Map) continue;
        final bucket = <String, TokenUsage>{};
        for (final entry in (day.value as Map).entries) {
          if (entry.value is! Map) continue;
          final perModel = TokenUsage();
          _applyUsage(perModel, (entry.value as Map).cast<String, dynamic>());
          bucket[entry.key.toString()] = perModel;
        }
        if (bucket.isNotEmpty) {
          usageByDay[day.key.toString()] = bucket;
        }
      }
    }
    _pruneUsageDays();
  }

  void _pruneUsageDays() {
    if (usageByDay.length <= usageHistoryDays) return;
    final keys = usageByDay.keys.toList()..sort();
    final drop = keys.length - usageHistoryDays;
    for (var i = 0; i < drop; i++) {
      usageByDay.remove(keys[i]);
    }
  }

  void _applyUsage(TokenUsage target, Map<String, dynamic>? json) {
    final stored = TokenUsage.fromJson(json);
    target
      ..input = stored.input
      ..output = stored.output
      ..cached = stored.cached
      ..calls = stored.calls;
  }

  /// Records provider-reported tokens for one model and persists through the
  /// hub's change hook.
  void recordUsage(
    String modelId, {
    int input = 0,
    int output = 0,
    int cached = 0,
    DateTime? at,
  }) {
    if (input == 0 && output == 0 && cached == 0) return;
    usage.add(input: input, output: output, cached: cached);
    usageByModel
        .putIfAbsent(modelId, () => TokenUsage())
        .add(input: input, output: output, cached: cached);
    final day = usageDayKey(at ?? DateTime.now());
    usageByDay
        .putIfAbsent(day, () => {})
        .putIfAbsent(modelId, () => TokenUsage())
        .add(input: input, output: output, cached: cached);
    _pruneUsageDays();
    onChanged?.call();
  }

  void resetUsage() {
    usage.reset();
    usageByModel.clear();
    usageByDay.clear();
    onChanged?.call();
  }

  /// Total tokens for one local day, across every model.
  int tokensOnDay(String day) {
    final bucket = usageByDay[day];
    if (bucket == null) return 0;
    return bucket.values.fold<int>(0, (sum, usage) => sum + usage.total);
  }

  Future<void> save(Storage storage) async {
    await Future.wait([
      storage.writeJson('permissions.json', permissions.toJson()),
      storage.writeJson('schedules.json', schedules.toJson()),
      storage.writeJson('memory.json', memory.toJson()),
      storage.writeJson('inbox.json', inbox.toJson()),
      storage.writeJson('agents.json', agents.toJson()),
      storage.writeJson('flags.json', flags.toJson()),
      storage.writeJson('usage.json', {
        ...usage.toJson(),
        'models': {
          for (final entry in usageByModel.entries)
            entry.key: entry.value.toJson(),
        },
        'days': {
          for (final day in usageByDay.entries)
            day.key: {
              for (final entry in day.value.entries)
                entry.key: entry.value.toJson(),
            },
        },
      }),
    ]);
  }

  Future<void> discover(String workspacePath, {String? home}) async {
    workspace = workspacePath;
    final base = home ?? Platform.environment['HOME'] ?? '';
    await skills.discover([
      if (base.isNotEmpty) '$base/.antigravity/skills',
      if (workspacePath.isNotEmpty) '$workspacePath/.antigravity/skills',
    ]);
    await agents.discover([
      if (base.isNotEmpty) '$base/.antigravity/agents',
      if (workspacePath.isNotEmpty) '$workspacePath/.antigravity/agents',
    ]);
  }

  // -------------------------------------------------------------------------
  // Tool routing
  // -------------------------------------------------------------------------

  bool handles(String name) => const {
    'search_web',
    'read_url_content',
    'generate_image',
    'notebook_execution',
    'run_workflow',
    'define_subagent',
    'manage_subagents',
    'send_message',
    'schedule',
    'ask_permission',
    'list_permissions',
    'remember',
    'recall',
    'computer_status',
    'computer_screenshot',
    'computer_move',
    'computer_click',
    'computer_type',
    'computer_key',
  }.contains(name);

  /// Feature flag that gates each automation tool. `null` means always on.
  static const Map<String, String> _flagFor = {
    'search_web': 'web_search',
    'read_url_content': 'web_search',
    'generate_image': 'image_generation',
    'notebook_execution': 'notebook',
    'run_workflow': 'workflow',
    'schedule': 'schedules',
    'remember': 'memory',
    'recall': 'memory',
    'send_message': 'inbox',
    'computer_status': 'computer_use',
    'computer_screenshot': 'computer_use',
    'computer_move': 'computer_use',
    'computer_click': 'computer_use',
    'computer_type': 'computer_use',
    'computer_key': 'computer_use',
  };

  /// Whether the feature flag for [tool] is on, used when building tool specs.
  bool toolEnabled(String tool) {
    final flag = _flagFor[tool];
    return flag == null || flags.isEnabled(flag);
  }

  Future<ToolResult?> handle(
    String name,
    Map<String, dynamic> args, {
    required String workspacePath,
    required String modelId,
    String conversationId = '',
    int depth = 0,
  }) async {
    final flag = _flagFor[name];
    if (flag != null && !flags.isEnabled(flag)) {
      return ToolResult(
        '$name is disabled. Enable the "$flag" feature flag in Settings.',
        failed: true,
      );
    }
    switch (name) {
      case 'search_web':
        return _searchWeb(args);
      case 'read_url_content':
        return _readUrl(args);
      case 'generate_image':
        return _generateImage(args, modelId);
      case 'notebook_execution':
        return _notebook(args, workspacePath);
      case 'run_workflow':
        return _workflow(args, workspacePath);
      case 'define_subagent':
        return _defineSubagent(args);
      case 'manage_subagents':
        return _manageSubagents(args);
      case 'send_message':
        return _sendMessage(args);
      case 'schedule':
        return _schedule(args, conversationId);
      case 'ask_permission':
        return _askPermission(args);
      case 'list_permissions':
        return ToolResult(permissions.describe());
      case 'remember':
        return _remember(args);
      case 'recall':
        return _recall(args);
      case 'computer_status':
        return _computerStatus();
      case 'computer_screenshot':
        return _computerScreenshot();
      case 'computer_move':
        return _computerMove(args);
      case 'computer_click':
        return _computerClick(args);
      case 'computer_type':
        return _computerType(args);
      case 'computer_key':
        return _computerKey(args);
      default:
        return null;
    }
  }

  Future<ToolResult> _computerStatus() async {
    final available = await computer.available();
    return ToolResult(
      '${computer.platformName} · ${available ? 'ready' : 'unavailable'}. '
      '${available ? 'Screen capture and input are wired to the platform driver.' : 'Install the platform input/capture tools (xdotool + scrot on Linux) to enable computer use.'}',
    );
  }

  Future<ToolResult> _computerScreenshot() async {
    if (artifactsDir.isEmpty) {
      return ToolResult(
        'Set a workspace before capturing the screen.',
        failed: true,
      );
    }
    try {
      await Directory(artifactsDir).create(recursive: true);
      final stamp = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceAll(RegExp(r'[:.]'), '-')
          .substring(0, 19);
      final path = '$artifactsDir/$stamp-screen.png';
      await computer.screenshot(path);
      return ToolResult('Artifact: $path\nCaptured the desktop.');
    } catch (error) {
      return ToolResult('Screenshot failed: $error', failed: true);
    }
  }

  Future<ToolResult> _computerMove(Map<String, dynamic> args) async {
    final x = (args['x'] as num?)?.toInt();
    final y = (args['y'] as num?)?.toInt();
    if (x == null || y == null) {
      return ToolResult('computer_move needs x and y.', failed: true);
    }
    try {
      await computer.move(x, y);
      _markCursor(x, y);
      return ToolResult('Moved the pointer to $x,$y.');
    } catch (error) {
      return ToolResult('Move failed: $error', failed: true);
    }
  }

  Future<ToolResult> _computerClick(Map<String, dynamic> args) async {
    final x = (args['x'] as num?)?.toInt();
    final y = (args['y'] as num?)?.toInt();
    if (x == null || y == null) {
      return ToolResult('computer_click needs x and y.', failed: true);
    }
    try {
      await computer.click(x, y, button: args['button']?.toString() ?? 'left');
      _markCursor(x, y);
      return ToolResult('Clicked at $x,$y.');
    } catch (error) {
      return ToolResult('Click failed: $error', failed: true);
    }
  }

  void _markCursor(int x, int y) {
    lastCursorPoint = (x: x, y: y);
    lastCursorAt = DateTime.now();
    onChanged?.call();
  }

  Future<ToolResult> _computerType(Map<String, dynamic> args) async {
    final text = args['text']?.toString() ?? '';
    if (text.isEmpty) return ToolResult('No text to type.', failed: true);
    try {
      await computer.typeText(text);
      return ToolResult('Typed ${text.length} characters.');
    } catch (error) {
      return ToolResult('Typing failed: $error', failed: true);
    }
  }

  Future<ToolResult> _computerKey(Map<String, dynamic> args) async {
    final key = args['key']?.toString().trim() ?? '';
    if (key.isEmpty) return ToolResult('No key given.', failed: true);
    try {
      await computer.key(key);
      return ToolResult('Pressed $key.');
    } catch (error) {
      return ToolResult('Key press failed: $error', failed: true);
    }
  }

  Future<ToolResult> _searchWeb(Map<String, dynamic> args) async {
    final query = args['query']?.toString().trim() ?? '';
    if (query.isEmpty) return ToolResult('No search query.', failed: true);
    final limit = (args['limit'] as num?)?.toInt() ?? 8;
    try {
      final hits = await web.search(query, limit: limit.clamp(1, 20));
      if (hits.isEmpty) return ToolResult('No results for "$query".');
      return ToolResult(hits.map((h) => h.asLine).join('\n\n'));
    } catch (error) {
      return ToolResult('Search failed: $error', failed: true);
    }
  }

  Future<ToolResult> _readUrl(Map<String, dynamic> args) async {
    final url = args['url']?.toString().trim() ?? '';
    if (url.isEmpty) return ToolResult('No URL provided.', failed: true);
    try {
      final text = await web.read(
        url,
        maxChars: (args['max_chars'] as num?)?.toInt() ?? 24000,
      );
      return ToolResult(text);
    } catch (error) {
      return ToolResult('Could not read $url: $error', failed: true);
    }
  }

  Future<ToolResult> _generateImage(
    Map<String, dynamic> args,
    String modelId,
  ) async {
    final prompt = args['prompt']?.toString().trim() ?? '';
    if (prompt.isEmpty) return ToolResult('No image prompt.', failed: true);
    final generator = ImageGenerator(
      openAiKey: openAiKey,
      geminiKey: geminiKey,
      openAiBaseUrl: openAiBaseUrl,
      outputDir: artifactsDir,
      client: httpClient,
    );
    if (!generator.configured) {
      return ToolResult(
        'Image generation needs an OpenAI or Gemini API key in Settings.',
        failed: true,
      );
    }
    try {
      final image = await generator.generate(
        prompt,
        size: args['size']?.toString() ?? '1024x1024',
        label: args['label']?.toString() ?? 'image',
      );
      usage.add(input: estimateTokens(prompt), output: 0, cached: 0);
      return ToolResult('Saved image artifact: ${image.path}');
    } catch (error) {
      return ToolResult('Image generation failed: $error', failed: true);
    }
  }

  /// Supplied by AppState from the current settings before each dispatch.
  String openAiKey = '';
  String geminiKey = '';
  String openAiBaseUrl = 'https://api.openai.com/v1';

  Future<ToolResult> _notebook(
    Map<String, dynamic> args,
    String workspacePath,
  ) async {
    final path = args['path']?.toString() ?? '';
    if (path.isEmpty) return ToolResult('No notebook path.', failed: true);
    final runner = NotebookRunner(workspacePath);
    try {
      final run = await runner.runFile(
        path,
        maxCells: (args['max_cells'] as num?)?.toInt() ?? 40,
      );
      return ToolResult(
        '${run.summary}\n\n${run.output}',
        failed: run.exitCode != 0,
      );
    } catch (error) {
      return ToolResult('Notebook failed: $error', failed: true);
    }
  }

  Future<ToolResult> _workflow(
    Map<String, dynamic> args,
    String workspacePath,
  ) async {
    final code = args['code']?.toString() ?? '';
    if (code.trim().isEmpty) {
      return ToolResult('No workflow code.', failed: true);
    }
    final files = <String, String>{};
    final raw = args['files'];
    if (raw is Map) {
      raw.forEach((key, value) => files[key.toString()] = value.toString());
    }
    final seconds = (args['timeout_seconds'] as num?)?.toInt() ?? 90;
    final runner = WorkflowRunner(workspacePath);
    try {
      final result = await runner.run(
        code,
        files: files,
        timeout: Duration(seconds: seconds.clamp(1, 600)),
      );
      return ToolResult(
        '${result.timedOut ? 'Workflow timed out.' : 'Workflow finished.'} '
        'exit ${result.exitCode} · ${result.directory}\n\n${result.output}',
        failed: result.exitCode != 0,
      );
    } catch (error) {
      return ToolResult('Workflow failed: $error', failed: true);
    }
  }

  Future<ToolResult> _defineSubagent(Map<String, dynamic> args) async {
    final name = args['name']?.toString().trim() ?? '';
    final instructions = args['instructions']?.toString().trim() ?? '';
    if (name.isEmpty || instructions.isEmpty) {
      return ToolResult(
        'A subagent needs a name and instructions.',
        failed: true,
      );
    }
    final id = (args['id']?.toString().trim().isNotEmpty ?? false)
        ? args['id']!.toString().trim()
        : name
              .toLowerCase()
              .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
              .replaceAll(RegExp(r'^-+|-+$'), '');
    final tools = (args['tools'] as List? ?? const [])
        .map((e) => e.toString())
        .toList();
    agents.add(
      AgentDefinition(
        id: id,
        name: name,
        description: args['description']?.toString() ?? '',
        instructions: instructions,
        tools: tools,
      ),
    );
    return ToolResult(
      'Defined subagent "$id". spawn_subagent can now use kind "$id".',
    );
  }

  Future<ToolResult> _manageSubagents(Map<String, dynamic> args) async {
    final action = args['action']?.toString() ?? 'list';
    final id = args['id']?.toString() ?? '';
    switch (action) {
      case 'list':
        return ToolResult(agents.describe());
      case 'show':
        final def = agents.byId(id);
        if (def == null) return ToolResult('No agent "$id".', failed: true);
        return ToolResult(
          '${def.name} (${def.id})\n'
          'tools: ${def.tools.isEmpty ? 'all' : def.tools.join(', ')}\n\n'
          '${def.instructions}',
        );
      case 'delete':
        return agents.remove(id)
            ? ToolResult('Deleted agent "$id".')
            : ToolResult('No agent "$id".', failed: true);
      default:
        return ToolResult('Unknown action "$action".', failed: true);
    }
  }

  Future<ToolResult> _sendMessage(Map<String, dynamic> args) async {
    final title = args['title']?.toString().trim() ?? '';
    final body = args['body']?.toString() ?? '';
    final kind = args['kind']?.toString() ?? 'note';
    if (title.isEmpty) {
      return ToolResult('A message needs a title.', failed: true);
    }
    inbox.add(title: title, body: body, kind: kind, source: 'agent');
    final sent = await notifier.send(title, body);
    return ToolResult('Message delivered to the inbox. $sent');
  }

  Future<ToolResult> _schedule(
    Map<String, dynamic> args,
    String conversationId,
  ) async {
    final action = args['action']?.toString() ?? 'create';
    if (action == 'list') return ToolResult(schedules.describe());
    if (action == 'cancel') {
      final id = args['id']?.toString() ?? '';
      return schedules.remove(id)
          ? ToolResult('Cancelled $id.')
          : ToolResult('No schedule "$id".', failed: true);
    }
    final prompt = args['prompt']?.toString().trim() ?? '';
    final whenRaw = args['when']?.toString() ?? '';
    final when = parseWhen(whenRaw);
    if (prompt.isEmpty) {
      return ToolResult('A schedule needs a prompt.', failed: true);
    }
    if (when == null) {
      return ToolResult(
        'Could not understand when "$whenRaw". Use an ISO time or 10m/2h/3d.',
        failed: true,
      );
    }
    final item = schedules.add(
      prompt: prompt,
      when: when,
      title: args['title']?.toString() ?? '',
      recurrence: args['recurrence']?.toString() ?? 'once',
      conversationId: conversationId,
    );
    return ToolResult(
      'Scheduled ${item.id} for ${item.whenLabel} (${item.recurrence}).',
    );
  }

  Future<ToolResult> _askPermission(Map<String, dynamic> args) async {
    final scope = args['scope']?.toString().trim() ?? '';
    final reason = args['reason']?.toString().trim() ?? '';
    final persistent = args['persistent'] as bool? ?? true;
    if (scope.isEmpty) return ToolResult('No scope provided.', failed: true);
    final responder = onPermissionRequest;
    if (responder == null) {
      return ToolResult(
        'The user is not available to grant "$scope". Propose the change and '
        'continue without it.',
        failed: true,
      );
    }
    // The responder (the app's permission gate) records the chosen lifetime;
    // a custom responder that does not store grants still returns its answer.
    final allowed = await responder(scope, reason, persistent);
    return ToolResult(
      allowed
          ? 'Permission granted for $scope.'
          : 'Permission denied for $scope.',
      failed: !allowed,
    );
  }

  Future<ToolResult> _remember(Map<String, dynamic> args) async {
    final text = args['text']?.toString().trim() ?? '';
    if (text.isEmpty) return ToolResult('Nothing to remember.', failed: true);
    final tags = (args['tags'] as List? ?? const [])
        .map((e) => e.toString())
        .toList();
    final entry = memory.add(
      text,
      scope: args['scope']?.toString() ?? 'workspace',
      tags: tags,
      project: workspace,
    );
    return ToolResult('Remembered (${entry.id}).');
  }

  Future<ToolResult> _recall(Map<String, dynamic> args) async {
    final query = args['query']?.toString() ?? '';
    final hits = memory.search(
      query,
      limit: (args['limit'] as num?)?.toInt() ?? 6,
      project: workspace,
    );
    if (hits.isEmpty) return ToolResult('No relevant memories.');
    for (final hit in hits) {
      memory.touch(hit.entry.id);
    }
    return ToolResult(
      hits
          .map(
            (h) =>
                '- ${h.entry.text} [${MemoryStore.scopeLabel(h.entry.scope)}]',
          )
          .join('\n'),
    );
  }

  /// Memory and skills are injected into the system prompt; permissions and
  /// pending schedules are surfaced in the status bar instead.
  String promptContext(String prompt) {
    final buffer = StringBuffer();
    final recalled = memory.render(prompt, project: workspace);
    if (recalled.isNotEmpty) {
      buffer.writeln('Known facts:');
      buffer.writeln(recalled);
    }
    final skillText = skills.renderPrompt(prompt);
    if (skillText.isNotEmpty) {
      buffer.writeln();
      buffer.writeln(skillText);
    }
    return buffer.toString().trimRight();
  }
}

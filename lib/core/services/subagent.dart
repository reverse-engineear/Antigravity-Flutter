import '../models/models.dart';
import './llm.dart';
import './tools.dart';
import './worktrees.dart';

enum SubagentStatus { running, done, failed, cancelled }

enum SubagentKind { general, browser }

class SubagentTask {
  final String title;
  final String prompt;
  final SubagentKind kind;

  const SubagentTask({
    this.title = '',
    required this.prompt,
    this.kind = SubagentKind.general,
  });
}

/// A single delegated child run. The transcript is kept so the parent UI can
/// show what the child actually did, not just its final answer.
class SubagentRun {
  final String id;
  final String title;
  final String prompt;
  final SubagentKind kind;
  final String modelLabel;
  final String? conversationId;
  final DateTime startedAt;
  DateTime? finishedAt;
  SubagentStatus status;
  String output;
  String? error;
  int steps;
  final List<ChatMessage> transcript;

  /// Set when the child ran in an isolated git worktree awaiting review.
  SubagentWorktree? worktree;

  SubagentRun({
    required this.id,
    required this.title,
    required this.prompt,
    this.kind = SubagentKind.general,
    required this.modelLabel,
    this.conversationId,
    DateTime? startedAt,
    this.status = SubagentStatus.running,
    this.output = '',
    this.error,
    this.steps = 0,
    List<ChatMessage>? transcript,
  }) : startedAt = startedAt ?? DateTime.now(),
       transcript = transcript ?? [];

  Duration get elapsed => (finishedAt ?? DateTime.now()).difference(startedAt);

  String get statusLabel => switch (status) {
    SubagentStatus.running => 'running',
    SubagentStatus.done => 'done',
    SubagentStatus.failed => 'failed',
    SubagentStatus.cancelled => 'cancelled',
  };
}

typedef SubagentToolExecutor =
    Future<ToolResult> Function(String name, Map<String, dynamic> args);

/// Runs a bounded agent loop in a fresh context window. The parent supplies
/// the model, the tool catalogue and an executor, so child runs use exactly the
/// same workspace/MCP capabilities (minus nesting when the depth limit is hit).
class SubagentRunner {
  final AppSettings settings;
  final ModelInfo model;
  final SubagentToolExecutor execute;
  final List<ToolSpec> toolSpecs;
  final String workspace;
  final String rules;
  final String? conversationId;
  final int depth;
  final int maxSteps;
  final bool Function()? isCancelled;
  final void Function(SubagentRun run)? onUpdate;

  /// Optional shared map of `path -> agent title` used to detect two children
  /// writing the same file at the same time. It is advisory: the write still
  /// happens, but the child is told about the collision so the parent's report
  /// surfaces it instead of the change being silently lost.
  final Map<String, String>? writeRegistry;

  /// Reports provider token counts so the parent can price child runs too.
  final void Function(int input, int output, int cached)? onUsage;

  /// Test/host hook: lets a caller supply a preconfigured client (custom
  /// endpoint, injected HTTP client) instead of building one per run.
  final LlmClient Function(ModelInfo model)? clientFactory;

  SubagentRunner({
    required this.settings,
    required this.model,
    required this.execute,
    required this.toolSpecs,
    required this.workspace,
    this.rules = '',
    this.conversationId,
    this.depth = 1,
    this.maxSteps = 12,
    this.isCancelled,
    this.onUpdate,
    this.onUsage,
    this.writeRegistry,
    this.clientFactory,
  });

  Future<SubagentRun> run(SubagentTask task) async {
    final run = SubagentRun(
      id: uniqueId(),
      title: task.title.isEmpty ? _titleFrom(task.prompt) : task.title,
      prompt: task.prompt,
      kind: task.kind,
      modelLabel: model.label,
      conversationId: conversationId,
    );
    onUpdate?.call(run);

    final client =
        clientFactory?.call(model) ?? LlmService(settings).clientFor(model);
    final messages = <ChatMessage>[
      ChatMessage(id: uniqueId(), role: ChatRole.user, text: task.prompt),
    ];

    try {
      for (var step = 0; step < maxSteps; step++) {
        if (isCancelled?.call() ?? false) {
          run.status = SubagentStatus.cancelled;
          break;
        }
        _compact(messages);

        final assistant = ChatMessage(
          id: uniqueId(),
          role: ChatRole.assistant,
          modelLabel: model.label,
        );
        messages.add(assistant);
        run.transcript
          ..clear()
          ..addAll(messages);
        run.steps = step + 1;
        onUpdate?.call(run);

        final textBuffer = StringBuffer();
        final thinkingBuffer = StringBuffer();
        final calls = <ToolCallRecord>[];
        var failed = false;

        await for (final event in client.stream(
          model: model,
          history: messages.sublist(0, messages.length - 1),
          systemPrompt: systemPrompt(run),
          tools: toolSpecs,
        )) {
          if (isCancelled?.call() ?? false) break;
          switch (event) {
            case LlmText(:final text):
              textBuffer.write(text);
              assistant.text = textBuffer.toString();
              onUpdate?.call(run);
            case LlmThinking(:final text):
              thinkingBuffer.write(text);
              assistant.thinking = thinkingBuffer.toString();
              onUpdate?.call(run);
            case LlmToolCall(:final id, :final name, :final args):
              calls.add(ToolCallRecord(id: id, name: name, args: args));
              onUpdate?.call(run);
            case LlmUsage(:final input, :final output, :final cached):
              onUsage?.call(input, output, cached);
            case LlmDone():
              break;
            case LlmFailure(:final message):
              failed = true;
              assistant.isError = true;
              assistant.text = textBuffer.isEmpty
                  ? message
                  : '$textBuffer\n\n$message';
              run.error = message;
              run.output = textBuffer.isEmpty
                  ? message
                  : '$textBuffer\n\n$message';
              onUpdate?.call(run);
          }
        }

        assistant.toolCalls = calls;
        // Keep the provider's failure message instead of clearing the bubble.
        if (!failed) assistant.text = textBuffer.toString();
        if (failed) {
          run.status = SubagentStatus.failed;
          break;
        }
        if (isCancelled?.call() ?? false) {
          run.status = SubagentStatus.cancelled;
          break;
        }
        if (calls.isEmpty) {
          run.status = SubagentStatus.done;
          run.output = textBuffer.toString().trim();
          break;
        }

        for (final call in calls) {
          if (isCancelled?.call() ?? false) break;
          call.status = ToolStatus.running;
          onUpdate?.call(run);
          final stopwatch = Stopwatch()..start();
          var result = await execute(call.name, call.args);
          final conflict = _recordWrite(call, run);
          if (conflict != null) {
            result = ToolResult(
              '${result.output}\n\n$conflict',
              exitCode: result.exitCode,
              diff: result.diff,
            );
          }
          stopwatch.stop();
          call
            ..duration = stopwatch.elapsed
            ..output = result.output
            ..diff = result.diff
            ..exitCode = result.exitCode
            ..status = result.failed ? ToolStatus.failed : ToolStatus.done;
          messages.add(
            ChatMessage(
              id: uniqueId(),
              role: ChatRole.tool,
              toolCallId: call.id,
              toolName: call.name,
              text: _clipHistory(result.output),
            ),
          );
          run.transcript
            ..clear()
            ..addAll(messages);
          onUpdate?.call(run);
        }
      }

      if (run.status == SubagentStatus.running) {
        // Hit the step cap without a final answer.
        run.status = SubagentStatus.done;
        run.output = _lastAssistant(messages);
        if (run.output.isEmpty) {
          run.output =
              'Reached the $maxSteps-step limit without a final answer.';
        }
      }
    } catch (e) {
      run
        ..status = SubagentStatus.failed
        ..error = e.toString()
        ..output = 'Subagent failed: $e';
    } finally {
      run.finishedAt = DateTime.now();
      run.transcript
        ..clear()
        ..addAll(messages);
      onUpdate?.call(run);
    }
    return run;
  }

  Future<List<SubagentRun>> runAll(List<SubagentTask> tasks) async {
    if (tasks.isEmpty) return [];
    if (tasks.length == 1) return [await run(tasks.single)];
    return Future.wait(tasks.map(run));
  }

  static const Set<String> _writeTools = {'write_file', 'edit_file', 'sed'};

  /// Registers the path a child is about to write and returns a warning when
  /// another child already owns it in this wave.
  String? _recordWrite(ToolCallRecord call, SubagentRun run) {
    final registry = writeRegistry;
    if (registry == null || !_writeTools.contains(call.name)) return null;
    final path = (call.args['path'] ?? call.args['file'] ?? '')
        .toString()
        .trim();
    if (path.isEmpty) return null;
    final owner = registry[path];
    if (owner == null) {
      registry[path] = run.title;
      return null;
    }
    if (owner == run.title) return null;
    return '[conflict] $path is also being written by "$owner". Do not '
        'overwrite their work; report the collision to the parent agent.';
  }

  String systemPrompt(SubagentRun run) {
    final root = workspace.isEmpty ? '(not configured)' : workspace;
    final rulesText = rules.trim().isEmpty
        ? ''
        : '\nProject and user rules (follow these; they override defaults):\n'
              '${rules.trim()}\n';
    if (run.kind == SubagentKind.browser) {
      return '''
You are a browser subagent ("${run.title}") inside Antigravity. A parent agent
delegated one focused research or interaction task that needs a real web page.

Workspace: $root
$rulesText
Tools:
- browser_open(url) loads a page; browser_snapshot() returns URL, title and a
  DOM outline with ids, classes, ARIA labels, visible text and links.
- browser_click(selector), browser_type(selector, text, submit),
  browser_press(key) interact with the page.
- browser_eval(expression) reads values the outline does not expose.
- browser_screenshot(label) saves a PNG under .antigravity/artifacts/.
- browser_console() shows console messages and uncaught errors.
- read_file(path) can inspect local files the parent points you at.

Rules:
- Snapshot after every navigation or interaction before claiming a result.
- Use stable selectors (id, name, aria-label, data-*) and report the exact
  selector you used.
- Do not log in, submit payments, or send messages unless the task explicitly
  says to.
- Never invent page content: quote what snapshot/eval returned.
- Finish with a compact report: the pages visited, what you found or did, any
  artifact paths, and what is still unresolved.
''';
    }
    return '''
You are a subagent ("${run.title}") inside Antigravity, a desktop coding agent.
A parent agent delegated one focused task to you. You have your own context
window and the same workspace tools as the parent.

Workspace: $root
$rulesText
Rules:
- Work only on the delegated task. Do not ask questions; make reasonable
  assumptions and state them in your report.
- Inspect files before editing. Keep edits small and exact.
- Never claim a command succeeded without its result.
- ${depth >= settings.maxSubagentDepth ? 'You cannot delegate further.' : 'Delegate further only if a subtask is genuinely independent.'}
- Finish with a compact report for the parent: what you found or changed,
  exact file paths, command results, and anything still unresolved.
''';
  }

  void _compact(List<ChatMessage> messages) {
    final budget = model.maxTokensUntilCompaction;
    if (budget <= 0) return;
    while (_estimate(messages) > budget && messages.length > 4) {
      messages.removeAt(1);
    }
  }

  int _estimate(List<ChatMessage> messages) {
    var chars = 0;
    for (final message in messages) {
      chars += message.text.length;
      for (final call in message.toolCalls) {
        chars += call.summary.length;
      }
    }
    return (chars / 4).round();
  }

  String _clipHistory(String text) =>
      text.length <= 16000 ? text : '${text.substring(0, 16000)}\n… truncated';

  String _lastAssistant(List<ChatMessage> messages) {
    for (final message in messages.reversed) {
      if (message.role == ChatRole.assistant &&
          message.text.trim().isNotEmpty) {
        return message.text.trim();
      }
    }
    return '';
  }

  String _titleFrom(String prompt) {
    final firstLine = prompt.trim().split('\n').first;
    return firstLine.length > 46 ? '${firstLine.substring(0, 46)}…' : firstLine;
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'workspace_fs.dart';

/// Everything the pipeline needs from a model: a system prompt and a user
/// prompt in, one assistant message out. The app wires this to `LlmService`;
/// tests wire it to a script.
typedef CompletionFn = Future<String> Function(String system, String user);

/// Stages of the development pipeline, in execution order. Generation tasks are
/// delegated to parallel workers, which is recorded as [delegation].
enum PipelineStage {
  requirements,
  architecture,
  decomposition,
  delegation,
  dependencies,
  build,
  tests,
  diagnosis,
  fix,
  verification,
  delivery,
}

enum PipelineStatus { verified, failed, blocked, cancelled }

class PipelineConfig {
  /// Build/fix rounds attempted before the run gives up.
  final int maxFixIterations;

  /// Per-command wall clock budget.
  final Duration commandTimeout;

  /// Upper bound on generated tasks (each is one model round trip).
  final int maxTasks;

  /// Concurrent generation workers. They write to disjoint paths.
  final int parallelTasks;

  /// Files larger than this are not read back into a repair prompt.
  final int maxFileBytes;

  /// Files attached to a repair prompt.
  final int maxContextFiles;

  /// Characters of command output forwarded to the model.
  final int maxOutputChars;

  const PipelineConfig({
    this.maxFixIterations = 6,
    this.commandTimeout = const Duration(minutes: 10),
    this.maxTasks = 8,
    this.parallelTasks = 3,
    this.maxFileBytes = 300 * 1024,
    this.maxContextFiles = 4,
    this.maxOutputChars = 24000,
  });
}

class DevRequest {
  final String title;
  final String brief;

  /// `flutter`, `node`, `python`, `android` or `auto`.
  final String platform;

  /// Optional command that proves the app actually runs, plus a string its
  /// output must contain.
  final String smokeCommand;
  final String smokeExpect;

  const DevRequest({
    required this.title,
    required this.brief,
    this.platform = 'auto',
    this.smokeCommand = '',
    this.smokeExpect = '',
  });
}

class CommandRecord {
  final String command;
  final int exitCode;
  final int durationMs;
  final String output;

  const CommandRecord({
    required this.command,
    required this.exitCode,
    required this.durationMs,
    required this.output,
  });

  bool get ok => exitCode == 0;
}

class PipelineStageResult {
  final PipelineStage stage;
  final String title;
  final bool ok;
  final int durationMs;
  final String summary;
  final List<CommandRecord> commands;

  const PipelineStageResult({
    required this.stage,
    required this.title,
    required this.ok,
    required this.durationMs,
    required this.summary,
    this.commands = const [],
  });
}

class DevTask {
  final String id;
  final String title;
  final String instructions;
  final List<String> files;
  final List<String> dependsOn;

  const DevTask({
    required this.id,
    required this.title,
    required this.instructions,
    required this.files,
    this.dependsOn = const [],
  });
}

class DevPlan {
  final String summary;
  final String stack;
  final List<String> layout;
  final List<DevTask> tasks;
  final String installCommand;
  final String buildCommand;
  final String testCommand;
  final String runCommand;

  const DevPlan({
    required this.summary,
    required this.stack,
    required this.layout,
    required this.tasks,
    this.installCommand = '',
    this.buildCommand = '',
    this.testCommand = '',
    this.runCommand = '',
  });

  DevPlan copyWith({
    String? installCommand,
    String? buildCommand,
    String? testCommand,
    String? runCommand,
  }) =>
      DevPlan(
        summary: summary,
        stack: stack,
        layout: layout,
        tasks: tasks,
        installCommand: installCommand ?? this.installCommand,
        buildCommand: buildCommand ?? this.buildCommand,
        testCommand: testCommand ?? this.testCommand,
        runCommand: runCommand ?? this.runCommand,
      );
}

/// One compiler or test error, normalised across toolchains.
class BuildDiagnostic {
  final String tool;
  final String file;
  final int line;
  final String message;
  final String raw;

  const BuildDiagnostic({
    required this.tool,
    required this.file,
    required this.line,
    required this.message,
    required this.raw,
  });

  /// Stable across line shifts, so the pipeline can tell whether an attempt
  /// made progress.
  String get signature => '$tool|$file|${message.trim().toLowerCase()}';

  Map<String, dynamic> toJson() => {
        'tool': tool,
        'file': file,
        'line': line,
        'message': message,
      };
}

class FixAttempt {
  final int index;
  final List<BuildDiagnostic> diagnostics;
  final List<String> patches;
  final String explanation;
  final int exitCode;

  const FixAttempt({
    required this.index,
    required this.diagnostics,
    required this.patches,
    required this.explanation,
    required this.exitCode,
  });

  Map<String, dynamic> toJson() => {
        'index': index,
        'explanation': explanation,
        'patches': patches,
        'exit': exitCode,
        'diagnostics': diagnostics.map((d) => d.toJson()).toList(),
      };
}

class PipelineReport {
  final String id;
  final DevRequest request;
  final DevPlan plan;
  final List<PipelineStageResult> stages;
  final List<FixAttempt> fixes;
  final PipelineStatus status;
  final String reason;
  final List<String> artifacts;
  final DateTime startedAt;
  final DateTime finishedAt;

  const PipelineReport({
    required this.id,
    required this.request,
    required this.plan,
    required this.stages,
    required this.fixes,
    required this.status,
    required this.reason,
    required this.artifacts,
    required this.startedAt,
    required this.finishedAt,
  });

  Duration get elapsed => finishedAt.difference(startedAt);

  bool get verified => status == PipelineStatus.verified;

  Map<String, dynamic> toJson() => {
        'id': id,
        'status': status.name,
        'reason': reason,
        'request': {
          'title': request.title,
          'brief': request.brief,
          'platform': request.platform,
        },
        'plan': {
          'stack': plan.stack,
          'summary': plan.summary,
          'tasks': [
            for (final t in plan.tasks)
              {'id': t.id, 'files': t.files, 'depends_on': t.dependsOn},
          ],
          'install': plan.installCommand,
          'build': plan.buildCommand,
          'test': plan.testCommand,
          'run': plan.runCommand,
        },
        'elapsed_ms': elapsed.inMilliseconds,
        'stages': [
          for (final s in stages)
            {
              'stage': s.stage.name,
              'title': s.title,
              'ok': s.ok,
              'duration_ms': s.durationMs,
              'summary': s.summary,
              'commands': [
                for (final c in s.commands)
                  {
                    'command': c.command,
                    'exit': c.exitCode,
                    'duration_ms': c.durationMs,
                  },
              ],
            },
        ],
        'fixes': fixes.map((f) => f.toJson()).toList(),
        'artifacts': artifacts,
      };

  /// Human-readable stage-by-stage record, written into the workspace at the
  /// end of every run.
  String toMarkdown() {
    final buffer = StringBuffer()
      ..writeln('# ${request.title}')
      ..writeln()
      ..writeln('- Status: **${status.name}**')
      ..writeln('- Platform: ${request.platform}')
      ..writeln('- Elapsed: ${(elapsed.inMilliseconds / 1000).toStringAsFixed(1)}s')
      ..writeln('- Reason: $reason')
      ..writeln()
      ..writeln('## Stack')
      ..writeln()
      ..writeln(plan.stack)
      ..writeln()
      ..writeln('## Stages')
      ..writeln()
      ..writeln('| Stage | Result | Time | Summary |')
      ..writeln('| --- | --- | --- | --- |');
    for (final stage in stages) {
      buffer.writeln(
        '| ${stage.title} | ${stage.ok ? 'ok' : 'failed'} | '
        '${(stage.durationMs / 1000).toStringAsFixed(1)}s | '
        '${stage.summary.replaceAll('|', '/').replaceAll('\n', ' ')} |',
      );
    }
    if (fixes.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('## Repair attempts')
        ..writeln();
      for (final fix in fixes) {
        buffer.writeln(
          '${fix.index}. exit ${fix.exitCode} · '
          '${fix.patches.length} file(s): ${fix.patches.join(', ')}',
        );
        if (fix.explanation.trim().isNotEmpty) {
          buffer.writeln('   - ${fix.explanation.trim()}');
        }
      }
    }
    if (artifacts.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('## Artifacts')
        ..writeln();
      for (final artifact in artifacts) {
        buffer.writeln('- `$artifact`');
      }
    }
    return buffer.toString();
  }
}

/// Pulls a JSON object out of a model reply: tolerates code fences, leading
/// prose and trailing commentary. Returns null when no balanced object exists.
Map<String, dynamic>? extractJsonObject(String text) {
  var body = text.trim();
  final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(body);
  if (fence != null) body = fence.group(1)!.trim();
  var start = body.indexOf('{');
  while (start != -1) {
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = start; i < body.length; i++) {
      final ch = body[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) {
          try {
            final decoded = jsonDecode(body.substring(start, i + 1));
            if (decoded is Map<String, dynamic>) return decoded;
            if (decoded is Map) return Map<String, dynamic>.from(decoded);
          } catch (_) {
            break;
          }
        }
      }
    }
    start = body.indexOf('{', start + 1);
  }
  return null;
}

/// Orders tasks so a task always follows the tasks it depends on. Cycles are
/// broken by releasing the offending task, which keeps a run moving instead of
/// deadlocking on a bad plan.
List<DevTask> topologicalOrder(List<DevTask> tasks) {
  final byId = {for (final t in tasks) t.id: t};
  final deps = <String, Set<String>>{
    for (final t in tasks) t.id: <String>{},
  };
  for (final t in tasks) {
    for (final dep in t.dependsOn) {
      if (byId.containsKey(dep) && dep != t.id) deps[t.id]!.add(dep);
    }
  }
  final ordered = <DevTask>[];
  final remaining = tasks.toList();
  final done = <String>{};
  while (remaining.isNotEmpty) {
    var progressed = false;
    for (final task in remaining.toList()) {
      if (deps[task.id]!.every(done.contains)) {
        ordered.add(task);
        done.add(task.id);
        remaining.remove(task);
        progressed = true;
      }
    }
    if (!progressed) {
      // Cycle: release the first remaining task and continue.
      final task = remaining.removeAt(0);
      deps[task.id] = <String>{};
      ordered.add(task);
      done.add(task.id);
    }
  }
  return ordered;
}

String? _fileBefore(List<String> lines, int index) {
  for (var i = index - 1; i >= 0 && i >= index - 3; i--) {
    final match = RegExp(r'^\s*([^\s:]+\.(?:tsx?|jsx?|dart|js))$')
        .firstMatch(lines[i]);
    if (match != null) return match.group(1);
  }
  return null;
}

String? _stackFrameFile(List<String> lines, int index) {
  for (var i = index + 1; i < lines.length && i <= index + 6; i++) {
    final paren = RegExp(r'\(([^\s()]+\.(?:js|mjs|cjs|ts|tsx)):\d+:\d+\)')
        .firstMatch(lines[i]);
    if (paren != null) return paren.group(1);
    final at = RegExp(r'at (?:.*\()?/?([^\s:()]+\.(?:js|mjs|cjs|ts|tsx)):\d+')
        .firstMatch(lines[i]);
    if (at != null) return at.group(1);
  }
  return null;
}

String? _pyFileBefore(List<String> lines, int index) {
  for (var i = index; i >= 0 && i >= index - 4; i--) {
    final match = RegExp(r'File "([^"]+)", line (\d+)').firstMatch(lines[i]);
    if (match != null) return match.group(1);
  }
  return null;
}

/// Normalises compiler and test output into diagnostics.
List<BuildDiagnostic> parseDiagnostics(String tool, String output) {
  final diagnostics = <BuildDiagnostic>[];
  final seen = <String>{};
  void add(String file, int line, String message, String raw) {
    final clean = message.trim();
    if (clean.isEmpty) return;
    if (!seen.add('$file:$line:$clean')) return;
    diagnostics.add(
      BuildDiagnostic(
        tool: tool,
        file: file,
        line: line,
        message: clean,
        raw: raw.trim(),
      ),
    );
  }

  final lines = const LineSplitter().convert(output);
  final consumed = <int>{};
  for (var i = 0; i < lines.length; i++) {
    if (consumed.contains(i)) continue;
    final line = lines[i];

    // Dart / Flutter: lib/foo.dart:12:5: Error: message
    final dart = RegExp(
      r'^\s*((?:[A-Za-z]:)?[^\s:]+\.dart):(\d+):(\d+):\s*(?:Error|Warning):\s*(.*)$',
    ).firstMatch(line);
    if (dart != null) {
      add(dart.group(1)!, int.parse(dart.group(2)!), dart.group(4)!, line);
      continue;
    }

    // TypeScript pretty: src/App.tsx:12:3 - error TS2339: message
    final ts = RegExp(
      r'^\s*([^\s:]+\.(?:tsx?|jsx?)):(\d+):(\d+)\s+-\s+error\s+(TS\d+)?:?\s*(.*)$',
    ).firstMatch(line);
    if (ts != null) {
      add(ts.group(1)!, int.parse(ts.group(2)!),
          '${ts.group(4) ?? ''} ${ts.group(5)!}'.trim(), line);
      continue;
    }
    // TypeScript classic: src/App.tsx(12,3): error TS2339: message
    final tsParen = RegExp(
      r'^\s*([^\s(]+\.(?:tsx?|jsx?|vue|svelte))\((\d+),(\d+)\):\s*error\s+(TS\d+)?:?\s*(.*)$',
    ).firstMatch(line);
    if (tsParen != null) {
      add(tsParen.group(1)!, int.parse(tsParen.group(2)!),
          '${tsParen.group(4) ?? ''} ${tsParen.group(5)!}'.trim(), line);
      continue;
    }
    final tsLoose = RegExp(r'error TS\d+:\s*(.*)$').firstMatch(line);
    if (tsLoose != null) {
      add(_fileBefore(lines, i) ?? '<project>', 0, tsLoose.group(1)!, line);
      continue;
    }

    // Python: File "app.py", line 12, in <module> followed by the exception.
    final py = RegExp(r'^\s*File "([^"]+)", line (\d+)').firstMatch(line);
    if (py != null) {
      var detail = '';
      var detailLine = -1;
      for (var j = i + 1; j < lines.length && j <= i + 8; j++) {
        final trimmed = lines[j].trim();
        if (trimmed.isEmpty) continue;
        if (RegExp(r'^[\w.]*(Error|Exception|Interrupt)\b').hasMatch(trimmed)) {
          detail = trimmed;
          detailLine = j;
          break;
        }
      }
      if (detail.isEmpty) {
        var j = i + 1;
        while (j < lines.length && lines[j].trim().isEmpty) {
          j++;
        }
        detail = j < lines.length ? lines[j].trim() : 'Python error';
      }
      if (detailLine != -1) consumed.add(detailLine);
      add(py.group(1)!, int.parse(py.group(2)!), detail, line);
      continue;
    }
    final pyLast = RegExp(r'^\s*(\w+(?:Error|Exception)):\s*(.*)$').firstMatch(line);
    if (pyLast != null) {
      add(_pyFileBefore(lines, i) ?? '<project>', 0,
          '${pyLast.group(1)}: ${pyLast.group(2)}', line);
      continue;
    }

    // javac: Main.java:12: error: message
    final javac = RegExp(r'^\s*([^\s:]+\.java):(\d+):\s*error:\s*(.*)$')
        .firstMatch(line);
    if (javac != null) {
      add(javac.group(1)!, int.parse(javac.group(2)!), javac.group(3)!, line);
      continue;
    }

    // Node runtime failures, with the stack frame that points at the file.
    final node = RegExp(
      r'^\s*(?:Uncaught\s+)?(?:Error|TypeError|SyntaxError|ReferenceError|RangeError):\s*(.+)$',
    ).firstMatch(line);
    if (node != null) {
      add(_stackFrameFile(lines, i) ?? '<project>', 0, node.group(1)!, line);
      continue;
    }
    if (line.contains('Cannot find module')) {
      add(_stackFrameFile(lines, i) ?? '<project>', 0, line.trim(), line);
      continue;
    }

    // Test runners.
    final fail = RegExp(r'^\s*FAIL\s+(\S+)\s*$').firstMatch(line);
    if (fail != null) {
      add(fail.group(1)!, 0, 'Test suite failed', line);
      continue;
    }
    final vitest = RegExp(r'^\s*(?:×|✗|✕)\s+(.+)$').firstMatch(line);
    if (vitest != null) {
      add('<tests>', 0, vitest.group(1)!.trim(), line);
      continue;
    }
  }

  // A non-zero exit with no parsable diagnostic still gives the model the raw
  // text instead of an empty report.
  if (diagnostics.isEmpty) {
    final firstError =
        RegExp(r'(?:^|\n)\s*(?:[A-Za-z]*Error|error)\b[^\n]*').firstMatch(output);
    if (firstError != null) {
      diagnostics.add(
        BuildDiagnostic(
          tool: tool,
          file: '<project>',
          line: 0,
          message: firstError.group(0)!.trim(),
          raw: firstError.group(0)!.trim(),
        ),
      );
    }
  }
  return diagnostics;
}

String diagnosticsSignature(List<BuildDiagnostic> diagnostics) {
  final keys = diagnostics.map((d) => d.signature).toList()..sort();
  return md5.convert(utf8.encode(keys.join('\n'))).toString();
}

class PipelineEvent {
  final PipelineStage stage;
  final String message;
  final bool ok;

  const PipelineEvent(this.stage, this.message, {this.ok = true});
}

class _Outcome {
  final bool ok;
  final String summary;
  final List<CommandRecord> commands;

  const _Outcome(this.ok, this.summary, [this.commands = const []]);
}

/// Runs requirement analysis → architecture → task graph → code generation →
/// dependency install → build → tests → repair → verification → delivery
/// against a real workspace, with real commands.
class DevPipeline {
  final WorkspaceFs fs;
  final CompletionFn complete;
  final PipelineConfig config;
  final void Function(PipelineEvent event)? onEvent;

  DevPipeline({
    required this.fs,
    required this.complete,
    this.config = const PipelineConfig(),
    this.onEvent,
  });

  final List<PipelineStageResult> _stages = [];
  final List<FixAttempt> _fixes = [];
  final Map<String, String> _written = {};
  final List<String> _commandsRun = [];
  List<String> _pendingPatchPaths = [];
  String _lastSignature = '';
  int _stagnantRounds = 0;

  bool _cancelled = false;
  bool Function()? _isCancelled;

  void cancel() => _cancelled = true;

  bool get cancelled => _cancelled;

  bool _stop() {
    if (_cancelled) return true;
    if (_isCancelled?.call() ?? false) {
      _cancelled = true;
      return true;
    }
    return false;
  }

  void _emit(PipelineStage stage, String message, {bool ok = true}) =>
      onEvent?.call(PipelineEvent(stage, message, ok: ok));

  Future<PipelineStageResult> _stage(
    PipelineStage stage,
    String title,
    Future<_Outcome> Function() body,
  ) async {
    final started = DateTime.now();
    _emit(stage, 'Started: $title');
    _Outcome outcome;
    try {
      outcome = await body();
    } catch (error) {
      outcome = _Outcome(false, 'Stage failed: $error');
    }
    final result = PipelineStageResult(
      stage: stage,
      title: title,
      ok: outcome.ok && !_cancelled,
      durationMs: DateTime.now().difference(started).inMilliseconds,
      summary: outcome.summary,
      commands: outcome.commands,
    );
    _stages.add(result);
    _emit(stage, '${outcome.ok ? 'Done' : 'Failed'}: $title', ok: outcome.ok);
    return result;
  }

  Future<CommandRecord> _exec(
    String command, {
    PipelineStage stage = PipelineStage.build,
    Duration? timeout,
  }) async {
    final started = DateTime.now();
    final result = await fs.run(
      command,
      timeout: timeout ?? config.commandTimeout,
    );
    final record = CommandRecord(
      command: command,
      exitCode: result.exitCode,
      durationMs: DateTime.now().difference(started).inMilliseconds,
      output: result.output,
    );
    _commandsRun.add(command);
    _emit(
      stage,
      '\$ $command → exit ${record.exitCode}',
      ok: record.ok,
    );
    return record;
  }

  /// Records a stage result for one command, so rebuilds show up in the report
  /// instead of only the first build.
  Future<CommandRecord> _commandStage(
    PipelineStage stage,
    String title,
    String command, {
    Duration? timeout,
  }) async {
    if (command.trim().isEmpty) {
      _stages.add(
        PipelineStageResult(
          stage: stage,
          title: title,
          ok: true,
          durationMs: 0,
          summary: 'No command configured; skipped.',
        ),
      );
      return const CommandRecord(
        command: '',
        exitCode: 0,
        durationMs: 0,
        output: '',
      );
    }
    late CommandRecord record;
    await _stage(stage, title, () async {
      record = await _exec(command, stage: stage, timeout: timeout);
      return _Outcome(
        record.ok,
        record.ok
            ? 'Completed in ${(record.durationMs / 1000).toStringAsFixed(1)}s'
            : _firstLine(record.output, fallback: 'Exit ${record.exitCode}'),
        [record],
      );
    });
    return record;
  }

  Future<Map<String, dynamic>?> _askJson(
    String system,
    String user, {
    bool repaired = false,
  }) async {
    String answer;
    try {
      answer = await complete(system, user);
    } catch (error) {
      return null;
    }
    final decoded = extractJsonObject(answer);
    if (decoded != null) return decoded;
    if (repaired) return null;
    final retry = await complete(
      system,
      '$user\n\nYour previous reply was not valid JSON. Reply with the JSON '
          'object only — no prose, no markdown fences.',
    );
    return extractJsonObject(retry);
  }

  Future<PipelineReport> run(
    DevRequest request, {
    bool Function()? isCancelled,
  }) async {
    _isCancelled = isCancelled;
    final startedAt = DateTime.now();
    final id = 'pipe_${startedAt.millisecondsSinceEpoch}';
    var status = PipelineStatus.failed;
    var reason = 'Pipeline stopped before verification.';
    var artifacts = <String>[];

    // 1. Requirements.
    final requirements = await _stage(
      PipelineStage.requirements,
      'Requirement analysis',
      () => _requirements(request),
    );
    if (requirements.ok == false || _stop()) {
      final cancelled = _cancelled;
      return _finish(
        id,
        request,
        _fallbackPlan(request),
        cancelled ? PipelineStatus.cancelled : PipelineStatus.failed,
        cancelled
            ? 'Cancelled during requirement analysis.'
            : requirements.summary,
        artifacts,
        startedAt,
      );
    }

    // 2 + 3. Architecture and task decomposition, in one model round trip.
    late DevPlan plan;
    final architecture = await _stage(
      PipelineStage.architecture,
      'Architecture planning',
      () async {
        final result = await _design(request, requirements.summary);
        plan = result;
        return _Outcome(
          true,
          '${result.tasks.length} tasks · ${result.stack}',
        );
      },
    );
    if (!architecture.ok) plan = _fallbackPlan(request);

    final decomposition = await _stage(
      PipelineStage.decomposition,
      'Task decomposition',
      () async {
        final ordered = topologicalOrder(plan.tasks);
        if (ordered.isEmpty) {
          return const _Outcome(false, 'The plan produced no tasks.');
        }
        plan = DevPlan(
          summary: plan.summary,
          stack: plan.stack,
          layout: plan.layout,
          tasks: ordered,
          installCommand: plan.installCommand,
          buildCommand: plan.buildCommand,
          testCommand: plan.testCommand,
          runCommand: plan.runCommand,
        );
        return _Outcome(
          true,
          ordered
              .map((t) => '${t.id} (${t.files.length} files)')
              .join(' → '),
        );
      },
    );
    if (!decomposition.ok) {
      return _finish(id, request, plan, status, decomposition.summary, artifacts,
          startedAt);
    }

    // 4. Delegation + generation.
    final generation = await _stage(
      PipelineStage.delegation,
      'Agent delegation and code generation',
      () => _generate(plan),
    );
    if (!generation.ok) {
      return _finish(id, request, plan, status, generation.summary, artifacts,
          startedAt);
    }

    // Commands are authoritative after the files exist: manifests beat the
    // model's guesses.
    plan = await _resolveCommands(plan);

    // 5. Dependencies.
    var install = const CommandRecord(
      command: '',
      exitCode: 0,
      durationMs: 0,
      output: '',
    );
    if (plan.installCommand.trim().isNotEmpty) {
      final deps = await _stage(
        PipelineStage.dependencies,
        'Dependency installation',
        () async {
          install = await _exec(
            plan.installCommand,
            stage: PipelineStage.dependencies,
          );
          return _Outcome(
            install.ok,
            install.ok
                ? 'Installed in ${(install.durationMs / 1000).toStringAsFixed(1)}s'
                : 'Install failed (exit ${install.exitCode})',
            [install],
          );
        },
      );
      if (_stop()) {
        return _finish(id, request, plan, PipelineStatus.cancelled,
            'Cancelled during dependency installation.', artifacts, startedAt);
      }
      if (!deps.ok) {
        // Keep going: the build usually reports the same missing dependency in
        // a form the repair loop can act on.
        _emit(PipelineStage.dependencies, deps.summary, ok: false);
      }
    }

    // 6. Build, 7. Tests.
    var build = await _commandStage(
      PipelineStage.build,
      'Build execution',
      plan.buildCommand,
    );
    var tests = await _commandStage(
      PipelineStage.tests,
      'Automated testing',
      plan.testCommand,
    );

    // 8-10. Diagnose, fix, rebuild.
    var attempt = 0;
    while ((!build.ok || !tests.ok) && attempt < config.maxFixIterations) {
      if (_stop()) break;
      attempt++;

      late List<BuildDiagnostic> diagnostics;
      final diagnosis = await _stage(
        PipelineStage.diagnosis,
        'Error analysis',
        () async {
          diagnostics = parseDiagnostics(
            _toolFor(plan),
            '${build.output}\n${tests.output}',
          );
          if (diagnostics.isEmpty) {
            return _Outcome(false, 'No actionable diagnostics in the output.');
          }
          final signature = diagnosticsSignature(diagnostics);
          _stagnantRounds =
              signature == _lastSignature ? _stagnantRounds + 1 : 0;
          _lastSignature = signature;
          return _Outcome(
            true,
            '${diagnostics.length} diagnostic(s), '
            '${diagnostics.map((d) => d.file).toSet().length} file(s)',
          );
        },
      );
      if (!diagnosis.ok) {
        reason = diagnosis.summary;
        break;
      }
      if (_stagnantRounds >= 2) {
        status = PipelineStatus.blocked;
        reason = 'The same failure persisted across attempts; stopping to '
            'avoid a repair loop.';
        _emit(PipelineStage.diagnosis, reason, ok: false);
        break;
      }

      _pendingPatchPaths = <String>[];
      final fix = await _stage(
        PipelineStage.fix,
        'Repair attempt $attempt',
        () => _repair(plan, diagnostics),
      );
      if (!fix.ok) {
        reason = fix.summary;
        break;
      }

      if (_written.keys.any(_invalidateInstall)) {
        install = await _exec(
          plan.installCommand,
          stage: PipelineStage.dependencies,
        );
      }
      build = await _commandStage(
        PipelineStage.build,
        'Rebuild after repair $attempt',
        plan.buildCommand,
      );
      tests = await _commandStage(
        PipelineStage.tests,
        'Tests after repair $attempt',
        plan.testCommand,
      );
      _fixes.add(
        FixAttempt(
          index: attempt,
          diagnostics: diagnostics,
          patches: List.unmodifiable(_pendingPatchPaths),
          explanation: fix.summary,
          exitCode: build.exitCode,
        ),
      );
    }

    // 11. Verification.
    final verified = build.ok && tests.ok;
    final verification = await _stage(
      PipelineStage.verification,
      'Final verification',
      () async => _verify(request, plan, build, tests),
    );

    if (_stop()) {
      status = PipelineStatus.cancelled;
      reason = 'Cancelled.';
    } else if (verified && verification.ok) {
      status = PipelineStatus.verified;
      reason = 'Build and tests pass; smoke check satisfied.';
      artifacts = await _collectArtifacts(plan);
    } else if (status != PipelineStatus.blocked) {
      status = PipelineStatus.failed;
      reason = !verified
          ? 'Build or tests still fail after $attempt repair attempt(s).'
          : verification.summary;
    }

    // 12. Delivery.
    return _finish(
      id,
      request,
      plan,
      status,
      reason,
      artifacts,
      startedAt,
    );
  }

  Future<PipelineReport> _finish(
    String id,
    DevRequest request,
    DevPlan plan,
    PipelineStatus status,
    String reason,
    List<String> artifacts,
    DateTime startedAt,
  ) async {
    _stages.add(
      PipelineStageResult(
        stage: PipelineStage.delivery,
        title: 'Artifact delivery',
        ok: true,
        durationMs: 0,
        summary: 'report.md + report.json, ${artifacts.length} artifact(s)',
      ),
    );
    final finalReport = PipelineReport(
      id: id,
      request: request,
      plan: plan,
      stages: List.unmodifiable(_stages),
      fixes: List.unmodifiable(_fixes),
      status: status,
      reason: reason,
      artifacts: artifacts,
      startedAt: startedAt,
      finishedAt: DateTime.now(),
    );
    final finalMarkdown = finalReport.toMarkdown();
    final json = const JsonEncoder.withIndent('  ').convert(finalReport.toJson());
    await fs.write('.antigravity/pipeline/$id/report.md', finalMarkdown);
    await fs.write('.antigravity/pipeline/$id/report.json', json);
    _emit(PipelineStage.delivery, 'Report written to .antigravity/pipeline/$id');
    return finalReport;
  }

  // -------------------------------------------------------------------------
  // Model-driven stages
  // -------------------------------------------------------------------------

  static const _system = '''
You are the lead engineer of an autonomous software pipeline. You plan and
write complete, runnable projects. Prefer small dependency sets, exact file
contents, and commands that work offline when possible.
Reply only with the JSON object the user asks for. No prose, no fences.''';

  Future<_Outcome> _requirements(DevRequest request) async {
    final json = await _askJson(
      _system,
      'Project request:\n"""\n${request.title}\n\n${request.brief}\n"""\n'
          'Platform: ${request.platform}\n\n'
          'Return JSON {"summary": string, "goals": [string], '
          '"acceptance": [string]} describing what must exist and how success '
          'is checked. Keep it under 120 words total.',
    );
    if (json == null) {
      return _Outcome(true, '${request.title}: ${request.brief}');
    }
    final goals = (json['goals'] as List? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final acceptance = (json['acceptance'] as List? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final summary = [
      json['summary']?.toString().trim() ?? request.brief,
      if (goals.isNotEmpty) 'Goals: ${goals.join('; ')}',
      if (acceptance.isNotEmpty) 'Acceptance: ${acceptance.join('; ')}',
    ].where((e) => e.isNotEmpty).join('\n');
    return _Outcome(true, summary);
  }

  Future<DevPlan> _design(DevRequest request, String analysis) async {
    final defaults = _presets(request.platform, request.smokeCommand);
    final json = await _askJson(
      _system,
      'Request:\n${request.title}\n${request.brief}\n\nAnalysis:\n$analysis\n\n'
          'Design the project. Return JSON:\n'
          '{"summary": string,\n'
          ' "stack": string,\n'
          ' "layout": [string],\n'
          ' "tasks": [{"id": string, "title": string, "files": [string],\n'
          '            "depends_on": [string], "instructions": string}],\n'
          ' "install": string, "build": string, "test": string, "run": string}\n\n'
          'Rules: 2-${config.maxTasks} tasks; every task owns at least one '
          'file path; paths are workspace-relative and never absolute; the '
          'first task is the project scaffold (manifests, entrypoint). Use '
          '${defaults.install.isEmpty ? 'an empty string' : defaults.install} '
          'for install when unsure. Keep each task to at most 4 files.',
    );
    if (json == null) return _fallbackPlan(request, defaults: defaults);

    final tasks = <DevTask>[];
    for (final raw in (json['tasks'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final id = raw['id']?.toString().trim().isNotEmpty == true
          ? raw['id'].toString().trim()
          : 'task_${tasks.length + 1}';
      final files = (raw['files'] as List? ?? const [])
          .map((e) => e.toString().trim())
          .where((e) => e.isNotEmpty && !_isUnsafePath(e))
          .toList();
      if (files.isEmpty) continue;
      tasks.add(
        DevTask(
          id: id,
          title: raw['title']?.toString() ?? id,
          instructions: raw['instructions']?.toString() ?? '',
          files: files,
          dependsOn: (raw['depends_on'] as List? ?? const [])
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList(),
        ),
      );
      if (tasks.length >= config.maxTasks) break;
    }
    if (tasks.isEmpty) return _fallbackPlan(request, defaults: defaults);

    final layout = (json['layout'] as List? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return DevPlan(
      summary: json['summary']?.toString() ?? request.brief,
      stack: json['stack']?.toString() ?? defaults.stack,
      layout: layout,
      tasks: tasks,
      installCommand: _command(json['install']) ?? defaults.install,
      buildCommand: _command(json['build']) ?? defaults.build,
      testCommand: _command(json['test']) ?? defaults.test,
      runCommand: _command(json['run']) ?? defaults.run,
    );
  }

  Future<_Outcome> _generate(DevPlan plan) async {
    final ordered = topologicalOrder(plan.tasks);
    final owners = <String, String>{};
    for (final task in ordered) {
      for (final file in task.files) {
        if (owners.containsKey(file)) {
          _emit(
            PipelineStage.delegation,
            'File conflict: $file claimed by ${owners[file]} and ${task.id}; '
            'first owner wins.',
            ok: false,
          );
          continue;
        }
        owners[file] = task.id;
      }
    }
    // Drop conflicting files so every worker writes a disjoint set.
    final unique = <String, DevTask>{};
    for (final task in ordered) {
      final files = task.files.where((f) => owners[f] == task.id).toList();
      if (files.isEmpty) continue;
      unique[task.id] = DevTask(
        id: task.id,
        title: task.title,
        instructions: task.instructions,
        files: files,
        dependsOn: task.dependsOn,
      );
    }

    final pending = unique.values.toList();
    final done = <String>{};
    final allPaths = owners.keys.toList();
    final errors = <String>[];
    var wrote = 0;

    while (pending.isNotEmpty) {
      if (_stop()) return const _Outcome(false, 'Cancelled during generation.');
      final ready = pending
          .where((t) => t.dependsOn.every((d) => !unique.containsKey(d) || done.contains(d)))
          .toList();
      final wave = ready.isEmpty ? [pending.first] : ready.take(config.parallelTasks).toList();
      for (final task in wave) {
        pending.remove(task);
      }
      _emit(
        PipelineStage.delegation,
        'Delegating ${wave.map((t) => t.id).join(', ')}',
      );
      final results = await Future.wait(
        wave.map((task) => _generateTask(task, plan, allPaths)),
      );
      for (var i = 0; i < wave.length; i++) {
        final task = wave[i];
        final result = results[i];
        done.add(task.id);
        if (result.error != null) {
          errors.add('${task.id}: ${result.error}');
          continue;
        }
        for (final entry in result.files.entries) {
          if (!owners.containsKey(entry.key)) {
            _emit(
              PipelineStage.delegation,
              '${task.id} wrote undeclared file ${entry.key}',
              ok: false,
            );
          }
          final failure = await fs.write(entry.key, entry.value);
          if (failure != null) {
            errors.add('${entry.key}: $failure');
            continue;
          }
          _written[entry.key] = entry.value;
          wrote++;
        }
      }
    }

    if (errors.isNotEmpty) {
      return _Outcome(false, 'Generation errors: ${errors.take(3).join(' | ')}');
    }
    if (wrote == 0) {
      return const _Outcome(false, 'No files were generated.');
    }
    return _Outcome(
      true,
      '$wrote file(s) across ${unique.length} task(s), '
      '${_written.length} tracked',
    );
  }

  Future<_Generated> _generateTask(
    DevTask task,
    DevPlan plan,
    List<String> allPaths,
  ) async {
    final others = allPaths.where((p) => !task.files.contains(p)).take(24).join(', ');
    final json = await _askJson(
      _system,
      'Project: ${plan.summary}\nStack: ${plan.stack}\n\n'
          'Your task (${task.id}): ${task.title}\n'
          'Instructions: ${task.instructions}\n\n'
          'Own these files (workspace-relative):\n'
          '${task.files.map((f) => '- $f').join('\n')}\n\n'
          'Other files in the project (owned by other agents, do not write '
          'them, import them if useful): $others\n\n'
          'Write complete file contents. Return JSON '
          '{"files":[{"path": string, "content": string}]}. '
          'Every path above must appear exactly once. No placeholders, no '
          'ellipses, no TODO stubs.',
    );
    if (json == null) return _Generated(error: 'invalid JSON');
    final files = <String, String>{};
    for (final raw in (json['files'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final path = (raw['path'] ?? '').toString().trim();
      final content = raw['content']?.toString() ?? '';
      if (path.isEmpty || _isUnsafePath(path)) continue;
      if (content.length > config.maxFileBytes) {
        return _Generated(error: '$path exceeds ${config.maxFileBytes} bytes');
      }
      files[path] = content;
    }
    if (files.isEmpty) return _Generated(error: 'no files in reply');
    return _Generated(files: files);
  }

  Future<_Outcome> _repair(
    DevPlan plan,
    List<BuildDiagnostic> diagnostics,
  ) async {
    final context = <String>[];
    for (final path in _contextFiles(diagnostics)) {
      final text = await fs.read(path);
      if (text.text == null) continue;
      context.add('--- $path ---\n${text.text}');
    }
    final buildText = _clip(
      '${_lastOutputFor('build')}\n${_lastOutputFor('tests')}',
      config.maxOutputChars,
    );
    final json = await _askJson(
      _system,
      'A real build failed. Fix it with the smallest correct change.\n\n'
          'Project stack: ${plan.stack}\n\n'
          'Diagnostics:\n${diagnostics.map((d) => d.raw).join('\n')}\n\n'
          'Command output:\n$buildText\n\n'
          'Current files:\n${context.join('\n\n')}\n\n'
          'Return JSON {"explanation": string, '
          '"files": [{"path": string, "content": string}]} with complete '
          'replacement contents for only the files you change. Do not invent '
          'new dependencies unless required.',
    );
    if (json == null) return const _Outcome(false, 'Repair reply was not JSON.');
    final patches = <String, String>{};
    for (final raw in (json['files'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final path = (raw['path'] ?? '').toString().trim();
      final content = raw['content']?.toString() ?? '';
      if (path.isEmpty || _isUnsafePath(path)) continue;
      if (content.length > config.maxFileBytes) continue;
      patches[path] = content;
    }
    if (patches.isEmpty) {
      return const _Outcome(false, 'Repair produced no file changes.');
    }
    final explanation = (json['explanation'] ?? 'patched').toString();
    for (final entry in patches.entries) {
      final failure = await fs.write(entry.key, entry.value);
      if (failure != null) {
        return _Outcome(false, 'Could not write ${entry.key}: $failure');
      }
      _written[entry.key] = entry.value;
      _pendingPatchPaths.add(entry.key);
    }
    return _Outcome(
      true,
      '${patches.length} file(s): ${patches.keys.join(', ')} — $explanation',
    );
  }

  List<String> _contextFiles(List<BuildDiagnostic> diagnostics) {
    final candidates = <String>[];
    for (final d in diagnostics) {
      if (d.file.startsWith('<') || d.file.isEmpty) continue;
      if (candidates.contains(d.file)) continue;
      candidates.add(d.file);
    }
    for (final path in _written.keys) {
      if (candidates.length >= config.maxContextFiles) break;
      if (!candidates.contains(path)) candidates.add(path);
    }
    return candidates.take(config.maxContextFiles).toList();
  }

  Future<_Outcome> _verify(
    DevRequest request,
    DevPlan plan,
    CommandRecord build,
    CommandRecord tests,
  ) async {
    final commands = <CommandRecord>[];
    if (!build.ok) {
      return _Outcome(false, 'Build failed (exit ${build.exitCode}).', commands);
    }
    if (!tests.ok) {
      return _Outcome(false, 'Tests failed (exit ${tests.exitCode}).', commands);
    }
    final probe = request.smokeCommand.trim().isNotEmpty
        ? request.smokeCommand
        : plan.runCommand.trim();
    if (probe.isNotEmpty && !_looksLikeDevServer(probe)) {
      final run = await _exec(probe, timeout: const Duration(minutes: 2));
      commands.add(run);
      if (!run.ok) {
        return _Outcome(false, 'Smoke command failed (exit ${run.exitCode}).',
            commands);
      }
      final expect = request.smokeExpect.trim();
      if (expect.isNotEmpty && !run.output.contains(expect)) {
        return _Outcome(
          false,
          'Smoke output did not contain "$expect".',
          commands,
        );
      }
    }
    final artifacts = await _collectArtifacts(plan);
    if (artifacts.isEmpty) {
      return _Outcome(
        false,
        'Build and tests pass but no deliverable artifact was found.',
        commands,
      );
    }
    return _Outcome(
      true,
      'Build, tests and ${artifacts.length} artifact(s) verified.',
      commands,
    );
  }

  Future<List<String>> _collectArtifacts(DevPlan plan) async {
    const roots = ['dist', 'build', 'out', 'coverage'];
    final artifacts = <String>[];
    for (final root in roots) {
      if (!await fs.exists(root)) continue;
      await _walkArtifacts(root, 0, artifacts);
      if (artifacts.length >= 40) break;
    }
    // Single-file deliverables (scripts, jars, apks) at the workspace root.
    for (final file in _written.keys) {
      final lower = file.toLowerCase();
      if (lower.endsWith('.jar') ||
          lower.endsWith('.apk') ||
          lower.endsWith('.exe') ||
          lower.endsWith('.sh')) {
        if (!artifacts.contains(file)) artifacts.add(file);
      }
    }
    return artifacts;
  }

  /// `files()` deliberately hides build directories so the UI tree stays
  /// small, so artifacts are walked directly.
  Future<void> _walkArtifacts(String dir, int depth, List<String> out) async {
    if (depth > 4 || out.length >= 40) return;
    final entries = await fs.list(dir, limit: 200);
    for (final entry in entries) {
      if (out.length >= 40) return;
      if (entry.isDirectory) {
        await _walkArtifacts(entry.path, depth + 1, out);
        continue;
      }
      final lower = entry.path.toLowerCase();
      if (lower.endsWith('.log') || lower.endsWith('.dill')) continue;
      out.add(entry.path);
    }
  }

  Future<DevPlan> _resolveCommands(DevPlan plan) async {
    final package = await fs.read('package.json');
    if (package.text != null) {
      try {
        final json = jsonDecode(package.text!) as Map<String, dynamic>;
        final scripts =
            (json['scripts'] as Map?)?.cast<String, dynamic>() ?? const {};
        final manager = await fs.exists('pnpm-lock.yaml')
            ? 'pnpm'
            : await fs.exists('yarn.lock')
                ? 'yarn'
                : 'npm';
        final install = manager == 'npm'
            ? 'npm install --no-audit --no-fund'
            : '$manager install';
        return plan.copyWith(
          installCommand: install,
          buildCommand: scripts['build'] != null
              ? '$manager run build'
              : plan.buildCommand,
          testCommand: scripts['test'] != null
              ? (manager == 'npm' ? 'npm test -- --run' : '$manager test')
              : plan.testCommand,
          runCommand: scripts['start'] != null ? '$manager start' : plan.runCommand,
        );
      } catch (_) {}
    }
    if (await fs.exists('pubspec.yaml')) {
      final flutter = await _which('flutter');
      return plan.copyWith(
        installCommand: '$flutter pub get',
        buildCommand: '$flutter build linux --debug',
        testCommand: '$flutter test',
      );
    }
    if (await fs.exists('requirements.txt')) {
      final pip = await _which('pip3');
      return plan.copyWith(
        installCommand: '$pip install -r requirements.txt',
        testCommand: plan.testCommand.isEmpty
            ? 'python3 -m pytest -q'
            : plan.testCommand,
      );
    }
    return plan;
  }

  Future<String> _which(String name) async {
    final probe = await fs.run('command -v $name || true',
        timeout: const Duration(seconds: 10));
    final path = probe.output.trim().split('\n').first.trim();
    return path.isEmpty ? name : path;
  }

  String? _lastOutputFor(String stage) {
    for (final s in _stages.reversed) {
      if (s.commands.isNotEmpty) return s.commands.last.output;
    }
    return null;
  }

  bool _invalidateInstall(String path) =>
      path == 'package.json' ||
      path == 'pubspec.yaml' ||
      path == 'requirements.txt';

  bool _looksLikeDevServer(String command) =>
      RegExp(r'\b(npm start|yarn start|pnpm start|vite( |$)|flutter run|serve)')
          .hasMatch(command);

  String _toolFor(DevPlan plan) {
    final lower = plan.stack.toLowerCase();
    if (lower.contains('flutter') || lower.contains('dart')) return 'flutter';
    if (lower.contains('python')) return 'python';
    if (lower.contains('android') || lower.contains('java')) return 'java';
    return 'node';
  }

  static String _firstLine(String text, {required String fallback}) {
    for (final line in const LineSplitter().convert(text)) {
      if (line.trim().isNotEmpty) return line.trim();
    }
    return fallback;
  }

  static String _clip(String text, int limit) =>
      text.length <= limit ? text : '${text.substring(0, limit)}\n… truncated';

  static bool _isUnsafePath(String path) {
    final clean = path.replaceAll('\\', '/').trim();
    if (clean.isEmpty) return true;
    if (clean.startsWith('/') || RegExp(r'^[a-zA-Z]:').hasMatch(clean)) {
      return true;
    }
    final segments = clean.split('/');
    return segments.contains('..') || segments.contains('.git');
  }

  static String? _command(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  _Preset _presets(String platform, String smokeCommand) {
    switch (platform.toLowerCase()) {
      case 'flutter':
        return const _Preset(
          stack: 'Flutter desktop',
          install: 'flutter pub get',
          build: 'flutter build linux --debug',
          test: 'flutter test',
        );
      case 'node':
        return const _Preset(
          stack: 'Node.js + React + Vite',
          install: 'npm install --no-audit --no-fund',
          build: 'npm run build',
          test: 'npm test -- --run',
        );
      case 'python':
        return const _Preset(
          stack: 'Python desktop',
          install: '',
          build: 'python3 -m compileall -q .',
          test: 'python3 -m pytest -q',
        );
      case 'android':
        return const _Preset(
          stack: 'Android Java',
          install: './gradlew --no-daemon dependencies',
          build: './gradlew --no-daemon assembleDebug',
          test: './gradlew --no-daemon testDebugUnitTest',
        );
      default:
        return _Preset(
          stack: 'Auto-detected',
          install: '',
          build: '',
          test: '',
          run: smokeCommand,
        );
    }
  }

  DevPlan _fallbackPlan(DevRequest request, {_Preset? defaults}) {
    final preset = defaults ?? _presets(request.platform, request.smokeCommand);
    return DevPlan(
      summary: request.brief,
      stack: preset.stack,
      layout: const [],
      tasks: [
        DevTask(
          id: 'scaffold',
          title: 'Project scaffold',
          instructions: 'Create the manifests and the entrypoint.',
          files: const ['README.md'],
        ),
      ],
      installCommand: preset.install,
      buildCommand: preset.build,
      testCommand: preset.test,
      runCommand: preset.run,
    );
  }
}

class _Preset {
  final String stack;
  final String install;
  final String build;
  final String test;
  final String run;

  const _Preset({
    required this.stack,
    required this.install,
    required this.build,
    required this.test,
    this.run = '',
  });
}

class _Generated {
  final Map<String, String> files;
  final String? error;

  const _Generated({this.files = const {}, this.error});
}

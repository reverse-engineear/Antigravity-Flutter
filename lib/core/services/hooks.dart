import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A lifecycle hook declared in `.antigravity/hooks.json`:
/// `{"before_tool": [{"match": "run_command", "command": "npm test"}]}`.
class HookDefinition {
  final String event; // before_tool | after_tool | session_start | session_end
  final String match;
  final String command;
  final bool blocking;

  const HookDefinition({
    required this.event,
    this.match = '*',
    required this.command,
    this.blocking = false,
  });

  bool appliesTo(String tool) {
    final pattern = match.trim();
    if (pattern.isEmpty || pattern == '*') return true;
    if (pattern.endsWith('*')) {
      return tool.startsWith(pattern.substring(0, pattern.length - 1));
    }
    return tool == pattern;
  }

  static HookDefinition? fromJson(
    String event,
    Map<String, dynamic> json,
  ) {
    final command = json['command']?.toString() ?? '';
    if (command.trim().isEmpty) return null;
    return HookDefinition(
      event: event,
      match: json['match']?.toString() ?? '*',
      command: command,
      blocking: json['blocking'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'match': match,
        'command': command,
        'blocking': blocking,
      };
}

class HookOutcome {
  final String output;
  final int exitCode;
  final bool blocked;

  const HookOutcome(this.output, this.exitCode, {this.blocked = false});

  bool get ok => exitCode == 0;
}

class HookRunner {
  final String workspace;
  final Duration timeout;

  HookRunner(this.workspace, {this.timeout = const Duration(seconds: 60)});

  static List<HookDefinition> parse(String source) {
    final data = jsonDecode(source);
    if (data is! Map) return const [];
    final hooks = <HookDefinition>[];
    for (final entry in data.entries) {
      final event = entry.key.toString();
      final raw = entry.value;
      if (raw is List) {
        for (final item in raw) {
          if (item is Map) {
            final hook = HookDefinition.fromJson(
              event,
              item.cast<String, dynamic>(),
            );
            if (hook != null) hooks.add(hook);
          }
        }
      }
    }
    return hooks;
  }

  Future<List<HookDefinition>> load() async {
    final file = File('$workspace/.antigravity/hooks.json');
    if (!await file.exists()) return const [];
    try {
      return parse(await file.readAsString());
    } catch (_) {
      return const [];
    }
  }

  /// Executes matching hooks in order. A blocking hook that fails stops the
  /// tool; non-blocking hook failures are reported and ignored.
  Future<HookOutcome?> run(
    List<HookDefinition> hooks,
    String event,
    String tool, {
    Map<String, String> env = const {},
  }) async {
    final matching = hooks
        .where((h) => h.event == event && h.appliesTo(tool))
        .toList();
    if (matching.isEmpty) return null;
    final buffer = StringBuffer();
    var exit = 0;
    var blocked = false;
    for (final hook in matching) {
      final outcome = await _execute(hook, env);
      exit = outcome.exitCode;
      if (outcome.output.trim().isNotEmpty) {
        buffer.writeln('[${hook.command}]');
        buffer.writeln(outcome.output.trim());
      }
      if (!outcome.ok) {
        if (hook.blocking) {
          blocked = true;
          break;
        }
        buffer.writeln('(hook failed, continuing)');
      }
    }
    return HookOutcome(buffer.toString().trim(), exit, blocked: blocked);
  }

  Future<HookOutcome> _execute(
    HookDefinition hook,
    Map<String, String> env,
  ) async {
    try {
      final process = await Process.start(
        Platform.isWindows ? 'cmd' : '/bin/sh',
        Platform.isWindows ? ['/c', hook.command] : ['-c', hook.command],
        workingDirectory: workspace.isEmpty ? null : workspace,
        environment: {...env, 'ANTIGRAVITY_WORKSPACE': workspace},
        includeParentEnvironment: true,
      );
      final out = StringBuffer();
      final done = process.stdout
          .transform(utf8.decoder)
          .listen(out.write)
          .asFuture<void>();
      final err = process.stderr
          .transform(utf8.decoder)
          .listen(out.write)
          .asFuture<void>();
      var code = -1;
      try {
        code = await process.exitCode.timeout(timeout);
      } on TimeoutException {
        process.kill(ProcessSignal.sigkill);
      }
      await Future.wait([done, err])
          .timeout(const Duration(seconds: 3), onTimeout: () => const []);
      return HookOutcome(out.toString().trim(), code);
    } catch (error) {
      return HookOutcome('hook failed to start: $error', -1);
    }
  }
}

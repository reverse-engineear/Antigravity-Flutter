import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/subagent.dart';
import 'package:antigravity_flutter/core/services/tools.dart';
import 'package:antigravity_flutter/core/services/workspace_fs.dart';

/// Runs the app's real subagent orchestration from a terminal: the same
/// `SubagentRunner`, tool executor and workspace the UI uses, so a multi-agent
/// build can be reproduced and measured.
///
///   dart run tool/agents_cli.dart --root /tmp/app --tasks tasks.json \
///     --out runs.json [--cancel-after-ms 3000]
///
/// `tasks.json` is a list of `{"title": ..., "prompt": ...}` objects.
Future<void> main(List<String> argv) async {
  final args = _Args(argv);
  final root = Directory(args.root).absolute.path;
  await Directory(root).create(recursive: true);

  final key = args.key.isNotEmpty
      ? args.key
      : (Platform.environment['AGY_API_KEY'] ??
          Platform.environment['OPENAI_API_KEY'] ??
          '');
  final base = args.baseUrl.isNotEmpty
      ? args.baseUrl
      : (Platform.environment['AGY_BASE_URL'] ?? 'https://api.openai.com/v1');
  final modelId = args.model.isNotEmpty
      ? args.model
      : (Platform.environment['AGY_MODEL'] ?? 'gpt-4o-mini');
  if (key.isEmpty) {
    stderr.writeln('No API key: pass --key or set AGY_API_KEY.');
    exit(64);
  }

  final rawTasks = jsonDecode(await File(args.tasks).readAsString()) as List;
  final tasks = [
    for (final entry in rawTasks)
      SubagentTask(
        title: (entry as Map)['title']?.toString() ?? '',
        prompt: entry['prompt']?.toString() ?? '',
      ),
  ];

  final model = ModelInfo(
    label: modelId,
    modelId: modelId,
    baseUrl: base,
    provider: 'openai',
    group: 'cli',
  );
  final client = OpenAiClient(apiKey: key, baseUrl: base);

  var cancelled = false;
  if (args.cancelAfterMs > 0) {
    Timer(Duration(milliseconds: args.cancelAfterMs), () {
      cancelled = true;
      stdout.writeln('Cancellation requested after ${args.cancelAfterMs}ms');
    });
  }

  final registry = <String, String>{};
  final fs = LocalWorkspaceFs(root);
  final started = DateTime.now();

  final runner = SubagentRunner(
    settings: AppSettings(
      openaiApiKey: key,
      openaiBaseUrl: base,
      workspacePath: root,
    ),
    model: model,
    workspace: root,
    toolSpecs: kToolSpecs,
    maxSteps: 16,
    depth: 1,
    writeRegistry: registry,
    clientFactory: (m) => client,
    isCancelled: () => cancelled,
    execute: (name, callArgs) => ToolRunner(root, fs: fs).run(name, callArgs),
    onUpdate: (run) {
      stdout.writeln(
        '[${run.statusLabel.padRight(9)}] ${run.title} · '
        '${run.steps} steps · ${run.elapsed.inSeconds}s',
      );
    },
  );

  late List<SubagentRun> runs;
  try {
    runs = await runner.runAll(tasks).timeout(
      Duration(minutes: args.minutes),
      onTimeout: () {
        cancelled = true;
        stdout.writeln('Cancelling: wall clock limit reached.');
        return const <SubagentRun>[];
      },
    );
  } catch (error) {
    stderr.writeln('Orchestration failed: $error');
    exit(2);
  }

  final elapsed = DateTime.now().difference(started);
  stdout.writeln('\n=== ${runs.length} run(s) in ${elapsed.inSeconds}s ===');
  for (final run in runs) {
    stdout
      ..writeln('### ${run.title} — ${run.statusLabel} · ${run.steps} steps · '
          '${run.elapsed.inSeconds}s')
      ..writeln(run.output.trim().isEmpty ? '(no output)' : run.output.trim())
      ..writeln();
  }
  if (registry.isNotEmpty) {
    stdout.writeln('Files claimed by a single writer:');
    registry.forEach((path, owner) => stdout.writeln('  $path ← $owner'));
  }

  final summary = {
    'elapsed_ms': elapsed.inMilliseconds,
    'claimed_files': registry,
    'runs': [
      for (final run in runs)
        {
          'title': run.title,
          'status': run.status.name,
          'steps': run.steps,
          'elapsed_ms': run.elapsed.inMilliseconds,
          'error': run.error,
          'output': run.output,
          'tool_calls': [
            for (final message in run.transcript)
              for (final call in message.toolCalls)
                {
                  'name': call.name,
                  'status': call.status.name,
                  'output': call.output,
                },
          ],
        },
    ],
  };
  if (args.out.isNotEmpty) {
    final file = File(args.out);
    await file.parent.create(recursive: true);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(summary),
    );
    stdout.writeln('JSON: ${file.path}');
  }
  exit(runs.every((r) => r.status == SubagentStatus.done) ? 0 : 2);
}

class _Args {
  String root = '.';
  String tasks = '';
  String out = '';
  String model = '';
  String baseUrl = '';
  String key = '';
  int cancelAfterMs = 0;
  int minutes = 20;

  _Args(List<String> argv) {
    String next(int i) => i + 1 < argv.length ? argv[i + 1] : '';
    for (var i = 0; i < argv.length; i++) {
      switch (argv[i]) {
        case '--root':
          root = next(i);
          i++;
        case '--tasks':
          tasks = next(i);
          i++;
        case '--out':
          out = next(i);
          i++;
        case '--model':
          model = next(i);
          i++;
        case '--base':
          baseUrl = next(i);
          i++;
        case '--key':
          key = next(i);
          i++;
        case '--cancel-after-ms':
          cancelAfterMs = int.tryParse(next(i)) ?? 0;
          i++;
        case '--minutes':
          minutes = int.tryParse(next(i)) ?? minutes;
          i++;
        case '--help':
        case '-h':
          stdout.writeln(
            'usage: agents_cli --root DIR --tasks FILE [--out FILE] '
            '[--model ID] [--base URL] [--key KEY] [--cancel-after-ms N]',
          );
          exit(0);
      }
    }
    if (tasks.isEmpty) {
      stderr.writeln('Missing --tasks.');
      exit(64);
    }
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/pipeline.dart';
import 'package:antigravity_flutter/core/services/workspace_fs.dart';

/// Headless driver for the development pipeline.
///
/// It runs the same `DevPipeline` the app exposes as `run_dev_pipeline`, with a
/// real OpenAI-compatible model and real shell commands, so a scenario can be
/// reproduced from a terminal:
///
///   AGY_API_KEY=… dart run tool/pipeline_cli.dart \
///     --root /tmp/demo --title Todo --platform node \
///     --brief "A todo app with tests and a production build"
///
/// Exit code 0 means the pipeline verified the deliverable.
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

  final model = ModelInfo(
    label: modelId,
    modelId: modelId,
    provider: 'openai',
    group: 'cli',
    baseUrl: base,
  );
  final client = OpenAiClient(apiKey: key, baseUrl: base);

  Future<String> complete(String system, String user) async {
    final buffer = StringBuffer();
    await for (final event in client.stream(
      model: model,
      history: [
        ChatMessage(id: 'cli', role: ChatRole.user, text: user),
      ],
      systemPrompt: system,
      tools: const [],
    )) {
      if (event is LlmText) buffer.write(event.text);
      if (event is LlmFailure) throw StateError(event.message);
    }
    return buffer.toString();
  }

  final pipeline = DevPipeline(
    fs: LocalWorkspaceFs(root),
    complete: complete,
    config: PipelineConfig(
      maxFixIterations: args.maxFix,
      commandTimeout: Duration(minutes: args.commandMinutes),
      maxTasks: args.maxTasks,
    ),
    onEvent: (event) {
      final mark = event.ok ? 'ok ' : 'ERR';
      stdout.writeln('[$mark] ${event.stage.name.padRight(14)} ${event.message}');
    },
  );

  final subscription = ProcessSignal.sigint.watch().listen((_) {
    stdout.writeln('Cancelling…');
    pipeline.cancel();
  });

  final started = DateTime.now();
  final report = await pipeline.run(
    DevRequest(
      title: args.title,
      brief: args.brief,
      platform: args.platform,
      smokeCommand: args.smoke,
      smokeExpect: args.expect,
    ),
  );
  await subscription.cancel();

  stdout
    ..writeln()
    ..writeln(report.toMarkdown());
  if (args.out.isNotEmpty) {
    final file = File(args.out);
    await file.parent.create(recursive: true);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(report.toJson()),
    );
    stdout.writeln('\nJSON report: ${file.path}');
  }
  stdout.writeln(
    'Elapsed ${DateTime.now().difference(started).inSeconds}s · '
    'status ${report.status.name}',
  );
  exit(report.verified ? 0 : 2);
}

class _Args {
  String root = '.';
  String title = 'Untitled project';
  String brief = '';
  String platform = 'auto';
  String smoke = '';
  String expect = '';
  String model = '';
  String baseUrl = '';
  String key = '';
  String out = '';
  int maxFix = 6;
  int maxTasks = 8;
  int commandMinutes = 10;

  _Args(List<String> argv) {
    String next(int i) => i + 1 < argv.length ? argv[i + 1] : '';
    for (var i = 0; i < argv.length; i++) {
      final arg = argv[i];
      switch (arg) {
        case '--root':
          root = next(i);
          i++;
        case '--title':
          title = next(i);
          i++;
        case '--brief':
          brief = next(i);
          i++;
        case '--platform':
          platform = next(i);
          i++;
        case '--smoke':
          smoke = next(i);
          i++;
        case '--expect':
          expect = next(i);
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
        case '--out':
          out = next(i);
          i++;
        case '--max-fix':
          maxFix = int.tryParse(next(i)) ?? maxFix;
          i++;
        case '--max-tasks':
          maxTasks = int.tryParse(next(i)) ?? maxTasks;
          i++;
        case '--command-minutes':
          commandMinutes = int.tryParse(next(i)) ?? commandMinutes;
          i++;
        case '--help':
        case '-h':
          stdout.writeln(
            'usage: pipeline_cli --root DIR --title NAME --brief TEXT '
            '[--platform auto|flutter|node|python|android] '
            '[--smoke CMD] [--expect TEXT] [--model ID] [--base URL] '
            '[--key KEY] [--out FILE] [--max-fix N] [--max-tasks N]',
          );
          exit(0);
        default:
          if (arg.startsWith('--')) {
            stderr.writeln('Unknown option $arg');
            exit(64);
          }
      }
    }
    if (brief.isEmpty) {
      brief = title;
    }
  }
}

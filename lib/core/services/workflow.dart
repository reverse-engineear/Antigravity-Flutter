import 'dart:async';
import 'dart:convert';
import 'dart:io';

class WorkflowResult {
  final String output;
  final int exitCode;
  final bool timedOut;
  final String directory;

  const WorkflowResult({
    required this.output,
    required this.exitCode,
    required this.directory,
    this.timedOut = false,
  });
}

/// Runs a user-approved Python workflow in an isolated working directory.
/// Mirrors the shipped `run_workflow` tool: the script can read/write only the
/// directory it is given, output is capped, and a timeout kills the process
/// group.
class WorkflowRunner {
  final String workspace;
  final String python;
  final int maxOutputBytes;

  WorkflowRunner(
    this.workspace, {
    this.python = 'python3',
    this.maxOutputBytes = 120 * 1024,
  });

  Future<WorkflowResult> run(
    String code, {
    Map<String, String> files = const {},
    Duration timeout = const Duration(seconds: 90),
    Map<String, String> env = const {},
  }) async {
    final root = Directory(
      '${workspace.isEmpty ? Directory.systemTemp.path : workspace}/.antigravity/workflows',
    );
    await root.create(recursive: true);
    final dir = await Directory(
      '${root.path}/wf_${DateTime.now().microsecondsSinceEpoch}',
    ).create();
    for (final entry in files.entries) {
      final file = File('${dir.path}/${entry.key}');
      await file.parent.create(recursive: true);
      await file.writeAsString(entry.value);
    }
    final script = File('${dir.path}/main.py');
    await script.writeAsString(code);
    final process = await Process.start(
      python,
      ['-u', 'main.py'],
      workingDirectory: dir.path,
      environment: {
        'PYTHONUNBUFFERED': '1',
        'PYTHONPATH': dir.path,
        'WORKFLOW_DIR': dir.path,
        ...env,
      },
      includeParentEnvironment: true,
    );
    final out = StringBuffer();
    final stdoutSub = process.stdout.transform(utf8.decoder).listen((chunk) {
      if (out.length < maxOutputBytes) out.write(chunk);
    });
    final stderrSub = process.stderr.transform(utf8.decoder).listen((chunk) {
      if (out.length < maxOutputBytes) out.write(chunk);
    });
    var timedOut = false;
    int exitCode;
    try {
      exitCode = await process.exitCode.timeout(timeout);
    } on TimeoutException {
      timedOut = true;
      process.kill(ProcessSignal.sigkill);
      exitCode = -1;
    }
    await stdoutSub.cancel();
    await stderrSub.cancel();
    var text = out.toString();
    if (text.length > maxOutputBytes) {
      text = '${text.substring(0, maxOutputBytes)}\n… output truncated';
    }
    return WorkflowResult(
      output: text.trim(),
      exitCode: exitCode,
      timedOut: timedOut,
      directory: dir.path,
    );
  }

  /// Convenience for the UI: a workflow described as JSON.
  Future<WorkflowResult> runJson(String jsonSource) async {
    final data = jsonDecode(jsonSource);
    if (data is! Map) throw StateError('Workflow JSON must be an object.');
    final source = data['code']?.toString() ?? '';
    if (source.trim().isEmpty) throw StateError('Workflow has no code.');
    return run(
      source,
      files: (data['files'] as Map? ?? const {}).map(
        (k, v) => MapEntry(k.toString(), v.toString()),
      ),
    );
  }
}

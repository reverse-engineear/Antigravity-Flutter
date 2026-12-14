import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// One code cell extracted from a Jupyter notebook.
class NotebookCell {
  final int index;
  final String source;
  const NotebookCell(this.index, this.source);
}

class NotebookRun {
  final List<NotebookCell> cells;
  final String output;
  final int exitCode;
  final bool timedOut;

  const NotebookRun({
    required this.cells,
    required this.output,
    required this.exitCode,
    this.timedOut = false,
  });

  String get summary =>
      '${cells.length} code cell${cells.length == 1 ? '' : 's'} · '
      'exit $exitCode${timedOut ? ' · timed out' : ''}';
}

/// Parses and executes the code cells of a `.ipynb` file with the local Python
/// interpreter. Executing cells in one process preserves the notebook's shared
/// state the way Jupyter does.
class NotebookRunner {
  final String workspace;
  final String python;
  final Duration timeout;

  NotebookRunner(
    this.workspace, {
    this.python = 'python3',
    this.timeout = const Duration(seconds: 120),
  });

  static List<NotebookCell> parse(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map) throw StateError('Notebook is not a JSON object.');
    final cells = <NotebookCell>[];
    final raw = decoded['cells'];
    if (raw is! List) return cells;
    for (var i = 0; i < raw.length; i++) {
      final cell = raw[i];
      if (cell is! Map || cell['cell_type'] != 'code') continue;
      final src = cell['source'];
      final text =
          src is List ? src.map((e) => e.toString()).join() : src?.toString() ?? '';
      if (text.trim().isEmpty) continue;
      cells.add(NotebookCell(i, text));
    }
    return cells;
  }

  Future<NotebookRun> runFile(String path, {int maxCells = 40}) async {
    final file = File(path.startsWith('/') ? path : '$workspace/$path');
    if (!await file.exists()) {
      throw StateError('Notebook not found: $path');
    }
    final cells = parse(await file.readAsString());
    return runCells(cells, maxCells: maxCells);
  }

  Future<NotebookRun> runCells(List<NotebookCell> cells, {int maxCells = 40}) async {
    final selected = cells.take(maxCells).toList();
    final script = StringBuffer('import json, sys\n');
    script.writeln('_state = {}');
    for (final cell in selected) {
      final literal = jsonEncode(cell.source);
      script.writeln('print("\\n--- cell ${cell.index} ---", flush=True)');
      script.writeln('try:');
      script.writeln(
        '    exec(compile($literal, "<cell ${cell.index}>", "exec"), _state)',
      );
      script.writeln('except Exception as _e:');
      script.writeln('    import traceback; traceback.print_exc()');
      script.writeln('    print("CELL_FAILED ${cell.index}", flush=True)');
    }
    final process = await Process.start(
      python,
      const ['-u', '-'],
      workingDirectory: workspace.isEmpty ? null : workspace,
      environment: {'PYTHONUNBUFFERED': '1'},
    );
    process.stdin.write(script.toString());
    await process.stdin.close();
    final stdoutText = process.stdout.transform(utf8.decoder).join();
    final stderrText = process.stderr.transform(utf8.decoder).join();
    var timedOut = false;
    int code;
    try {
      code = await process.exitCode.timeout(timeout);
    } on TimeoutException {
      timedOut = true;
      process.kill(ProcessSignal.sigkill);
      code = -1;
    }
    final parts = await Future.wait([stdoutText, stderrText])
        .timeout(const Duration(seconds: 5), onTimeout: () => ['', '']);
    return NotebookRun(
      cells: selected,
      output: '${parts[0]}${parts[1]}'.trim(),
      exitCode: code,
      timedOut: timedOut,
    );
  }
}

/// PERF-03 probe: builds a synthetic large repository, then measures the
/// bounded tree open, workspace search and incremental repository map.
///
///   dart run tool/large_repo_probe.dart [--files 100000] [--check] [--json PATH]
///
/// Stated container budgets: tree <= 2000 ms, bounded search (4000 files) <=
/// 10000 ms, repo-map full refresh <= 6000 ms, incremental refresh <= 5000 ms.
/// A mid-range laptop is expected to be substantially faster; the budgets are
/// deliberately loose ratchets for the PRoot development container.
library;

import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/services/repo_map.dart';
import 'package:antigravity_flutter/core/services/search.dart';
import 'package:antigravity_flutter/core/services/workspace.dart';
import 'package:antigravity_flutter/core/services/workspace_fs.dart';

Future<Map<String, int>> runProbe(Directory root, {required int files}) async {
  final dirs = files >= 1000 ? 1000 : (files < 10 ? 1 : files ~/ 10);
  final perDir = (files / dirs).ceil();
  var created = 0;
  for (var d = 0; d < dirs && created < files; d++) {
    final dir = Directory('${root.path}/pkg$d')..createSync(recursive: true);
    for (var f = 0; f < perDir && created < files; f++) {
      final body = created == 0
          ? 'const needle = "needle";\nclass C$d$f { void m() {} }\n'
          : 'class C$d$f { void m() {} }\n';
      File('${dir.path}/f$f.dart').writeAsStringSync(body);
      created++;
    }
  }

  final treeWatch = Stopwatch()..start();
  final tree = await buildWorkspaceTree(root.path, maxEntries: 1200);
  treeWatch.stop();
  final treeCount = tree.children.length;

  final searchWatch = Stopwatch()..start();
  final search = await searchWorkspace(root.path, 'needle', maxResults: 50);
  searchWatch.stop();

  final mapWatch = Stopwatch()..start();
  final map = RepoMap();
  final first = await map.refresh(fs: LocalWorkspaceFs(root.path));
  mapWatch.stop();
  final incrementalWatch = Stopwatch()..start();
  final second = await map.refresh(fs: LocalWorkspaceFs(root.path));
  incrementalWatch.stop();

  return {
    'files': created,
    'treeMs': treeWatch.elapsedMilliseconds,
    'treeTopEntries': treeCount,
    'searchMs': searchWatch.elapsedMilliseconds,
    'searchHits': search.hits.length,
    'searchFilesScanned': search.filesScanned,
    'searchTruncated': search.truncated ? 1 : 0,
    'repoMapMs': mapWatch.elapsedMilliseconds,
    'repoMapFiles': first.files,
    'repoMapParsed': first.parsedFiles,
    'repoMapIncrementalMs': incrementalWatch.elapsedMilliseconds,
    'repoMapIncrementalParsed': second.parsedFiles,
    'repoMapIncrementalReused': second.reusedFiles,
  };
}

Future<void> main(List<String> argv) async {
  var files = 100000;
  var check = false;
  var jsonOut = '';
  for (var i = 0; i < argv.length; i++) {
    switch (argv[i]) {
      case '--files':
        files = int.tryParse(i + 1 < argv.length ? argv[++i] : '') ?? files;
      case '--check':
        check = true;
      case '--json':
        jsonOut = i + 1 < argv.length ? argv[++i] : '';
      case '-h':
      case '--help':
        stdout.writeln(
          'usage: dart run tool/large_repo_probe.dart [--files N] [--check] [--json PATH]',
        );
        return;
    }
  }
  final root = Directory.systemTemp.createTempSync('agy-large-repo-');
  Map<String, int> results;
  try {
    results = await runProbe(root, files: files);
  } finally {
    try {
      root.deleteSync(recursive: true);
    } catch (_) {}
  }
  const budgets = {
    'treeMs': 2000,
    'searchMs': 10000,
    'repoMapMs': 6000,
    'repoMapIncrementalMs': 5000,
  };
  var over = 0;
  for (final entry in budgets.entries) {
    final value = results[entry.key] ?? 0;
    if (value > entry.value) {
      over++;
      stderr.writeln('OVER ${entry.key}=$value ms (budget ${entry.value} ms)');
    }
  }
  final payload = {
    'generatedAt': DateTime.now().toUtc().toIso8601String(),
    'platform': Platform.operatingSystem,
    'cpus': Platform.numberOfProcessors,
    'results': results,
    'budgetsMs': budgets,
    'withinBudget': over == 0,
  };
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(payload));
  if (jsonOut.isNotEmpty) {
    File(
      jsonOut,
    ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(payload));
  }
  if (check && over > 0) exit(1);
}

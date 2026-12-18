/// Micro-benchmark harness for the pure-Dart core paths used on every turn.
///
///   dart run tool/benchmark.dart [--check] [--json PATH]
///                             [--write-thresholds PATH]
///
/// Each case runs a fixed representative workload and reports milliseconds.
/// With `--check` the run fails when a case exceeds the matching `maxMs` in
/// `tool/benchmark_thresholds.json` (a regression ratchet: lower it when the
/// code gets faster, raise it only with a note in docs/performance.md).
library;

import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/cost.dart';
import 'package:antigravity_flutter/core/services/diff.dart';
import 'package:antigravity_flutter/core/services/permissions.dart';
import 'package:antigravity_flutter/core/services/redact.dart';
import 'package:antigravity_flutter/core/services/secret_scan.dart';
import 'package:antigravity_flutter/core/services/tool_order.dart';

class _Case {
  final String name;
  final String description;
  final void Function() run;
  int reps;
  int elapsedMs = 0;

  _Case(this.name, this.description, this.run, {this.reps = 1});
}

void main(List<String> argv) {
  var check = false;
  var jsonOut = '';
  var writeThresholds = '';
  for (var i = 0; i < argv.length; i++) {
    switch (argv[i]) {
      case '--check':
        check = true;
      case '--json':
        jsonOut = i + 1 < argv.length ? argv[++i] : '';
      case '--write-thresholds':
        writeThresholds = i + 1 < argv.length ? argv[++i] : '';
      case '-h':
      case '--help':
        stdout.writeln(
          'usage: dart run tool/benchmark.dart [--check] [--json PATH] '
          '[--write-thresholds PATH]',
        );
        return;
    }
  }

  final longText = List.filled(400, 'the quick brown fox jumps over 42 lazy dogs')
      .join(' ');
  final secretText = [
    'Authorization: Bearer abcdefghijklmnopqrstuvwxyz',
    'api_key = "sk-1234567890abcdefghijklmnop"',
    'normal line with no secrets in it',
    'password: supersecretvalue123',
    ...List.generate(80, (i) => 'line $i: lorem ipsum dolor sit amet ' * 4),
  ].join('\n');

  final redactor = Redactor()
    ..registerAll([
      'top-secret-literal-value',
      'another-literal-secret-123',
    ]);
  final redactInput = List.filled(
    60,
    'log line Authorization: Bearer abcdefghijklmnopqrstuvwxyz '
        'api_key=sk-1234567890abcdefghijklmnop top-secret-literal-value '
        'and an ordinary message',
  ).join('\n');

  final before = List.generate(1200, (i) => 'line $i: value $i').join('\n');
  final afterLines = before.split('\n');
  for (var i = 100; i < 1200; i += 60) {
    afterLines[i] = 'line $i: changed $i';
  }
  final after = afterLines.join('\n');

  final calls = [
    for (var i = 0; i < 24; i++)
      ToolCallRecord(
        id: 'call_${i % 18}',
        name: i.isEven ? 'read_file' : 'grep',
        args: const {'path': 'lib/a.dart'},
      ),
  ];

  final cases = <_Case>[
    _Case(
      'estimate_tokens',
      'estimateTokens over 2000 x 2KB strings',
      () {
        var total = 0;
        for (var i = 0; i < 2000; i++) {
          total += estimateTokens(longText);
        }
        if (total == 0) throw StateError('unexpected');
      },
    ),
    _Case(
      'redact_text',
      'Redactor patterns + literals over 150 x 8KB log text',
      () {
        for (var i = 0; i < 150; i++) {
          redactor.redact(redactInput);
        }
      },
    ),
    _Case(
      'secret_scan',
      'SecretScan.scan over 100 x 4KB source files with 4 secrets',
      () {
        for (var i = 0; i < 100; i++) {
          SecretScan.scan(secretText);
        }
      },
    ),
    _Case(
      'unified_diff',
      'unifiedDiff over 120 x 1200-line files with 19 changed lines',
      () {
        for (var i = 0; i < 120; i++) {
          unifiedDiff(before, after, label: 'bench');
        }
      },
    ),
    _Case(
      'order_tool_calls',
      'orderToolCalls over 1200 batches of 24 calls with duplicates',
      () {
        for (var i = 0; i < 1200; i++) {
          orderToolCalls(calls);
        }
      },
    ),
    _Case(
      'scope_for_tool',
      'scopeForTool over 60000 calls',
      () {
        for (var i = 0; i < 60000; i++) {
          scopeForTool(
            i.isEven ? 'run_command' : 'write_file',
            const {'CommandLine': 'git status', 'path': 'lib/a.dart'},
          );
        }
      },
    ),
    _Case(
      'audit_trail',
      'PermissionStore.record over 8000 events (capped at 500)',
      () {
        final store = PermissionStore();
        for (var i = 0; i < 8000; i++) {
          store.record(
            tool: 'read_file',
            scope: 'fs.read:lib/a.dart',
            action: 'allowed',
            source: 'tool_runner',
            reason: 'bench $i',
          );
        }
      },
    ),
    _Case(
      'cost_math',
      'costOf + evaluateBudgetAlerts over 25000 turns',
      () {
        var sum = 0.0;
        for (var i = 0; i < 25000; i++) {
          sum += costOf(
            modelId: 'gemini-3-flash',
            input: 1200,
            output: 300,
            cached: 200,
          );
          evaluateBudgetAlerts(
            limits: const BudgetLimits(sessionTokens: 1000000),
            sessionTokens: 500000,
            sessionCost: 1.0,
          );
        }
        if (sum < 0) throw StateError('unexpected');
      },
    ),
  ];

  final results = <String, int>{};
  for (final c in cases) {
    final watch = Stopwatch()..start();
    c.run();
    watch.stop();
    c.elapsedMs = watch.elapsedMilliseconds;
    results[c.name] = c.elapsedMs;
  }

  final thresholds = <String, dynamic>{};
  var failed = 0;
  final thresholdFile = File(
    '${File(Platform.script.toFilePath()).parent.path}/benchmark_thresholds.json',
  );
  Map<String, dynamic> existing = {};
  if (thresholdFile.existsSync()) {
    try {
      existing = (jsonDecode(thresholdFile.readAsStringSync()) as Map)
          .cast<String, dynamic>();
    } catch (_) {}
  }
  final maxByCase = <String, int>{};
  if (existing['cases'] is Map) {
    for (final entry in (existing['cases'] as Map).entries) {
      if (entry.value is Map && (entry.value as Map)['maxMs'] is num) {
        maxByCase[entry.key.toString()] =
            ((entry.value as Map)['maxMs'] as num).toInt();
      }
    }
  }

  stdout.writeln('benchmark (${Platform.numberOfProcessors} CPUs, '
      '${Platform.operatingSystem} ${Platform.operatingSystemVersion})');
  for (final c in cases) {
    final maxMs = maxByCase[c.name];
    final over = maxMs != null && c.elapsedMs > maxMs;
    if (over) failed++;
    stdout.writeln(
      '${over ? 'OVER' : ' OK '} ${c.name.padRight(18)} '
      '${c.elapsedMs.toString().padLeft(5)} ms'
      '${maxMs == null ? '' : '  (threshold ${maxMs}ms)'}  ${c.description}',
    );
  }

  if (jsonOut.isNotEmpty) {
    File(jsonOut).writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'generatedAt': DateTime.now().toUtc().toIso8601String(),
        'platform': Platform.operatingSystem,
        'cpus': Platform.numberOfProcessors,
        'dart': Platform.version,
        'resultsMs': results,
      }),
    );
  }
  if (writeThresholds.isNotEmpty) {
    final written = <String, dynamic>{};
    for (final c in cases) {
      final budget = c.elapsedMs * 4 + 200;
      written[c.name] = {
        'maxMs': budget < 60 ? 60 : budget,
        'description': c.description,
      };
    }
    File(writeThresholds).writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert({
        'comment':
            'Regression ratchet from tool/benchmark.dart --check. Raise with a note in docs/performance.md.',
        'cases': written,
      }),
    );
    stdout.writeln('wrote thresholds to $writeThresholds');
  }

  if (check) {
    if (maxByCase.isEmpty) {
      stderr.writeln('NO THRESHOLDS: tool/benchmark_thresholds.json is missing');
      exitCode = 2;
      return;
    }
    if (failed > 0) {
      stderr.writeln('FAIL: $failed benchmark(s) exceeded their threshold');
      exitCode = 1;
      return;
    }
    stdout.writeln('PASS: all benchmarks within thresholds');
  }
}

/// PERF-01/02 probe: measures cold start to first frame and idle CPU/RSS for
/// the release Linux bundle under Xvfb.
///
///   dart run tool/perf_probe.dart [--binary PATH] [--check] [--json PATH]
///
/// Budgets: cold start <= 2000 ms, idle CPU <= 5% over 5 s, idle RSS <= 600 MB
/// (app process only; Xvfb is excluded). The startup marker is written by
/// `lib/core/services/startup.dart` when `ANTIGRAVITY_STARTUP_MARKER` is set.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

String _findBinary(String explicit) {
  if (explicit.trim().isNotEmpty) return explicit.trim();
  for (final arch in ['arm64', 'x64', 'x86_64']) {
    final path = 'build/linux/$arch/release/bundle/antigravity_flutter';
    if (File(path).existsSync()) return path;
  }
  return '';
}

Future<Map<String, dynamic>> _probe(String binary) async {
  final tmp = Directory.systemTemp.createTempSync('agy-perf-probe-');
  final home = Directory('${tmp.path}/home')..createSync(recursive: true);
  final data = Directory('${tmp.path}/data')..createSync(recursive: true);
  final config = Directory('${tmp.path}/config')..createSync(recursive: true);
  final workspace = Directory('${tmp.path}/workspace')..createSync();
  final appData = Directory(
    '${data.path}/com.example.antigravity_flutter/antigravity_flutter',
  )..createSync(recursive: true);
  File('${appData.path}/settings.json').writeAsStringSync(
    jsonEncode({
      'workspacePath': workspace.path,
      'onboardingComplete': true,
      'telemetryConsent': 'denied',
      'automaticUpdates': false,
      'browserEnabled': false,
      'resumeInterruptedRuns': false,
    }),
  );
  final marker = '${tmp.path}/startup.json';
  // Start a dedicated Xvfb so the measured cold start is the app process, not
  // xvfb-run's display-discovery overhead.
  final display = 90 + (pid % 100);
  final xvfb = await Process.start('Xvfb', [
    ':$display',
    '-screen',
    '0',
    '1280x1024x24',
    '-nolisten',
    'tcp',
  ]);
  unawaited(xvfb.stdout.drain<void>());
  unawaited(xvfb.stderr.drain<void>());
  final socket = File('/tmp/.X11-unix/X$display');
  final displayDeadline = DateTime.now().add(const Duration(seconds: 5));
  while (!socket.existsSync()) {
    if (DateTime.now().isAfter(displayDeadline)) {
      throw StateError('Timed out waiting for Xvfb :$display.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  final env = {
    ...Platform.environment,
    'DISPLAY': ':$display',
    'HOME': home.path,
    'XDG_DATA_HOME': data.path,
    'XDG_CONFIG_HOME': config.path,
    'ANTIGRAVITY_STARTUP_MARKER': marker,
  };
  final launchEpochMs = DateTime.now().millisecondsSinceEpoch;
  final launchWatch = Stopwatch()..start();
  final process = await Process.start(
    binary,
    const [],
    environment: env,
    workingDirectory: workspace.path,
  );
  final stderrBuf = StringBuffer();
  final stdoutSub = process.stdout.drain<void>();
  final stderrSub = process.stderr
      .transform(utf8.decoder)
      .listen(stderrBuf.write);
  Map<String, dynamic> result = {};
  final appPid = process.pid;
  try {
    final deadline = DateTime.now().add(const Duration(seconds: 25));
    while (!File(marker).existsSync()) {
      if (DateTime.now().isAfter(deadline)) {
        throw StateError(
          'Timed out waiting for first frame marker. stderr: $stderrBuf',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    final startupDetectMs = launchWatch.elapsedMilliseconds;
    final markerJson =
        jsonDecode(File(marker).readAsStringSync()) as Map<String, dynamic>;
    final firstFrameEpochMs =
        (markerJson['firstFrameEpochMs'] as num?)?.toInt() ?? 0;
    final startupMs = firstFrameEpochMs > 0
        ? firstFrameEpochMs - launchEpochMs
        : startupDetectMs;

    // Let first-frame/engine warm-up settle, then sample idle CPU/RSS for
    // 5 seconds. Software-rendered Xvfb spends several seconds warming shaders
    // before the window becomes truly idle; that warm-up is not background
    // polling by the app.
    await Future<void>.delayed(const Duration(seconds: 10));
    Map<String, int> sample() {
      final stat = File('/proc/$appPid/stat').readAsStringSync();
      final close = stat.lastIndexOf(')');
      final fields = stat.substring(close + 2).split(' ');
      final utime = int.parse(fields[11]);
      final stime = int.parse(fields[12]);
      final status = File('/proc/$appPid/status').readAsStringSync();
      var rssKb = 0;
      for (final line in status.split('\n')) {
        if (line.startsWith('VmRSS:')) {
          rssKb = int.tryParse(line.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
          break;
        }
      }
      return {'ticks': utime + stime, 'rssKb': rssKb};
    }

    final before = sample();
    final idleWatch = Stopwatch()..start();
    await Future<void>.delayed(const Duration(seconds: 5));
    idleWatch.stop();
    final after = sample();
    final clkTck =
        int.tryParse(
          (await Process.run('getconf', ['CLK_TCK'])).stdout.toString().trim(),
        ) ??
        100;
    final deltaTicks = after['ticks']! - before['ticks']!;
    final seconds = idleWatch.elapsedMilliseconds / 1000.0;
    final cpuPercent = seconds > 0
        ? (deltaTicks / clkTck) / seconds * 100
        : 0.0;
    result = {
      'startupMs': startupMs,
      'markerDetectMs': startupDetectMs,
      'mainToFirstFrameMs': markerJson['mainElapsedMs'],
      'idleCpuPercent': double.parse(cpuPercent.toStringAsFixed(2)),
      'idleRssKb': after['rssKb'],
      'idleSeconds': seconds,
      'cpuTicksDelta': deltaTicks,
      'clkTck': clkTck,
    };
  } finally {
    process.kill(ProcessSignal.sigterm);
    try {
      await process.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {
      process.kill(ProcessSignal.sigkill);
    }
    xvfb.kill(ProcessSignal.sigterm);
    try {
      await xvfb.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {
      xvfb.kill(ProcessSignal.sigkill);
    }
    unawaited(stdoutSub.catchError((_) {}));
    await stderrSub.cancel();
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  }
  return result;
}

Future<void> main(List<String> argv) async {
  var binary = '';
  var check = false;
  var jsonOut = '';
  for (var i = 0; i < argv.length; i++) {
    switch (argv[i]) {
      case '--binary':
        binary = i + 1 < argv.length ? argv[++i] : '';
      case '--check':
        check = true;
      case '--json':
        jsonOut = i + 1 < argv.length ? argv[++i] : '';
      case '-h':
      case '--help':
        stdout.writeln(
          'usage: dart run tool/perf_probe.dart [--binary PATH] [--check] [--json PATH]',
        );
        return;
    }
  }
  final resolved = _findBinary(binary);
  if (resolved.isEmpty || !File(resolved).existsSync()) {
    stderr.writeln(
      'No release bundle found. Run: flutter build linux --release',
    );
    exit(66);
  }
  final results = await _probe(File(resolved).absolute.path);
  const budgets = {
    'startupMs': 2000,
    'idleCpuPercent': 5,
    'idleRssKb': 600 * 1024,
  };
  var over = 0;
  if ((results['startupMs'] as num) > budgets['startupMs']!) over++;
  if ((results['idleCpuPercent'] as num) > budgets['idleCpuPercent']!) over++;
  if ((results['idleRssKb'] as num) > budgets['idleRssKb']!) over++;
  final payload = {
    'generatedAt': DateTime.now().toUtc().toIso8601String(),
    'binary': resolved,
    'platform': Platform.operatingSystem,
    'cpus': Platform.numberOfProcessors,
    'xvfb': 'dedicated display',
    'results': results,
    'budgets': budgets,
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

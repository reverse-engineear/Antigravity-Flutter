import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A long-lived shell used by the terminal panel. Commands are written to the
/// shell's stdin, so `cd` and exported variables persist between runs; output is
/// streamed line-by-line into a bounded log.
class TerminalSession {
  final Process _process;
  final List<String> log = [];
  final StreamController<String> _lines = StreamController<String>.broadcast();
  final List<StreamSubscription<String>> _subscriptions = [];
  bool _closed = false;

  TerminalSession._(this._process) {
    void listen(Stream<List<int>> stream) {
      _subscriptions.add(
        stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen(_append),
      );
    }

    listen(_process.stdout);
    listen(_process.stderr);
    _process.exitCode.then((code) {
      _append('[process exited with code $code]');
    });
  }

  static Future<TerminalSession> start({String cwd = ''}) async {
    final shellPath = Platform.isWindows
        ? (Platform.environment['COMSPEC'] ?? 'cmd.exe')
        : (Platform.environment['SHELL'] ?? '/bin/bash');
    final args = Platform.isWindows ? <String>[] : <String>[];
    final process = await Process.start(
      shellPath,
      args,
      workingDirectory: cwd.trim().isEmpty ? null : cwd,
      environment: {
        ...Platform.environment,
        'TERM': 'dumb',
        'PS1': '',
        'CLICOLOR': '0',
      },
    );
    return TerminalSession._(process);
  }

  Stream<String> get lines => _lines.stream;

  bool get running => !_closed;

  void _append(String line) {
    if (line.isEmpty) return;
    log.add(line);
    if (log.length > 2000) log.removeRange(0, log.length - 2000);
    if (!_lines.isClosed) _lines.add(line);
  }

  Future<void> run(String command) async {
    if (_closed || command.trim().isEmpty) return;
    _append('\$ $command');
    _process.stdin.writeln(command);
    await _process.stdin.flush();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    try {
      _process.stdin.writeln('exit');
      await _process.stdin.flush();
    } catch (_) {}
    _process.kill(ProcessSignal.sigterm);
    await _lines.close();
  }
}

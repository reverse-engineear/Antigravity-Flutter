import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A long-lived shell used by the terminal panel. On Linux and macOS the shell
/// runs under `script`, which allocates a real pseudo-terminal, so prompts,
/// colors, `read` and full-screen programs behave like a normal terminal.
/// Commands are written to stdin, so `cd` and exported variables persist.
class TerminalSession {
  final Process _process;
  final List<String> log = [];
  final StreamController<String> _lines = StreamController<String>.broadcast();
  final List<StreamSubscription<String>> _subscriptions = [];
  bool _closed = false;
  final bool pty;

  TerminalSession._(this._process, {required this.pty}) {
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

  static Future<bool> _hasScript() async {
    try {
      final result = await Process.run('which', ['script']);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  static Future<TerminalSession> start({
    String cwd = '',
    String shell = '',
    Map<String, String> env = const {},
  }) async {
    final requested = shell.trim();
    final shellPath = requested.isNotEmpty
        ? requested
        : Platform.isWindows
            ? (Platform.environment['COMSPEC'] ?? 'cmd.exe')
            : (Platform.environment['SHELL'] ?? '/bin/bash');
    final directory = cwd.trim().isEmpty ? null : cwd;
    final environment = {
      ...Platform.environment,
      ...env,
      'TERM': 'xterm-256color',
      'CLICOLOR': '1',
    };

    if (!Platform.isWindows && await _hasScript()) {
      try {
        final args = Platform.isMacOS
            ? <String>['-q', '/dev/null', shellPath, '-i']
            : <String>['-qfc', shellPath, '/dev/null'];
        final process = await Process.start(
          'script',
          args,
          workingDirectory: directory,
          environment: environment,
        );
        return TerminalSession._(process, pty: true);
      } catch (_) {
        // Fall through to the pipe-backed shell.
      }
    }

    final process = await Process.start(
      shellPath,
      const <String>[],
      workingDirectory: directory,
      environment: {
        ...environment,
        'TERM': 'dumb',
        'PS1': '',
        'CLICOLOR': '0',
      },
    );
    return TerminalSession._(process, pty: false);
  }

  /// Starts a shell that already knows how to reach a remote workspace (ssh
  /// with a TTY, `wsl`, or `docker exec`). Output is piped, so full-screen
  /// programs that demand a real terminal may behave differently.
  static Future<TerminalSession> startRemote(
    List<String> command, {
    String? cwd,
    Map<String, String> env = const {},
  }) async {
    final process = await Process.start(
      command.first,
      command.sublist(1),
      workingDirectory: cwd,
      environment: {
        ...Platform.environment,
        ...env,
        'TERM': 'xterm-256color',
        'CLICOLOR': '1',
      },
    );
    return TerminalSession._(process, pty: false);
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

  /// Raw keystrokes for full-screen programs running under the PTY.
  Future<void> write(String data) async {
    if (_closed || data.isEmpty) return;
    _process.stdin.write(data);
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

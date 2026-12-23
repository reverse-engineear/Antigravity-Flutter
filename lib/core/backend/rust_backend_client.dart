import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'backend_models.dart';

class BackendUnavailableException implements Exception {
  final String message;

  const BackendUnavailableException(this.message);

  @override
  String toString() => message;
}

class BackendRpcException implements Exception {
  final int code;
  final String kind;
  final String message;

  const BackendRpcException({
    required this.code,
    required this.kind,
    required this.message,
  });

  @override
  String toString() => 'BackendRpcException($code/$kind): $message';
}

class BackendTimeoutException implements Exception {
  final String method;

  const BackendTimeoutException(this.method);

  @override
  String toString() => 'Backend request timed out: $method';
}

/// Backend contract used by Riverpod providers and feature controllers. The
/// UI depends on this abstraction, not on a concrete process implementation,
/// so tests can swap in a fake and the transport can change independently.
abstract class AgentBackend {
  Future<RustBackendInfo> info();

  Future<String> resolvePath({required String root, required String path});

  Future<BackendReadResult> readFile({
    required String root,
    required String path,
    int? maxBytes,
    int? offset,
  });

  Future<BackendWriteResult> writeFile({
    required String root,
    required String path,
    required String content,
  });

  Future<BackendEditResult> editFile({
    required String root,
    required String path,
    required String oldText,
    required String newText,
    bool replaceAll = false,
  });

  Future<BackendListResult> listDirectory({
    required String root,
    String path = '',
    int? limit,
  });

  Future<BackendSearchResult> search({
    required String root,
    required String query,
    bool regex = false,
    bool caseSensitive = false,
    List<String>? include,
    int? maxResults,
    String path = '',
  });

  Future<BackendCommandResult> runCommand({
    required String root,
    required String command,
    String cwd = '',
    int timeoutMs = 120000,
    String? shell,
    Map<String, String>? env,
  });

  Future<void> close();
}

/// Line-delimited JSON-RPC client for the Rust sidecar in `backend/`.
class RustBackendClient implements AgentBackend {
  final String? executablePath;
  final Duration requestTimeout;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  Process? _process;
  StreamSubscription<String>? _stdoutSubscription;
  StreamSubscription<String>? _stderrSubscription;
  Future<void>? _startFuture;
  String _stderrTail = '';
  int _nextId = 1;
  bool _closed = false;

  RustBackendClient({
    String? executablePath,
    this.requestTimeout = const Duration(seconds: 30),
  }) : executablePath = executablePath ?? discoverExecutable();

  static String? discoverExecutable() {
    final ext = Platform.isWindows ? '.exe' : '';
    final env = Platform.environment['ANTIGRAVITY_BACKEND']?.trim() ?? '';
    if (env.isNotEmpty && File(env).existsSync()) return env;

    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final nextToExe = '$exeDir${Platform.pathSeparator}antigravity_backend$ext';
    if (File(nextToExe).existsSync()) return nextToExe;

    final root = Directory.current.path;
    final candidates = [
      '$root${Platform.pathSeparator}backend${Platform.pathSeparator}target${Platform.pathSeparator}release${Platform.pathSeparator}antigravity_backend$ext',
      '$root${Platform.pathSeparator}backend${Platform.pathSeparator}target${Platform.pathSeparator}debug${Platform.pathSeparator}antigravity_backend$ext',
    ];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return candidate;
    }
    return null;
  }

  Future<void> _ensureStarted() async {
    if (_closed) throw const BackendUnavailableException('Backend is closed');
    if (_process != null) return;
    final executable = executablePath;
    if (executable == null || executable.trim().isEmpty) {
      throw const BackendUnavailableException(
        'Rust backend executable not found. Run tool/build_rust_backend.ps1 '
        'or set ANTIGRAVITY_BACKEND.',
      );
    }
    final start = _startFuture ??= _startProcess(executable);
    try {
      await start;
    } catch (_) {
      _startFuture = null;
      rethrow;
    }
  }

  Future<void> _startProcess(String executable) async {
    final Process process;
    try {
      process = await Process.start(
        executable,
        const [],
        runInShell: false,
        mode: ProcessStartMode.normal,
      );
    } catch (error) {
      throw BackendUnavailableException(
        'Could not start Rust backend at $executable: $error',
      );
    }
    _process = process;
    _stderrTail = '';
    _stderrSubscription = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          _stderrTail = '$_stderrTail$line\n';
          if (_stderrTail.length > 4000) {
            _stderrTail = _stderrTail.substring(_stderrTail.length - 4000);
          }
        });
    _stdoutSubscription = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          _handleLine,
          onError: (Object error) {
            _failPending(
              BackendUnavailableException('Backend stdout error: $error'),
            );
          },
        );
    unawaited(
      process.exitCode.then((code) {
        if (identical(_process, process)) {
          _process = null;
          _startFuture = null;
        }
        final detail = _stderrTail.trim();
        _failPending(
          BackendUnavailableException(
            'Rust backend exited ($code)${detail.isEmpty ? '' : ': $detail'}',
          ),
        );
      }),
    );
  }

  void _handleLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return;
      final id = (decoded['id'] as num?)?.toInt();
      if (id == null) return;
      final completer = _pending.remove(id);
      if (completer == null) return;
      final error = decoded['error'];
      if (error is Map) {
        final data = error['data'];
        final kind = data is Map
            ? '${data['kind'] ?? 'backend_error'}'
            : 'backend_error';
        completer.completeError(
          BackendRpcException(
            code: (error['code'] as num?)?.toInt() ?? -32000,
            kind: kind,
            message: '${error['message'] ?? 'Backend error'}',
          ),
        );
      } else {
        final result = decoded['result'];
        completer.complete(
          result is Map
              ? result.cast<String, dynamic>()
              : <String, dynamic>{'value': result},
        );
      }
    } catch (_) {
      // Ignore malformed lines from diagnostics; they should not wedge the
      // request map.
    }
  }

  void _failPending(Object error) {
    final pending = _pending.values.toList();
    _pending.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) completer.completeError(error);
    }
  }

  Future<Map<String, dynamic>> _request(
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    await _ensureStarted();
    final process = _process;
    if (process == null) {
      throw const BackendUnavailableException('Backend process is not running');
    }
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    try {
      process.stdin.writeln(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': id,
          'method': method,
          'params': params,
        }),
      );
      await process.stdin.flush();
    } catch (error) {
      _pending.remove(id);
      throw BackendUnavailableException('Could not write to backend: $error');
    }
    try {
      return await completer.future.timeout(requestTimeout);
    } on TimeoutException {
      _pending.remove(id);
      throw BackendTimeoutException(method);
    }
  }

  @override
  Future<RustBackendInfo> info() async {
    final result = await _request('backend.info');
    return RustBackendInfo.fromJson(result);
  }

  @override
  Future<String> resolvePath({
    required String root,
    required String path,
  }) async {
    final result = await _request('workspace.resolve', {
      'root': root,
      'path': path,
    });
    return '${result['path'] ?? ''}';
  }

  @override
  Future<BackendReadResult> readFile({
    required String root,
    required String path,
    int? maxBytes,
    int? offset,
  }) async {
    final result = await _request('fs.read', {
      'root': root,
      'path': path,
      if (maxBytes != null) 'maxBytes': maxBytes,
      if (offset != null) 'offset': offset,
    });
    return BackendReadResult.fromJson(result);
  }

  @override
  Future<BackendWriteResult> writeFile({
    required String root,
    required String path,
    required String content,
  }) async {
    final result = await _request('fs.write', {
      'root': root,
      'path': path,
      'content': content,
    });
    return BackendWriteResult.fromJson(result);
  }

  @override
  Future<BackendEditResult> editFile({
    required String root,
    required String path,
    required String oldText,
    required String newText,
    bool replaceAll = false,
  }) async {
    final result = await _request('fs.edit', {
      'root': root,
      'path': path,
      'oldText': oldText,
      'newText': newText,
      'replaceAll': replaceAll,
    });
    return BackendEditResult.fromJson(result);
  }

  @override
  Future<BackendListResult> listDirectory({
    required String root,
    String path = '',
    int? limit,
  }) async {
    final result = await _request('fs.list', {
      'root': root,
      'path': path,
      if (limit != null) 'limit': limit,
    });
    return BackendListResult.fromJson(result);
  }

  @override
  Future<BackendSearchResult> search({
    required String root,
    required String query,
    bool regex = false,
    bool caseSensitive = false,
    List<String>? include,
    int? maxResults,
    String path = '',
  }) async {
    final result = await _request('fs.search', {
      'root': root,
      'query': query,
      'regex': regex,
      'caseSensitive': caseSensitive,
      if (include != null) 'include': include,
      if (maxResults != null) 'maxResults': maxResults,
      'path': path,
    });
    return BackendSearchResult.fromJson(result);
  }

  @override
  Future<BackendCommandResult> runCommand({
    required String root,
    required String command,
    String cwd = '',
    int timeoutMs = 120000,
    String? shell,
    Map<String, String>? env,
  }) async {
    final result = await _request('shell.run', {
      'root': root,
      'command': command,
      'cwd': cwd,
      'timeoutMs': timeoutMs,
      if (shell != null) 'shell': shell,
      if (env != null) 'env': env,
    });
    return BackendCommandResult.fromJson(result);
  }

  @override
  Future<void> close() async {
    _closed = true;
    final process = _process;
    _process = null;
    _startFuture = null;
    await _stdoutSubscription?.cancel();
    await _stderrSubscription?.cancel();
    _stdoutSubscription = null;
    _stderrSubscription = null;
    if (process != null) {
      try {
        await process.stdin.close();
      } catch (_) {}
      try {
        await process.exitCode.timeout(const Duration(milliseconds: 500));
      } on TimeoutException {
        process.kill();
      }
    }
    _failPending(const BackendUnavailableException('Backend closed'));
  }
}

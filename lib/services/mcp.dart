import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models.dart';
import 'tools.dart';

/// Raised for protocol, transport and server-side MCP failures.
class McpException implements Exception {
  final String message;
  McpException(this.message);

  @override
  String toString() => message;
}

class McpToolInfo {
  final String server;
  final String name;
  final String description;
  final Map<String, dynamic> inputSchema;
  final String namespaced;

  McpToolInfo({
    required this.server,
    required this.name,
    required this.description,
    required this.inputSchema,
    required this.namespaced,
  });
}

abstract class McpConnection {
  Future<Map<String, dynamic>> request(
    String method, [
    Map<String, dynamic>? params,
  ]);

  Future<void> notify(String method, [Map<String, dynamic>? params]);

  List<String> get log;

  Future<void> close();
}

// ---------------------------------------------------------------------------
// stdio transport
// ---------------------------------------------------------------------------

class StdioMcpConnection implements McpConnection {
  final Process _process;
  final Duration timeout;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  final List<String> _log = [];
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  int _nextId = 1;
  bool _closed = false;

  StdioMcpConnection._(this._process, this.timeout) {
    _subscriptions.add(
      _process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_onLine, onError: (Object e) => _failAll('$e')),
    );
    _subscriptions.add(
      _process.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_onStderr, onError: (Object e) => _onStderr('$e')),
    );
    _process.exitCode.then((code) {
      _failAll('MCP server exited with code $code');
    });
  }

  static Future<StdioMcpConnection> start(
    McpServerConfig config,
    Duration timeout,
  ) async {
    if (config.command.trim().isEmpty) {
      throw McpException('MCP server "${config.name}" has no command.');
    }
    late final Process process;
    try {
      process = await Process.start(
        config.command,
        config.args,
        environment: config.env,
        includeParentEnvironment: true,
        runInShell: false,
      );
    } on ProcessException catch (e) {
      throw McpException(
        'Could not start "${config.command}": ${e.message}',
      );
    }
    final connection = StdioMcpConnection._(process, timeout);
    return connection;
  }

  void _onStderr(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    _log.add(trimmed);
    if (_log.length > 80) _log.removeAt(0);
  }

  void _onLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    Map<String, dynamic> message;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return;
      message = decoded.cast<String, dynamic>();
    } catch (_) {
      return;
    }
    final id = message['id'];
    if (id is num || id is String) {
      final key = id is num ? id.toInt() : null;
      if (key != null && _pending.containsKey(key)) {
        final completer = _pending.remove(key)!;
        if (!completer.isCompleted) completer.complete(message);
        return;
      }
      // A server-initiated request (sampling, roots). Answer so it is not left
      // hanging; this client does not implement those capabilities.
      if (message['method'] != null) {
        _write({
          'jsonrpc': '2.0',
          'id': id,
          'error': {
            'code': -32601,
            'message': 'Method not supported by antigravity-flutter',
          },
        });
      }
    }
  }

  void _write(Map<String, dynamic> message) {
    if (_closed) return;
    try {
      _process.stdin.writeln(jsonEncode(message));
    } catch (_) {}
  }

  void _failAll(String reason) {
    if (_closed) return;
    _closed = true;
    final pending = _pending.values.toList();
    _pending.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(McpException(reason));
      }
    }
  }

  @override
  Future<Map<String, dynamic>> request(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (_closed) throw McpException('MCP server is not running.');
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    _write({
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      if (params != null) 'params': params,
    });
    try {
      final response = await completer.future.timeout(timeout);
      if (response['error'] != null) {
        final error = response['error'];
        final message =
            error is Map ? (error['message'] ?? error).toString() : '$error';
        throw McpException('$method failed: $message');
      }
      final result = response['result'];
      return result is Map
          ? result.cast<String, dynamic>()
          : <String, dynamic>{};
    } on TimeoutException {
      _pending.remove(id);
      throw McpException(
        'MCP request "$method" timed out after ${timeout.inSeconds}s.',
      );
    }
  }

  @override
  Future<void> notify(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    _write({
      'jsonrpc': '2.0',
      'method': method,
      if (params != null) 'params': params,
    });
  }

  @override
  List<String> get log => List.unmodifiable(_log);

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    try {
      await _process.stdin.close();
    } catch (_) {}
    _process.kill();
    final pending = _pending.values.toList();
    _pending.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(McpException('MCP connection closed.'));
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Streamable HTTP transport
// ---------------------------------------------------------------------------

class HttpMcpConnection implements McpConnection {
  final Uri url;
  final Map<String, String> headers;
  final Duration timeout;
  final http.Client _client;
  final List<String> _log = [];
  int _nextId = 1;
  String? _sessionId;
  bool _closed = false;

  HttpMcpConnection({
    required this.url,
    required this.headers,
    required this.timeout,
    http.Client? client,
  }) : _client = client ?? http.Client();

  Map<String, String> get _requestHeaders => {
        'content-type': 'application/json',
        'accept': 'application/json, text/event-stream',
        ...headers,
        if (_sessionId != null) 'mcp-session-id': _sessionId!,
      };

  @override
  Future<Map<String, dynamic>> request(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (_closed) throw McpException('MCP connection is closed.');
    final id = _nextId++;
    final body = {
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      if (params != null) 'params': params,
    };
    try {
      final response = await _client
          .post(url, headers: _requestHeaders, body: jsonEncode(body))
          .timeout(timeout);
      _captureSession(response);
      if (response.statusCode == 202 || response.statusCode == 204) {
        return <String, dynamic>{};
      }
      if (response.statusCode >= 400) {
        throw McpException(
          '$method failed with HTTP ${response.statusCode}: '
          '${_short(response.body)}',
        );
      }
      final message = _decodeResponse(response);
      if (message['error'] != null) {
        final error = message['error'];
        final text =
            error is Map ? (error['message'] ?? error).toString() : '$error';
        throw McpException('$method failed: $text');
      }
      final result = message['result'];
      return result is Map
          ? result.cast<String, dynamic>()
          : <String, dynamic>{};
    } on TimeoutException {
      throw McpException(
        'MCP request "$method" timed out after ${timeout.inSeconds}s.',
      );
    } on http.ClientException catch (e) {
      throw McpException('$method failed: ${e.message}');
    }
  }

  void _captureSession(http.Response response) {
    final session = response.headers['mcp-session-id'];
    if (session != null && session.isNotEmpty) _sessionId = session;
  }

  Map<String, dynamic> _decodeResponse(http.Response response) {
    final contentType = response.headers['content-type'] ?? '';
    final text = response.body;
    if (contentType.contains('text/event-stream')) {
      final events = <Map<String, dynamic>>[];
      for (final line in const LineSplitter().convert(text)) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('data:')) continue;
        final payload = trimmed.substring(5).trim();
        if (payload.isEmpty) continue;
        try {
          final decoded = jsonDecode(payload);
          if (decoded is Map) {
            events.add(decoded.cast<String, dynamic>());
          }
        } catch (_) {}
      }
      for (final event in events) {
        if (event['result'] != null || event['error'] != null) return event;
      }
      throw McpException('MCP server returned an empty event stream.');
    }
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) return decoded.cast<String, dynamic>();
      if (decoded is List) {
        for (final entry in decoded) {
          if (entry is Map &&
              (entry['result'] != null || entry['error'] != null)) {
            return entry.cast<String, dynamic>();
          }
        }
      }
    } catch (_) {}
    throw McpException('MCP server returned an unreadable response: '
        '${_short(text)}');
  }

  static String _short(String text) =>
      text.length > 400 ? '${text.substring(0, 400)}…' : text;

  @override
  Future<void> notify(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    try {
      final response = await _client
          .post(
            url,
            headers: _requestHeaders,
            body: jsonEncode({
              'jsonrpc': '2.0',
              'method': method,
              if (params != null) 'params': params,
            }),
          )
          .timeout(timeout);
      _captureSession(response);
    } catch (_) {
      // Notifications are fire-and-forget; a server may legitimately drop the
      // connection right after replying to initialize.
    }
  }

  @override
  List<String> get log => List.unmodifiable(_log);

  @override
  Future<void> close() async {
    _closed = true;
    _client.close();
  }
}

// ---------------------------------------------------------------------------
// Manager
// ---------------------------------------------------------------------------

class McpServerState {
  final McpServerConfig config;
  McpConnection? connection;
  String status = 'disabled'; // disabled | invalid | connecting | ready | error
  String? error;
  List<McpToolInfo> tools = [];

  McpServerState(this.config);

  bool get ready => status == 'ready';
  List<String> get log => connection?.log ?? const [];
}

class McpManager {
  static const clientName = 'antigravity-flutter';
  static const clientVersion = '0.2.0';
  static const protocolVersion = '2025-06-18';

  final Map<String, McpServerState> _states = {};
  final Map<String, McpToolInfo> _toolsByName = {};
  String _signature = '';
  bool _syncing = false;
  Future<void>? _syncFuture;

  /// Called after a connect attempt finishes so the UI can refresh.
  void Function()? onChanged;

  List<McpServerState> get servers => _states.values.toList(growable: false);

  List<McpToolInfo> get tools => _toolsByName.values.toList(growable: false);

  List<ToolSpec> get toolSpecs => [
        for (final tool in _toolsByName.values)
          ToolSpec(
            tool.namespaced,
            '${tool.description.isEmpty ? tool.name : tool.description} '
            '(MCP server: ${tool.server})',
            _normalizeSchema(tool.inputSchema),
          ),
      ];

  int get readyCount => servers.where((s) => s.ready).length;

  Map<String, dynamic> _normalizeSchema(Map<String, dynamic> schema) {
    final copy = Map<String, dynamic>.from(schema);
    copy.remove(r'$schema');
    copy.remove(r'$id');
    copy.remove('additionalProperties');
    if (copy['type'] == null) copy['type'] = 'object';
    if (copy['type'] == 'object' && copy['properties'] == null) {
      copy['properties'] = <String, dynamic>{};
    }
    return copy;
  }

  /// Reconciles the live connections with the configured server list. Cheap
  /// when nothing changed; otherwise closes stale connections and reconnects.
  Future<void> sync(List<McpServerConfig> configs) {
    final active = configs.where((c) => c.enabled && c.isValid).toList();
    final signature = active.map((c) => c.signature).join('\u0003');
    if (signature == _signature && _states.length == configs.length) {
      return _syncFuture ?? Future.value();
    }
    _signature = signature;
    _syncFuture = _sync(configs, active);
    return _syncFuture!;
  }

  Future<void> _sync(
    List<McpServerConfig> configs,
    List<McpServerConfig> active,
  ) async {
    if (_syncing) return;
    _syncing = true;
    try {
      await _disposeConnections();
      _states.clear();
      _toolsByName.clear();
      for (final config in configs) {
        final state = McpServerState(config);
        if (!config.enabled) {
          state.status = 'disabled';
        } else if (!config.isValid) {
          state.status = 'invalid';
          state.error =
              config.isHttp ? 'Missing server URL.' : 'Missing command.';
        } else {
          state.status = 'connecting';
        }
        _states[config.name] = state;
      }
      onChanged?.call();
      await Future.wait(
        active.map((config) => _connect(_states[config.name]!)),
      );
    } finally {
      _syncing = false;
      onChanged?.call();
    }
  }

  Future<void> _connect(McpServerState state) async {
    final config = state.config;
    final timeout = Duration(
      milliseconds: config.timeoutMs.clamp(1000, 300000),
    );
    McpConnection? connection;
    try {
      connection = config.isHttp
          ? HttpMcpConnection(
              url: Uri.parse(config.url.trim()),
              headers: config.headers,
              timeout: timeout,
            )
          : await StdioMcpConnection.start(config, timeout);
      state.connection = connection;
      final init = await connection.request('initialize', {
        'protocolVersion': protocolVersion,
        'capabilities': {
          'roots': {'listChanged': false},
          'sampling': <String, dynamic>{},
        },
        'clientInfo': {'name': clientName, 'version': clientVersion},
      });
      final negotiated = init['protocolVersion'] as String?;
      if (negotiated != null && negotiated.isEmpty) {
        throw McpException('Server returned an empty protocol version.');
      }
      await connection.notify('notifications/initialized');

      final tools = <McpToolInfo>[];
      String? cursor;
      var pages = 0;
      do {
        final page = await connection.request(
          'tools/list',
          cursor == null ? null : {'cursor': cursor},
        );
        for (final raw in (page['tools'] as List? ?? const [])) {
          if (raw is! Map) continue;
          final map = raw.cast<String, dynamic>();
          final name = map['name']?.toString() ?? '';
          if (name.isEmpty) continue;
          final schema =
              (map['inputSchema'] as Map?)?.cast<String, dynamic>() ??
                  const <String, dynamic>{};
          final info = McpToolInfo(
            server: config.name,
            name: name,
            description: map['description']?.toString() ?? '',
            inputSchema: schema,
            namespaced: _namespace(config.name, name, tools),
          );
          tools.add(info);
        }
        cursor = page['nextCursor'] as String?;
        pages++;
      } while (cursor != null && cursor.isNotEmpty && pages < 40);

      state
        ..tools = tools
        ..status = 'ready'
        ..error = null;
      for (final tool in tools) {
        _toolsByName[tool.namespaced] = tool;
      }
    } catch (e) {
      state
        ..status = 'error'
        ..error = e.toString();
      state.connection = null;
      try {
        await connection?.close();
      } catch (_) {}
    }
  }

  /// Provider tool names are limited in practice (OpenAI: 64 chars). Keep the
  /// `mcp__server__tool` shape and disambiguate collisions deterministically.
  String _namespace(String server, String tool, List<McpToolInfo> existing) {
    final srv = _sanitize(server);
    final name = _sanitize(tool);
    var base = 'mcp__${srv}__$name';
    if (base.length > 60) {
      final hash = base.hashCode.toRadixString(36);
      base = '${base.substring(0, 52)}_$hash';
    }
    final taken = <String>{
      ...existing.map((t) => t.namespaced),
      ..._toolsByName.keys,
    };
    var candidate = base;
    var suffix = 2;
    while (taken.contains(candidate)) {
      final tail = '_$suffix';
      candidate = base.length + tail.length > 64
          ? '${base.substring(0, 64 - tail.length)}$tail'
          : '$base$tail';
      suffix++;
    }
    return candidate;
  }

  static String _sanitize(String value) {
    final cleaned = value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return cleaned.isEmpty ? 'server' : cleaned;
  }

  McpToolInfo? _find(String namespaced) => _toolsByName[namespaced];

  Future<ToolResult> call(
    String namespaced,
    Map<String, dynamic> args,
  ) async {
    final tool = _find(namespaced);
    if (tool == null) {
      return ToolResult('Unknown MCP tool "$namespaced".', failed: true);
    }
    final state = _states[tool.server];
    final connection = state?.connection;
    if (state == null || connection == null || !state.ready) {
      return ToolResult(
        'MCP server "${tool.server}" is not connected.',
        failed: true,
      );
    }
    try {
      final result = await connection.request('tools/call', {
        'name': tool.name,
        'arguments': args,
      });
      final output = _renderContent(result);
      return ToolResult(
        output.isEmpty ? '(no output)' : output,
        failed: result['isError'] == true,
      );
    } catch (e) {
      return ToolResult(
        'MCP tool "$namespaced" failed: $e',
        failed: true,
      );
    }
  }

  String _renderContent(Map<String, dynamic> result) {
    final buffer = StringBuffer();
    final content = result['content'];
    if (content is List) {
      for (final item in content) {
        if (item is! Map) continue;
        final map = item.cast<String, dynamic>();
        final type = map['type']?.toString() ?? '';
        switch (type) {
          case 'text':
            buffer.writeln(map['text']?.toString() ?? '');
          case 'image':
            buffer.writeln(
              '[image ${map['mimeType'] ?? 'image'}, '
              '${_approxBytes(map['data'])}]',
            );
          case 'audio':
            buffer.writeln(
              '[audio ${map['mimeType'] ?? 'audio'}, '
              '${_approxBytes(map['data'])}]',
            );
          case 'resource':
            final resource = map['resource'];
            if (resource is Map) {
              final uri = resource['uri']?.toString() ?? '(resource)';
              final text = resource['text']?.toString();
              buffer
                  .writeln(text == null ? '[resource $uri]' : '[$uri]\n$text');
            } else {
              buffer.writeln('[resource]');
            }
          default:
            buffer.writeln(jsonEncode(map));
        }
      }
    }
    final structured = result['structuredContent'];
    if (structured is Map && buffer.isEmpty) {
      buffer.writeln(const JsonEncoder.withIndent('  ').convert(structured));
    }
    final raw = buffer.toString().trim();
    return raw.length > 30000 ? '${raw.substring(0, 30000)}\n… truncated' : raw;
  }

  String _approxBytes(Object? data) {
    if (data is String && data.isNotEmpty) {
      // base64: 3 bytes per 4 chars
      final bytes = (data.length * 3) ~/ 4;
      return '~${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return 'binary';
  }

  Future<void> refresh() async {
    final configs = servers.map((s) => s.config).toList();
    _signature = '';
    await sync(configs);
  }

  Future<void> _disposeConnections() async {
    final connections = <McpConnection>[];
    for (final state in _states.values) {
      final connection = state.connection;
      if (connection != null) connections.add(connection);
      state.connection = null;
    }
    await Future.wait(connections.map((c) => c.close().catchError((_) {})));
  }

  Future<void> dispose() async {
    _signature = '';
    await _disposeConnections();
    _states.clear();
    _toolsByName.clear();
  }
}

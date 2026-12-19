import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../models/models.dart';
import './egress.dart';
import './tools.dart';

/// Splits a command line into arguments, honouring single and double quotes so
/// a path with spaces survives the Add MCP form.
List<String> splitCommandLine(String input) {
  final parts = <String>[];
  final buffer = StringBuffer();
  String? quote;
  var started = false;
  for (final rune in input.runes) {
    final char = String.fromCharCode(rune);
    if (quote != null) {
      if (char == quote) {
        quote = null;
      } else {
        buffer.write(char);
      }
      continue;
    }
    if (char == '"' || char == "'") {
      quote = char;
      started = true;
      continue;
    }
    if (char == ' ' || char == '\t') {
      if (started) {
        parts.add(buffer.toString());
        buffer.clear();
        started = false;
      }
      continue;
    }
    buffer.write(char);
    started = true;
  }
  if (started) parts.add(buffer.toString());
  return parts;
}

/// Parses MCP server definitions from the JSON shapes other clients use:
///
/// ```json
/// {"mcpServers": {"filesystem": {"command": "npx", "args": ["-y", "..."]}}}
/// ```
///
/// A bare map of name → config, or a single config carrying `name`, also work.
/// Used by the Import JSON action so a server shown in another client's docs
/// can be registered without retyping every field.
List<McpServerConfig> parseMcpConfigJson(String text) {
  final decoded = jsonDecode(text);
  if (decoded is! Map) {
    throw const FormatException('Expected a JSON object.');
  }

  Map<String, dynamic>? configMap;
  String? inferredName;

  final servers = decoded['mcpServers'];
  if (servers is Map) {
    // {"mcpServers": {"name": {...}}}
    final result = <McpServerConfig>[];
    for (final entry in servers.entries) {
      if (entry.value is! Map) continue;
      result.add(
        _mcpConfigFromJson(
          entry.key.toString(),
          (entry.value as Map).cast<String, dynamic>(),
        ),
      );
    }
    if (result.isNotEmpty) return result;
  }

  final direct = decoded.cast<String, dynamic>();
  if (direct['command'] != null ||
      direct['url'] != null ||
      direct['transport'] != null ||
      direct['type'] != null) {
    configMap = direct;
    inferredName = direct['name']?.toString();
  } else {
    // {"name": {"command": ...}, ...}
    final result = <McpServerConfig>[];
    for (final entry in direct.entries) {
      if (entry.value is! Map) continue;
      result.add(
        _mcpConfigFromJson(
          entry.key.toString(),
          (entry.value as Map).cast<String, dynamic>(),
        ),
      );
    }
    if (result.isNotEmpty) return result;
  }

  if (configMap == null) {
    throw const FormatException('No MCP server definitions found.');
  }
  final name = (inferredName ?? '').trim();
  if (name.isEmpty) {
    throw const FormatException('The server needs a name.');
  }
  return [_mcpConfigFromJson(name, configMap)];
}

McpServerConfig _mcpConfigFromJson(String name, Map<String, dynamic> json) {
  final rawCommand = json['command']?.toString().trim() ?? '';
  var args = (json['args'] as List?)?.map((e) => e.toString()).toList() ?? [];
  var command = rawCommand;
  if (args.isEmpty && rawCommand.contains(' ')) {
    final parts = splitCommandLine(rawCommand);
    if (parts.isNotEmpty) {
      command = parts.first;
      args = parts.sublist(1);
    }
  }
  final url = json['url']?.toString().trim() ?? '';
  final type = (json['transport'] ?? json['type'])?.toString().toLowerCase();
  final transport =
      url.isNotEmpty ||
          type == 'http' ||
          type == 'streamable-http' ||
          type == 'streamablehttp'
      ? 'http'
      : 'stdio';
  Map<String, String> asStringMap(Object? value) =>
      (value as Map?)?.map((k, v) => MapEntry(k.toString(), v.toString())) ??
      <String, String>{};
  return McpServerConfig(
    name: (json['name']?.toString().trim().isNotEmpty ?? false)
        ? json['name'].toString().trim()
        : name,
    transport: transport,
    command: command,
    args: args,
    env: asStringMap(json['env']),
    url: url,
    headers: asStringMap(json['headers']),
    enabled: json['enabled'] as bool? ?? json['disabled'] != true,
    timeoutMs:
        (json['timeoutMs'] as num?)?.toInt() ??
        (json['timeout'] as num?)?.toInt() ??
        30000,
  );
}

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

  /// Workspace advertised for `roots/list`.
  String rootsPath = '';

  /// Called for server notifications such as `notifications/tools/list_changed`.
  void Function(String method, Map<String, dynamic>? params)? onNotification;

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
      throw McpException('Could not start "${config.command}": ${e.message}');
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
      // A server-initiated request. Answer `ping` and `roots/list`, and reply
      // with a JSON-RPC error for capabilities this client does not implement
      // (sampling, elicitation) so the server never hangs.
      final method = message['method']?.toString();
      if (method != null) {
        unawaited(_answerServerRequest(id, method));
      }
      return;
    }
    final method = message['method']?.toString();
    if (method != null) {
      _log.add('[notify] $method');
      if (_log.length > 80) _log.removeAt(0);
      final params = message['params'];
      onNotification?.call(
        method,
        params is Map ? params.cast<String, dynamic>() : null,
      );
    }
  }

  Future<void> _answerServerRequest(Object id, String method) async {
    try {
      final result = switch (method) {
        'ping' => <String, dynamic>{},
        'roots/list' => {
          'roots': [
            if (rootsPath.trim().isNotEmpty)
              {
                'uri': Uri.file(rootsPath).toString(),
                'name': rootsPath.split(Platform.pathSeparator).last,
              },
          ],
        },
        _ => throw McpException('Method not supported: $method'),
      };
      _write({'jsonrpc': '2.0', 'id': id, 'result': result});
    } catch (_) {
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
        final message = error is Map
            ? (error['message'] ?? error).toString()
            : '$error';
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
  Future<void> notify(String method, [Map<String, dynamic>? params]) async {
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

  /// Supplies OAuth headers for the configured resource, or an empty map.
  final Future<Map<String, String>> Function()? authHeaders;

  /// Invoked when the server answers 401 so the caller can start sign-in.
  void Function()? onUnauthorized;

  HttpMcpConnection({
    required this.url,
    required this.headers,
    required this.timeout,
    http.Client? client,
    this.authHeaders,
  }) : _client = client ?? http.Client();

  Future<Map<String, String>> _requestHeaders() async {
    Map<String, String> auth = const {};
    if (authHeaders != null) {
      try {
        auth = await authHeaders!.call();
      } catch (_) {
        auth = const {};
      }
    }
    return {
      'content-type': 'application/json',
      'accept': 'application/json, text/event-stream',
      ...headers,
      ...auth,
      if (_sessionId != null) 'mcp-session-id': _sessionId!,
    };
  }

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
          .post(url, headers: await _requestHeaders(), body: jsonEncode(body))
          .timeout(timeout);
      _captureSession(response);
      if (response.statusCode == 202 || response.statusCode == 204) {
        return <String, dynamic>{};
      }
      if (response.statusCode == 401) {
        onUnauthorized?.call();
        throw McpException(
          '$method failed with HTTP 401: sign-in required for ${url.host}.',
        );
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
        final text = error is Map
            ? (error['message'] ?? error).toString()
            : '$error';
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
    throw McpException(
      'MCP server returned an unreadable response: '
      '${_short(text)}',
    );
  }

  static String _short(String text) =>
      text.length > 400 ? '${text.substring(0, 400)}…' : text;

  @override
  Future<void> notify(String method, [Map<String, dynamic>? params]) async {
    try {
      final response = await _client
          .post(
            url,
            headers: await _requestHeaders(),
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

class McpResourceInfo {
  final String server;
  final String uri;
  final String name;
  final String description;
  final String mimeType;

  const McpResourceInfo({
    required this.server,
    required this.uri,
    this.name = '',
    this.description = '',
    this.mimeType = '',
  });
}

class McpPromptInfo {
  final String server;
  final String name;
  final String description;

  const McpPromptInfo({
    required this.server,
    required this.name,
    this.description = '',
  });
}

class McpServerState {
  final McpServerConfig config;
  McpConnection? connection;
  String status = 'disabled'; // disabled | invalid | connecting | ready | error
  String? error;
  List<McpToolInfo> tools = [];
  List<McpResourceInfo> resources = [];
  List<McpPromptInfo> prompts = [];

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
  final Set<String> _refreshing = {};
  String _signature = '';

  /// Workspace advertised to servers through `roots/list`.
  String workspace = '';

  /// Supplies OAuth headers for a remote server URL.
  Future<Map<String, String>> Function(Uri url)? authorization;

  /// Optional network egress policy for HTTP MCP servers (SEC-03). When it
  /// denies the server URL the connection fails before any socket is opened.
  EgressDecision Function(Uri uri)? egressCheck;

  /// Optional `PROXY host:port` value for HTTP MCP clients.
  String? Function(Uri uri)? proxyFor;

  /// Called with the server name when a remote server answers 401.
  void Function(String name)? onUnauthorized;

  bool _syncing = false;
  Future<void>? _syncFuture;
  List<McpServerConfig>? _requested;

  /// Last known tool schemas per server name, keyed by config signature. They
  /// let a restarted app expose the same tool list immediately while the
  /// connection is still coming up, and are refreshed after every connect.
  final Map<String, Map<String, dynamic>> _schemaCache = {};

  /// Called when the cached schemas change so the app can persist them.
  void Function()? onCacheChanged;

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

  Map<String, dynamic> exportSchemaCache() => {
    'servers': {
      for (final entry in _schemaCache.entries) entry.key: entry.value,
    },
  };

  void loadSchemaCache(Map<String, dynamic>? json) {
    _schemaCache.clear();
    final servers = json?['servers'];
    if (servers is Map) {
      for (final entry in servers.entries) {
        if (entry.value is Map) {
          _schemaCache[entry.key.toString()] = (entry.value as Map)
              .cast<String, dynamic>();
        }
      }
    }
  }

  List<McpToolInfo> _filterAllowed(
    McpServerConfig config,
    List<McpToolInfo> tools,
  ) {
    if (config.allowedTools.isEmpty) return tools;
    final allowed = config.allowedTools
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty)
        .toSet();
    return tools
        .where(
          (tool) =>
              allowed.contains(tool.name) || allowed.contains(tool.namespaced),
        )
        .toList();
  }

  List<McpToolInfo> _cachedTools(McpServerState state) {
    final cached = _schemaCache[state.config.name];
    if (cached == null || cached['signature'] != state.config.signature) {
      return const [];
    }
    final raw = cached['tools'];
    if (raw is! List) return const [];
    final tools = <McpToolInfo>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final map = item.cast<String, dynamic>();
      final name = map['name']?.toString() ?? '';
      if (name.isEmpty) continue;
      final namespaced = map['namespaced']?.toString().isNotEmpty == true
          ? map['namespaced'].toString()
          : _namespace(state.config.name, name, tools);
      tools.add(
        McpToolInfo(
          server: state.config.name,
          name: name,
          description: map['description']?.toString() ?? '',
          inputSchema:
              (map['inputSchema'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{},
          namespaced: namespaced,
        ),
      );
    }
    return _filterAllowed(state.config, tools);
  }

  void _cacheTools(McpServerConfig config, List<McpToolInfo> tools) {
    _schemaCache[config.name] = {
      'signature': config.signature,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
      'tools': [
        for (final tool in tools)
          {
            'name': tool.name,
            'description': tool.description,
            'inputSchema': tool.inputSchema,
            'namespaced': tool.namespaced,
          },
      ],
    };
    onCacheChanged?.call();
  }

  /// Reconciles the live connections with the configured server list. Cheap
  /// when nothing changed; otherwise closes stale connections and reconnects.
  ///
  /// Requests that arrive while a reconcile is running are coalesced into one
  /// follow-up pass. Without that, toggling two servers quickly used to drop
  /// the second change and leave the row stuck on its previous status.
  Future<void> sync(List<McpServerConfig> configs) {
    _requested = List.of(configs);
    if (_syncing) return _syncFuture ?? Future.value();
    final future = _drain();
    _syncFuture = future;
    return future;
  }

  Future<void> _drain() async {
    _syncing = true;
    try {
      while (_requested != null) {
        final configs = _requested!;
        _requested = null;
        final active = configs.where((c) => c.enabled && c.isValid).toList();
        final signature = active.map((c) => c.signature).join('\u0003');
        if (signature == _signature && _states.length == configs.length) {
          continue;
        }
        _signature = signature;
        await _disposeConnections();
        _states.clear();
        _toolsByName.clear();
        for (final config in configs) {
          final state = McpServerState(config);
          if (!config.enabled) {
            state.status = 'disabled';
          } else if (!config.isValid) {
            state.status = 'invalid';
            state.error = config.isHttp
                ? 'Missing server URL.'
                : 'Missing command.';
          } else {
            state.status = 'connecting';
            // Seed cached schemas so tools are known while connecting.
            final cached = _cachedTools(state);
            if (cached.isNotEmpty) {
              state.tools = cached;
              for (final tool in cached) {
                _toolsByName[tool.namespaced] = tool;
              }
            }
          }
          _states[config.name] = state;
        }
        onChanged?.call();
        await Future.wait(
          active.map((config) => _connect(_states[config.name]!)),
        );
      }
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
      if (config.isHttp) {
        final url = Uri.parse(config.url.trim());
        final policy = egressCheck;
        if (policy != null) {
          final decision = policy(url);
          if (!decision.allowed) {
            state
              ..status = 'error'
              ..error = decision.reason;
            onChanged?.call();
            return;
          }
        }
        http.Client? client;
        final proxy = proxyFor?.call(url);
        if (proxy != null && proxy.isNotEmpty) {
          final io = HttpClient()..findProxy = (uri) => proxy;
          client = IOClient(io);
        }
        final remote = HttpMcpConnection(
          url: url,
          headers: config.headers,
          timeout: timeout,
          client: client,
          authHeaders: authorization == null ? null : () => authorization!(url),
        );
        remote.onUnauthorized = () => onUnauthorized?.call(config.name);
        connection = remote;
      } else {
        connection = await StdioMcpConnection.start(config, timeout);
      }
      state.connection = connection;
      if (connection is StdioMcpConnection) {
        connection.rootsPath = workspace;
        connection.onNotification = (method, _) {
          state.error = null;
          if (method == 'notifications/tools/list_changed' ||
              method == 'notifications/resources/list_changed' ||
              method == 'notifications/prompts/list_changed') {
            unawaited(_refreshCapabilities(state));
          }
          onChanged?.call();
        };
      }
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

      final fetched = await _fetchTools(config, connection);
      final tools = _filterAllowed(config, fetched);

      final resources = await _fetchResources(config, connection);

      final prompts = await _fetchPrompts(config, connection);

      state
        ..tools = tools
        ..resources = resources
        ..prompts = prompts
        ..status = 'ready'
        ..error = null;
      _toolsByName.removeWhere((_, tool) => tool.server == config.name);
      for (final tool in tools) {
        _toolsByName[tool.namespaced] = tool;
      }
      _cacheTools(config, tools);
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

  Future<List<McpToolInfo>> _fetchTools(
    McpServerConfig config,
    McpConnection connection,
  ) async {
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
        tools.add(
          McpToolInfo(
            server: config.name,
            name: name,
            description: map['description']?.toString() ?? '',
            inputSchema: schema,
            namespaced: _namespace(config.name, name, tools),
          ),
        );
      }
      cursor = page['nextCursor'] as String?;
      pages++;
    } while (cursor != null && cursor.isNotEmpty && pages < 40);
    return tools;
  }

  Future<List<McpResourceInfo>> _fetchResources(
    McpServerConfig config,
    McpConnection connection,
  ) async {
    final resources = <McpResourceInfo>[];
    try {
      String? cursor;
      var pages = 0;
      do {
        final page = await connection.request(
          'resources/list',
          cursor == null ? null : {'cursor': cursor},
        );
        for (final raw in (page['resources'] as List? ?? const [])) {
          if (raw is! Map) continue;
          final map = raw.cast<String, dynamic>();
          final uri = map['uri']?.toString() ?? '';
          if (uri.isEmpty) continue;
          resources.add(
            McpResourceInfo(
              server: config.name,
              uri: uri,
              name: map['name']?.toString() ?? uri,
              description: map['description']?.toString() ?? '',
              mimeType: map['mimeType']?.toString() ?? '',
            ),
          );
        }
        cursor = page['nextCursor'] as String?;
        pages++;
      } while (cursor != null && cursor.isNotEmpty && pages < 20);
    } catch (_) {
      // Servers without the resources capability answer with an error.
    }
    return resources;
  }

  Future<List<McpPromptInfo>> _fetchPrompts(
    McpServerConfig config,
    McpConnection connection,
  ) async {
    final prompts = <McpPromptInfo>[];
    try {
      String? cursor;
      var pages = 0;
      do {
        final page = await connection.request(
          'prompts/list',
          cursor == null ? null : {'cursor': cursor},
        );
        for (final raw in (page['prompts'] as List? ?? const [])) {
          if (raw is! Map) continue;
          final map = raw.cast<String, dynamic>();
          final name = map['name']?.toString() ?? '';
          if (name.isEmpty) continue;
          prompts.add(
            McpPromptInfo(
              server: config.name,
              name: name,
              description: map['description']?.toString() ?? '',
            ),
          );
        }
        cursor = page['nextCursor'] as String?;
        pages++;
      } while (cursor != null && cursor.isNotEmpty && pages < 20);
    } catch (_) {
      // Servers without the prompts capability answer with an error.
    }
    return prompts;
  }

  /// Re-reads capabilities after the server announces a change. The new
  /// catalogue is fetched first and only then swapped in, so a tool call racing
  /// the refresh never sees an empty map; repeat notifications for one server
  /// are coalesced.
  Future<void> _refreshCapabilities(McpServerState state) async {
    final connection = state.connection;
    if (connection == null || state.status != 'ready') return;
    final config = state.config;
    if (!_refreshing.add(config.name)) return;
    try {
      final tools = await _fetchTools(config, connection);
      final resources = await _fetchResources(config, connection);
      final prompts = await _fetchPrompts(config, connection);
      final fresh = {for (final tool in tools) tool.namespaced: tool};
      for (final previous in state.tools) {
        if (!fresh.containsKey(previous.namespaced)) {
          _toolsByName.remove(previous.namespaced);
        }
      }
      _toolsByName.addAll(fresh);
      state
        ..tools = tools
        ..resources = resources
        ..prompts = prompts;
      onChanged?.call();
    } catch (e) {
      state.error = '$e';
      onChanged?.call();
    } finally {
      _refreshing.remove(config.name);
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

  Future<ToolResult> call(String namespaced, Map<String, dynamic> args) async {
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
      // The transport failed. Reconnect for the next call but do not replay
      // this call: tools can have side effects and may already have run.
      try {
        await connection.close();
      } catch (_) {}
      state.connection = null;
      await _connect(state);
      final retry = state.ready
          ? ' The server was reconnected for the next call.'
          : '';
      return ToolResult(
        'MCP tool "$namespaced" failed: $e.$retry',
        failed: true,
      );
    }
  }

  /// Closes and reconnects one server (or returns false when it is unknown or
  /// disabled). Used by the health check and the Settings reconnect action.
  Future<bool> reconnect(String name) async {
    final state = _states[name];
    if (state == null || !state.config.enabled || !state.config.isValid) {
      return false;
    }
    try {
      await state.connection?.close();
    } catch (_) {}
    state.connection = null;
    state.error = null;
    state.status = 'connecting';
    onChanged?.call();
    await _connect(state);
    return state.ready;
  }

  /// Sends `ping` to every ready server. A failed or timed-out ping triggers
  /// one reconnect; error-state servers are retried too. Returns per-server
  /// outcomes: `ok`, `reconnected`, or `failed: <reason>`.
  Future<Map<String, String>> checkHealth({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final results = <String, String>{};
    for (final state in _states.values.toList()) {
      final config = state.config;
      if (!config.enabled || !config.isValid) continue;
      if (state.ready) {
        try {
          await state.connection!.request('ping', null).timeout(timeout);
          results[config.name] = 'ok';
          continue;
        } catch (error) {
          try {
            await state.connection?.close();
          } catch (_) {}
          state.connection = null;
          await _connect(state);
          results[config.name] = state.ready
              ? 'reconnected'
              : 'failed: ${state.error ?? error}';
        }
      } else {
        await _connect(state);
        results[config.name] = state.ready
            ? 'reconnected'
            : 'failed: ${state.error ?? 'not ready'}';
      }
    }
    onChanged?.call();
    return results;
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
              buffer.writeln(
                text == null ? '[resource $uri]' : '[$uri]\n$text',
              );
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

  List<McpResourceInfo> get resources => [
    for (final state in _states.values) ...state.resources,
  ];

  List<McpPromptInfo> get prompts => [
    for (final state in _states.values) ...state.prompts,
  ];

  /// Reads one MCP resource by URI (or by `server/uri` when two servers expose
  /// the same URI). Text contents are returned inline; binary parts summarize.
  Future<ToolResult> readResource(String query) async {
    for (final state in _states.values) {
      for (final resource in state.resources) {
        if (resource.uri != query &&
            '${resource.server}/${resource.uri}' != query &&
            resource.name != query) {
          continue;
        }
        final connection = state.connection;
        if (connection == null) {
          return ToolResult(
            'MCP server ${resource.server} is not connected.',
            failed: true,
          );
        }
        try {
          final result = await connection.request('resources/read', {
            'uri': resource.uri,
          });
          final buffer = StringBuffer('${resource.name} <${resource.uri}>\n\n');
          for (final raw in (result['contents'] as List? ?? const [])) {
            if (raw is! Map) continue;
            final map = raw.cast<String, dynamic>();
            final mime = map['mimeType']?.toString() ?? resource.mimeType;
            final text = map['text']?.toString();
            if (text != null) {
              buffer.writeln(text);
            } else if (map['blob'] != null) {
              buffer.writeln(
                '[binary ${mime.isEmpty ? 'content' : mime} '
                '${_approxBytes(map['blob'])}]',
              );
            }
          }
          final text = buffer.toString().trim();
          return ToolResult(
            text.length > 30000
                ? '${text.substring(0, 30000)}\n… truncated'
                : text,
          );
        } catch (error) {
          return ToolResult(
            'Could not read ${resource.uri}: $error',
            failed: true,
          );
        }
      }
    }
    return ToolResult('No MCP resource matches "$query".', failed: true);
  }

  /// Expands an MCP prompt template into text the caller can append to a turn.
  Future<ToolResult> getPrompt(
    String name,
    Map<String, String> arguments,
  ) async {
    for (final state in _states.values) {
      for (final prompt in state.prompts) {
        if (prompt.name != name && '${prompt.server}/${prompt.name}' != name) {
          continue;
        }
        final connection = state.connection;
        if (connection == null) {
          return ToolResult(
            'MCP server ${prompt.server} is not connected.',
            failed: true,
          );
        }
        try {
          final result = await connection.request('prompts/get', {
            'name': prompt.name,
            'arguments': arguments,
          });
          final buffer = StringBuffer();
          for (final raw in (result['messages'] as List? ?? const [])) {
            if (raw is! Map) continue;
            final map = raw.cast<String, dynamic>();
            final content = map['content'];
            if (content is Map && content['text'] != null) {
              buffer.writeln(content['text']);
            }
          }
          return ToolResult(buffer.toString().trim());
        } catch (error) {
          return ToolResult(
            'Prompt ${prompt.name} failed: $error',
            failed: true,
          );
        }
      }
    }
    return ToolResult('No MCP prompt matches "$name".', failed: true);
  }

  String describeResources() {
    final all = resources;
    if (all.isEmpty) return 'No MCP resources exposed.';
    return all
        .map(
          (r) =>
              '- ${r.server}/${r.uri} · ${r.name}'
              '${r.description.isEmpty ? '' : ': ${r.description}'}',
        )
        .join('\n');
  }

  String describePrompts() {
    final all = prompts;
    if (all.isEmpty) return 'No MCP prompts exposed.';
    return all
        .map(
          (p) =>
              '- ${p.server}/${p.name}'
              '${p.description.isEmpty ? '' : ': ${p.description}'}',
        )
        .join('\n');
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

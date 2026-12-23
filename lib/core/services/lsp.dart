import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/models.dart';

/// Language Server Protocol client. A server is a child process speaking
/// JSON-RPC 2.0 with `Content-Length` framing over stdin/stdout; this file owns
/// the transport, the lifecycle and the small subset of LSP that the editor
/// actually uses (diagnostics, completion, hover, definition, formatting).

// ---------------------------------------------------------------------------
// Framing
// ---------------------------------------------------------------------------

/// Encodes one JSON-RPC message with the LSP `Content-Length` header.
List<int> encodeLspMessage(Map<String, dynamic> message) {
  final body = utf8.encode(jsonEncode(message));
  return [...utf8.encode('Content-Length: ${body.length}\r\n\r\n'), ...body];
}

/// Incremental parser for LSP stdout. Chunks can split a header or a body at
/// any byte, so the buffer is kept between calls.
class LspFramer {
  final List<int> _buffer = [];

  /// Adds a chunk and returns every complete message it finished.
  List<Map<String, dynamic>> add(List<int> chunk) {
    _buffer.addAll(chunk);
    final messages = <Map<String, dynamic>>[];
    while (true) {
      final headerEnd = _indexOfHeaderEnd();
      if (headerEnd < 0) break;
      final header = utf8.decode(
        _buffer.sublist(0, headerEnd),
        allowMalformed: true,
      );
      final match = RegExp(
        r'Content-Length:\s*(\d+)',
        caseSensitive: false,
      ).firstMatch(header);
      if (match == null) {
        // Unparseable header: drop it so the stream can resynchronise.
        _buffer.removeRange(0, headerEnd + 4);
        continue;
      }
      final length = int.parse(match.group(1)!);
      final bodyStart = headerEnd + 4;
      if (_buffer.length < bodyStart + length) break;
      final body = utf8.decode(
        _buffer.sublist(bodyStart, bodyStart + length),
        allowMalformed: true,
      );
      _buffer.removeRange(0, bodyStart + length);
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map) {
          messages.add(decoded.cast<String, dynamic>());
        }
      } catch (_) {
        // A malformed body is skipped; the next header still parses.
      }
    }
    return messages;
  }

  int _indexOfHeaderEnd() {
    for (var i = 0; i + 3 < _buffer.length; i++) {
      if (_buffer[i] == 13 &&
          _buffer[i + 1] == 10 &&
          _buffer[i + 2] == 13 &&
          _buffer[i + 3] == 10) {
        return i;
      }
    }
    return -1;
  }
}

// ---------------------------------------------------------------------------
// Models
// ---------------------------------------------------------------------------

class LspPosition {
  final int line;
  final int character;

  const LspPosition(this.line, this.character);

  factory LspPosition.fromJson(Map<String, dynamic> json) => LspPosition(
    (json['line'] as num?)?.toInt() ?? 0,
    (json['character'] as num?)?.toInt() ?? 0,
  );

  Map<String, dynamic> toJson() => {'line': line, 'character': character};

  @override
  String toString() => '${line + 1}:${character + 1}';
}

class LspRange {
  final LspPosition start;
  final LspPosition end;

  const LspRange(this.start, this.end);

  factory LspRange.fromJson(Map<String, dynamic> json) => LspRange(
    LspPosition.fromJson(
      (json['start'] as Map?)?.cast<String, dynamic>() ?? const {},
    ),
    LspPosition.fromJson(
      (json['end'] as Map?)?.cast<String, dynamic>() ?? const {},
    ),
  );

  Map<String, dynamic> toJson() => {
    'start': start.toJson(),
    'end': end.toJson(),
  };
}

enum LspSeverity { error, warning, information, hint }

class LspDiagnostic {
  final String message;
  final LspSeverity severity;
  final LspRange range;
  final String source;
  final String code;

  const LspDiagnostic({
    required this.message,
    required this.severity,
    required this.range,
    this.source = '',
    this.code = '',
  });

  /// 1-based line for the editor.
  int get line => range.start.line + 1;

  /// 1-based column for the editor.
  int get column => range.start.character + 1;

  bool get isError => severity == LspSeverity.error;

  factory LspDiagnostic.fromJson(Map<String, dynamic> json) {
    final severity = switch ((json['severity'] as num?)?.toInt() ?? 1) {
      2 => LspSeverity.warning,
      3 => LspSeverity.information,
      4 => LspSeverity.hint,
      _ => LspSeverity.error,
    };
    final code = json['code'];
    return LspDiagnostic(
      message: json['message']?.toString() ?? '',
      severity: severity,
      range: LspRange.fromJson(
        (json['range'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      source: json['source']?.toString() ?? '',
      code: code?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'range': range.toJson(),
    'severity': switch (severity) {
      LspSeverity.error => 1,
      LspSeverity.warning => 2,
      LspSeverity.information => 3,
      LspSeverity.hint => 4,
    },
    'source': source,
    'code': code,
    'message': message,
  };

  @override
  String toString() => '$line:$column ${severity.name}: $message';
}

class LspCompletion {
  final String label;
  final String detail;
  final String insertText;
  final int kind;

  const LspCompletion({
    required this.label,
    this.detail = '',
    this.insertText = '',
    this.kind = 0,
  });

  String get text => insertText.isEmpty ? label : insertText;

  factory LspCompletion.fromJson(Map<String, dynamic> json) {
    final insert = json['insertText']?.toString() ?? '';
    return LspCompletion(
      label: json['label']?.toString() ?? '',
      detail: json['detail']?.toString() ?? '',
      insertText: insert,
      kind: (json['kind'] as num?)?.toInt() ?? 0,
    );
  }
}

class LspLocation {
  final String uri;
  final LspRange range;

  const LspLocation({required this.uri, required this.range});

  factory LspLocation.fromJson(Map<String, dynamic> json) {
    // LocationLink uses `targetUri`/`targetSelectionRange`.
    final uri = json['uri']?.toString() ?? json['targetUri']?.toString() ?? '';
    final range =
        json['range'] ?? json['targetSelectionRange'] ?? json['targetRange'];
    return LspLocation(
      uri: uri,
      range: LspRange.fromJson(
        (range as Map?)?.cast<String, dynamic>() ?? const {},
      ),
    );
  }
}

/// One document symbol, flattened from the server's tree.
class LspSymbol {
  final String name;
  final int depth;
  final LspLocation location;

  const LspSymbol({required this.name, required this.location, this.depth = 0});

  int get line => location.range.start.line + 1;
}

/// One edit returned by `textDocument/formatting` or `rename`.
class LspTextEdit {
  final LspRange range;
  final String newText;

  const LspTextEdit({required this.range, required this.newText});

  factory LspTextEdit.fromJson(Map<String, dynamic> json) => LspTextEdit(
    range: LspRange.fromJson(
      (json['range'] as Map?)?.cast<String, dynamic>() ?? const {},
    ),
    newText: json['newText']?.toString() ?? '',
  );
}

/// A set of edits spanning one or more files, as returned by rename and code
/// actions. Paths are workspace-relative; edits for files outside the
/// workspace are dropped.
class LspWorkspaceEdit {
  final Map<String, List<LspTextEdit>> changes;

  const LspWorkspaceEdit([this.changes = const {}]);

  bool get isEmpty =>
      changes.isEmpty || changes.values.every((edits) => edits.isEmpty);

  int get editCount =>
      changes.values.fold(0, (sum, edits) => sum + edits.length);

  /// Sorted so the confirmation dialog has a stable order.
  List<String> get paths => changes.keys.toList()..sort();

  /// New text for [path], or null when the edit does not touch it.
  String? applyTo(String path, String text) {
    final edits = changes[path];
    if (edits == null || edits.isEmpty) return null;
    final updated = applyTextEdits(text, edits);
    return updated == text ? null : updated;
  }

  factory LspWorkspaceEdit.fromJson(dynamic json, String root) {
    final changes = <String, List<LspTextEdit>>{};
    if (json is! Map) return const LspWorkspaceEdit();

    void add(String uri, dynamic rawEdits) {
      final path = uriToPath(root, uri);
      if (path == null || rawEdits is! List) return;
      final edits = <LspTextEdit>[];
      for (final raw in rawEdits) {
        if (raw is! Map) continue;
        edits.add(LspTextEdit.fromJson(raw.cast<String, dynamic>()));
      }
      if (edits.isEmpty) return;
      changes.putIfAbsent(path, () => <LspTextEdit>[]).addAll(edits);
    }

    final map = json.cast<String, dynamic>();
    final documentChanges = map['documentChanges'];
    if (documentChanges is List) {
      for (final raw in documentChanges) {
        if (raw is! Map) continue;
        final change = raw.cast<String, dynamic>();
        final document = change['textDocument'];
        // Create/rename/delete operations are not applied by the editor.
        if (document is! Map) continue;
        final uri = document['uri']?.toString();
        if (uri == null) continue;
        add(uri, change['edits']);
      }
    }
    final flat = map['changes'];
    if (flat is Map) {
      flat.forEach((uri, edits) => add(uri.toString(), edits));
    }
    return LspWorkspaceEdit(changes);
  }
}

/// One entry in the lightbulb menu.
class LspCodeAction {
  final String title;
  final String kind;
  final bool preferred;
  final LspWorkspaceEdit edit;
  final Map<String, dynamic>? command;

  const LspCodeAction({
    required this.title,
    this.kind = '',
    this.preferred = false,
    this.edit = const LspWorkspaceEdit(),
    this.command,
  });

  bool get hasEdit => !edit.isEmpty;

  bool get hasCommand => command != null;

  String get commandId => command?['command']?.toString() ?? '';

  List<dynamic> get commandArguments {
    final arguments = command?['arguments'];
    return arguments is List ? arguments : const [];
  }

  String get detail {
    final last = kind.split('.').last;
    return preferred ? '$last · preferred' : last;
  }
}

/// Offset of a 0-based [line]/[character] position in [text].
int offsetOfPosition(String text, LspPosition position) {
  var line = 0;
  var index = 0;
  while (line < position.line && index < text.length) {
    if (text.codeUnitAt(index) == 0x0A) line++;
    index++;
  }
  if (line < position.line) return text.length;
  final end = text.indexOf('\n', index);
  final limit = end < 0 ? text.length : end;
  return (index + position.character).clamp(index, limit);
}

/// Position of [offset] in [text], the inverse of [offsetOfPosition].
LspPosition positionOfOffset(String text, int offset) {
  final clamped = offset.clamp(0, text.length);
  var line = 0;
  var lineStart = 0;
  for (var i = 0; i < clamped; i++) {
    if (text.codeUnitAt(i) == 0x0A) {
      line++;
      lineStart = i + 1;
    }
  }
  return LspPosition(line, clamped - lineStart);
}

/// Applies LSP edits to [text]. Edits are applied back to front so earlier
/// offsets stay valid; overlapping edits are dropped rather than corrupting
/// the buffer.
String applyTextEdits(String text, List<LspTextEdit> edits) {
  final sorted = [...edits]
    ..sort((a, b) {
      final line = b.range.start.line.compareTo(a.range.start.line);
      if (line != 0) return line;
      return b.range.start.character.compareTo(a.range.start.character);
    });
  var result = text;
  var lastStart = result.length + 1;
  for (final edit in sorted) {
    final start = offsetOfPosition(result, edit.range.start);
    final end = offsetOfPosition(result, edit.range.end);
    if (end < start || start >= lastStart) continue;
    result = result.replaceRange(start, end, edit.newText);
    lastStart = start;
  }
  return result;
}

/// `file://` URI for a workspace-relative path.
String pathToUri(String workspace, String relative) {
  final root = Uri.file(workspace.endsWith('/') ? workspace : '$workspace/');
  return root.resolve(relative.replaceAll('\\', '/')).toString();
}

/// Converts a `file://` URI back to a workspace-relative path. Returns `null`
/// when the file lives outside the workspace.
String? uriToPath(String workspace, String uri) {
  final parsed = Uri.tryParse(uri);
  if (parsed == null || parsed.scheme != 'file') return null;
  final filePath = parsed.toFilePath().replaceAll('\\', '/');
  final root = (workspace.endsWith('/') ? workspace : '$workspace/').replaceAll(
    '\\',
    '/',
  );
  if (!filePath.startsWith(root)) return null;
  return filePath.substring(root.length);
}

// ---------------------------------------------------------------------------
// Configuration
// ---------------------------------------------------------------------------

class LspServerConfig {
  final String name;
  final String command;
  final List<String> args;
  final List<String> extensions;
  final Map<String, String> languageIds;
  final Map<String, dynamic> initializationOptions;
  final bool enabled;

  const LspServerConfig({
    required this.name,
    required this.command,
    this.args = const [],
    this.extensions = const [],
    this.languageIds = const {},
    this.initializationOptions = const {},
    this.enabled = true,
  });

  bool get isValid => enabled && command.trim().isNotEmpty;

  String languageIdFor(String path) {
    final suffix = _suffix(path);
    return languageIds[suffix] ??
        (suffix.isEmpty ? 'plaintext' : suffix.substring(1));
  }

  bool handles(String path) {
    if (extensions.isEmpty) return false;
    final suffix = _suffix(path);
    return extensions.any((ext) {
      final normalized = ext.trim().toLowerCase();
      return normalized == suffix ||
          (normalized.startsWith('.') && normalized == suffix);
    });
  }

  static String _suffix(String path) {
    final normalized = path.replaceAll('\\', '/');
    final slash = normalized.lastIndexOf('/');
    final name = slash < 0 ? normalized : normalized.substring(slash + 1);
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot).toLowerCase();
  }

  factory LspServerConfig.fromJson(Map<String, dynamic> json) {
    final ids = <String, String>{};
    final rawIds = json['languageIds'];
    if (rawIds is Map) {
      for (final entry in rawIds.entries) {
        ids[entry.key.toString().toLowerCase()] = entry.value.toString();
      }
    }
    return LspServerConfig(
      name: json['name']?.toString() ?? '',
      command: json['command']?.toString() ?? '',
      args:
          (json['args'] as List?)?.map((a) => a.toString()).toList() ??
          const [],
      extensions:
          (json['extensions'] as List?)
              ?.map((e) => e.toString().toLowerCase())
              .toList() ??
          const [],
      languageIds: ids,
      initializationOptions:
          (json['initializationOptions'] as Map?)?.cast<String, dynamic>() ??
          const {},
      enabled: json['enabled'] as bool? ?? true,
    );
  }
}

/// Servers the editor tries when the workspace does not configure its own.
/// Each one is probed first, so a machine without `gopls` simply gets no Go
/// intelligence instead of a broken tab.
/// A copyable install/update command for the common servers. The app never
/// runs a package manager on its own: the Settings chip shows this text so a
/// missing binary is actionable without silently changing the host.
String lspInstallHint(String name) {
  switch (name.toLowerCase()) {
    case 'dart':
      return 'Ships with the Flutter/Dart SDK on PATH; run `flutter upgrade` to update.';
    case 'typescript':
    case 'typescript-language-server':
      return 'npm install -g typescript typescript-language-server';
    case 'pyright':
      return 'npm install -g pyright';
    case 'gopls':
      return 'go install golang.org/x/tools/gopls@latest';
    case 'rust-analyzer':
      return 'rustup component add rust-analyzer';
    case 'clangd':
      return 'Install clangd from your distribution (clangd package) or LLVM releases.';
    case 'bashls':
      return 'npm install -g bash-language-server';
    case 'lua':
    case 'lua-language-server':
      return 'Install lua-language-server from your package manager or its releases.';
    case 'css':
    case 'html':
    case 'json':
    case 'eslint':
      return 'npm install -g vscode-langservers-extracted (or the matching server).';
    default:
      return 'Install the command on PATH, or set command/args in .antigravity/lsp.json.';
  }
}

const List<LspServerConfig> kDefaultLspServers = [
  LspServerConfig(
    name: 'dart',
    command: 'dart',
    args: ['language-server', '--protocol=lsp'],
    extensions: ['.dart'],
    languageIds: {'.dart': 'dart'},
  ),
  LspServerConfig(
    name: 'typescript',
    command: 'typescript-language-server',
    args: ['--stdio'],
    extensions: ['.ts', '.tsx', '.js', '.jsx', '.mjs', '.cjs'],
    languageIds: {
      '.ts': 'typescript',
      '.tsx': 'typescriptreact',
      '.js': 'javascript',
      '.jsx': 'javascriptreact',
      '.mjs': 'javascript',
      '.cjs': 'javascript',
    },
  ),
  LspServerConfig(
    name: 'pyright',
    command: 'pyright-langserver',
    args: ['--stdio'],
    extensions: ['.py', '.pyi'],
    languageIds: {'.py': 'python', '.pyi': 'python'},
  ),
  LspServerConfig(
    name: 'rust-analyzer',
    command: 'rust-analyzer',
    extensions: ['.rs'],
    languageIds: {'.rs': 'rust'},
  ),
  LspServerConfig(
    name: 'gopls',
    command: 'gopls',
    args: ['serve'],
    extensions: ['.go'],
    languageIds: {'.go': 'go'},
  ),
  LspServerConfig(
    name: 'clangd',
    command: 'clangd',
    extensions: ['.c', '.h', '.cc', '.cpp', '.hpp'],
    languageIds: {
      '.c': 'c',
      '.h': 'c',
      '.cc': 'cpp',
      '.cpp': 'cpp',
      '.hpp': 'cpp',
    },
  ),
];

// ---------------------------------------------------------------------------
// Transport
// ---------------------------------------------------------------------------

class LspException implements Exception {
  final String message;
  LspException(this.message);
  @override
  String toString() => message;
}

/// One running language server process.
class LspConnection {
  final Process process;
  final String name;
  final LspFramer framer = LspFramer();
  final Map<int, Completer<dynamic>> _pending = {};
  late final StreamSubscription<List<int>> _stdout;
  late final StreamSubscription<List<int>> _stderr;
  String stderr = '';
  int _nextId = 1;
  bool _closed = false;

  /// Handles server-to-client requests; the manager answers the standard ones.
  Future<dynamic> Function(String method, Map<String, dynamic> params)?
  onRequest;

  /// Handles notifications such as `textDocument/publishDiagnostics`.
  void Function(String method, Map<String, dynamic> params)? onNotification;

  /// Called once when the process exits or the pipe breaks.
  void Function(String reason)? onExit;

  LspConnection._(this.process, this.name) {
    _stdout = process.stdout.listen(_handleBytes);
    _stderr = process.stderr.listen((bytes) {
      stderr += utf8.decode(bytes, allowMalformed: true);
      if (stderr.length > 8000) {
        stderr = stderr.substring(stderr.length - 8000);
      }
    });
    process.exitCode.then((code) {
      _failPending('Language server "$name" exited with code $code.');
      if (!_closed) {
        _closed = true;
        onExit?.call('exited with code $code');
      }
    });
  }

  static Future<LspConnection> start(
    LspServerConfig config, {
    String? root,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final directory = (root ?? '').trim();
    final Process process;
    try {
      process = await Process.start(
        config.command,
        config.args,
        workingDirectory: directory.isEmpty ? null : directory,
      );
    } catch (error) {
      throw LspException('Could not start ${config.command}: $error');
    }
    return LspConnection._(process, config.name);
  }

  void _handleBytes(List<int> bytes) {
    for (final message in framer.add(bytes)) {
      _handleMessage(message);
    }
  }

  void _handleMessage(Map<String, dynamic> message) {
    final id = message['id'];
    final method = message['method']?.toString();
    if (method != null && id == null) {
      onNotification?.call(
        method,
        (message['params'] as Map?)?.cast<String, dynamic>() ?? const {},
      );
      return;
    }
    if (method != null && id != null) {
      // Server-initiated request.
      final params =
          (message['params'] as Map?)?.cast<String, dynamic>() ?? const {};
      Future.sync(() async {
            return await onRequest?.call(method, params);
          })
          .then((result) {
            _write({'jsonrpc': '2.0', 'id': id, 'result': result});
          })
          .catchError((Object error) {
            _write({
              'jsonrpc': '2.0',
              'id': id,
              'error': {'code': -32603, 'message': '$error'},
            });
          });
      return;
    }
    if (id is num) {
      final completer = _pending.remove(id.toInt());
      if (completer == null || completer.isCompleted) return;
      final error = message['error'];
      if (error is Map) {
        completer.completeError(
          LspException(
            '${error['message'] ?? 'Language server error'}'
            '${error['code'] == null ? '' : ' (${error['code']})'}',
          ),
        );
        return;
      }
      completer.complete(message['result']);
    }
  }

  void _write(Map<String, dynamic> message) {
    if (_closed) return;
    try {
      process.stdin.add(encodeLspMessage(message));
    } catch (_) {
      // The pipe is gone; pending requests fail through the exit handler.
    }
  }

  void _failPending(String reason) {
    final pending = _pending.values.toList();
    _pending.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.completeError(LspException(reason));
      }
    }
  }

  Future<dynamic> request(
    String method, [
    Map<String, dynamic>? params,
    Duration timeout = const Duration(seconds: 20),
  ]) {
    if (_closed) {
      return Future.error(
        LspException('Language server "$name" is not running.'),
      );
    }
    final id = _nextId++;
    final completer = Completer<dynamic>();
    _pending[id] = completer;
    _write({
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      if (params != null) 'params': params,
    });
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw LspException(
          '$name did not answer $method within ${timeout.inSeconds}s.',
        );
      },
    );
  }

  void notify(String method, [Map<String, dynamic>? params]) {
    _write({
      'jsonrpc': '2.0',
      'method': method,
      if (params != null) 'params': params,
    });
  }

  Future<void> dispose({
    Duration grace = const Duration(milliseconds: 300),
  }) async {
    if (_closed) return;
    try {
      process.stdin.add(
        encodeLspMessage({
          'jsonrpc': '2.0',
          'id': _nextId++,
          'method': 'shutdown',
        }),
      );
      process.stdin.add(encodeLspMessage({'jsonrpc': '2.0', 'method': 'exit'}));
      await process.stdin.close();
    } catch (_) {
      // Nothing to say goodbye to.
    }
    _closed = true;
    _failPending('Language server "$name" was shut down.');
    // Wait for a cooperative shutdown first, then force-kill and *wait* for
    // the process to exit. Cancelling the pipes without waiting leaves the
    // child holding files on Windows after dispose returns.
    try {
      await process.exitCode.timeout(grace);
    } on TimeoutException {
      process.kill();
      try {
        await process.exitCode.timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    await _stdout.cancel();
    await _stderr.cancel();
  }
}

// ---------------------------------------------------------------------------
// Client
// ---------------------------------------------------------------------------

/// Protocol-level wrapper for one connection: initialize once, then plain
/// methods for the features the editor calls.
class LspClient {
  final LspConnection connection;
  final LspServerConfig config;
  final String root;
  final String workspaceName;
  final Map<String, dynamic> capabilities;
  final bool ready;

  LspClient._({
    required this.connection,
    required this.config,
    required this.root,
    required this.workspaceName,
    required this.capabilities,
    required this.ready,
  });

  static Future<LspClient> initialize(
    LspConnection connection,
    LspServerConfig config, {
    required String root,
    void Function(String method, Map<String, dynamic> params)? onNotification,
  }) async {
    connection.onRequest = (method, params) async {
      switch (method) {
        case 'workspace/configuration':
          final items = params['items'];
          if (items is List) return List.filled(items.length, null);
          return null;
        case 'client/registerCapability':
        case 'window/workDoneProgress/create':
        case 'workspace/workspaceFolders':
        case 'window/showMessageRequest':
          return null;
        case 'workspace/applyEdit':
          // The editor applies formatting itself; refuse silent server edits.
          return {'applied': false, 'failureReason': 'Edit not applied.'};
        default:
          throw LspException('Unsupported server request: $method');
      }
    };
    connection.onNotification = onNotification;

    final rootUri = Uri.file(root.endsWith('/') ? root : '$root/').toString();
    final result = await connection.request('initialize', {
      'processId': pid,
      'clientInfo': {'name': 'antigravity-flutter', 'version': kAppVersion},
      'rootUri': rootUri,
      'rootPath': root,
      'workspaceFolders': [
        {'uri': rootUri, 'name': _basename(root)},
      ],
      'capabilities': {
        'workspace': {
          'workspaceFolders': true,
          'workspaceEdit': {'documentChanges': false},
          'configuration': true,
        },
        'textDocument': {
          'synchronization': {'didSave': true, 'willSave': false},
          'publishDiagnostics': {
            'relatedInformation': false,
            'versionSupport': false,
          },
          'completion': {
            'completionItem': {
              'snippetSupport': false,
              'documentationFormat': ['plaintext', 'markdown'],
            },
          },
          'hover': {
            'contentFormat': ['plaintext', 'markdown'],
          },
          'definition': {'linkSupport': true},
          'references': {},
          'formatting': {},
          'documentSymbol': {'hierarchicalDocumentSymbolSupport': true},
          'rename': {'prepareSupport': false},
        },
        'window': {'workDoneProgress': false},
      },
      'initializationOptions': config.initializationOptions,
    }, const Duration(seconds: 30));

    connection.notify('initialized', {});
    final map = result is Map
        ? result.cast<String, dynamic>()
        : const <String, dynamic>{};
    return LspClient._(
      connection: connection,
      config: config,
      root: root,
      workspaceName: _basename(root),
      capabilities:
          (map['capabilities'] as Map?)?.cast<String, dynamic>() ?? const {},
      ready: true,
    );
  }

  bool supports(String feature) => capabilities.containsKey(feature);

  Map<String, dynamic> _textDocument(String path) => {
    'uri': pathToUri(root, path),
    'languageId': config.languageIdFor(path),
  };

  void didOpen(String path, String text) {
    connection.notify('textDocument/didOpen', {
      'textDocument': {..._textDocument(path), 'version': 1, 'text': text},
    });
  }

  void didChange(String path, String text, int version) {
    connection.notify('textDocument/didChange', {
      'textDocument': {..._textDocument(path), 'version': version},
      'contentChanges': [
        {'text': text},
      ],
    });
  }

  void didSave(String path, String text) {
    connection.notify('textDocument/didSave', {
      'textDocument': _textDocument(path),
      'text': text,
    });
  }

  void didClose(String path) {
    connection.notify('textDocument/didClose', {
      'textDocument': _textDocument(path),
    });
  }

  Future<List<LspCompletion>> complete(
    String path,
    LspPosition position,
  ) async {
    if (!supports('completionProvider')) return const [];
    final result = await connection.request('textDocument/completion', {
      'textDocument': _textDocument(path),
      'position': position.toJson(),
    });
    final items = switch (result) {
      Map map => map['items'] as List? ?? const [],
      List list => list,
      _ => const [],
    };
    final completions = <LspCompletion>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final completion = LspCompletion.fromJson(raw.cast<String, dynamic>());
      if (completion.label.isEmpty) continue;
      completions.add(completion);
      if (completions.length >= 200) break;
    }
    return completions;
  }

  Future<String> hover(String path, LspPosition position) async {
    if (!supports('hoverProvider')) return '';
    final result = await connection.request('textDocument/hover', {
      'textDocument': _textDocument(path),
      'position': position.toJson(),
    });
    if (result is! Map) return '';
    return _renderMarkup(result['contents']);
  }

  Future<List<LspLocation>> definition(
    String path,
    LspPosition position,
  ) async {
    if (!supports('definitionProvider')) return const [];
    final result = await connection.request('textDocument/definition', {
      'textDocument': _textDocument(path),
      'position': position.toJson(),
    });
    return _locations(result);
  }

  Future<List<LspLocation>> references(
    String path,
    LspPosition position,
  ) async {
    if (!supports('referencesProvider')) return const [];
    final result = await connection.request('textDocument/references', {
      'textDocument': _textDocument(path),
      'position': position.toJson(),
      'context': {'includeDeclaration': true},
    });
    return _locations(result);
  }

  Future<List<LspSymbol>> symbolList(String path) async {
    if (!supports('documentSymbolProvider')) return const [];
    final result = await connection.request('textDocument/documentSymbol', {
      'textDocument': _textDocument(path),
    });
    if (result is! List) return const [];
    final symbols = <LspSymbol>[];
    void walk(List items, int depth) {
      for (final raw in items) {
        if (raw is! Map) continue;
        final symbol = raw.cast<String, dynamic>();
        final name = symbol['name']?.toString() ?? '';
        if (name.isEmpty) continue;
        var uri = pathToUri(root, path);
        Map<String, dynamic> range = const {};
        final location = symbol['location'];
        if (location is Map) {
          // Flat SymbolInformation: location carries uri and range.
          uri = location['uri']?.toString() ?? uri;
          range =
              (location['range'] as Map?)?.cast<String, dynamic>() ?? const {};
        } else {
          final selection = symbol['selectionRange'] ?? symbol['range'];
          range = (selection as Map?)?.cast<String, dynamic>() ?? const {};
        }
        symbols.add(
          LspSymbol(
            name: name,
            depth: depth,
            location: LspLocation(uri: uri, range: LspRange.fromJson(range)),
          ),
        );
        final children = symbol['children'];
        if (children is List) walk(children, depth + 1);
      }
    }

    walk(result, 0);
    return symbols;
  }

  Future<String?> format(
    String path,
    String text, {
    int tabSize = 2,
    bool spaces = true,
  }) async {
    if (!supports('documentFormattingProvider')) return null;
    final result = await connection.request('textDocument/formatting', {
      'textDocument': _textDocument(path),
      'options': {'tabSize': tabSize, 'insertSpaces': spaces},
    });
    if (result is! List || result.isEmpty) return null;
    final edits = <LspTextEdit>[];
    for (final raw in result) {
      if (raw is! Map) continue;
      edits.add(LspTextEdit.fromJson(raw.cast<String, dynamic>()));
    }
    if (edits.isEmpty) return null;
    return applyTextEdits(text, edits);
  }

  Future<LspWorkspaceEdit> rename(
    String path,
    LspPosition position,
    String newName,
  ) async {
    if (!supports('renameProvider')) return const LspWorkspaceEdit();
    final result = await connection.request('textDocument/rename', {
      'textDocument': _textDocument(path),
      'position': position.toJson(),
      'newName': newName,
    });
    return LspWorkspaceEdit.fromJson(result, root);
  }

  Future<List<LspCodeAction>> codeActions(
    String path,
    LspRange range,
    List<LspDiagnostic> diagnostics,
  ) async {
    if (!supports('codeActionProvider')) return const [];
    final result = await connection.request('textDocument/codeAction', {
      'textDocument': _textDocument(path),
      'range': range.toJson(),
      'context': {
        'diagnostics': [
          for (final diagnostic in diagnostics) diagnostic.toJson(),
        ],
        'triggerKind': 1,
      },
    });
    if (result is! List) return const [];
    final actions = <LspCodeAction>[];
    for (final raw in result) {
      if (raw is! Map) continue;
      final action = raw.cast<String, dynamic>();
      final title = action['title']?.toString() ?? '';
      if (title.isEmpty) continue;
      final command = action['command'];
      actions.add(
        LspCodeAction(
          title: title,
          kind: action['kind']?.toString() ?? '',
          preferred: action['isPreferred'] == true,
          edit: LspWorkspaceEdit.fromJson(action['edit'], root),
          command: command is Map ? command.cast<String, dynamic>() : null,
        ),
      );
    }
    return actions;
  }

  Future<dynamic> executeCommand(String command, List<dynamic> arguments) =>
      connection.request('workspace/executeCommand', {
        'command': command,
        'arguments': arguments,
      });

  List<LspLocation> _locations(dynamic result) {
    final list = switch (result) {
      List list => list,
      Map map => [map],
      _ => const [],
    };
    final locations = <LspLocation>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final location = LspLocation.fromJson(raw.cast<String, dynamic>());
      if (location.uri.isEmpty) continue;
      locations.add(location);
    }
    return locations;
  }

  String _renderMarkup(dynamic contents) {
    if (contents is String) return contents.trim();
    if (contents is Map) {
      final value = contents['value']?.toString() ?? '';
      return value.trim();
    }
    if (contents is List) {
      return contents
          .map((entry) => _renderMarkup(entry))
          .where((text) => text.isNotEmpty)
          .join('\n\n')
          .trim();
    }
    return '';
  }

  static String _basename(String path) {
    final normalized = path
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'/+$'), '');
    final slash = normalized.lastIndexOf('/');
    return slash < 0 ? normalized : normalized.substring(slash + 1);
  }
}

// ---------------------------------------------------------------------------
// Manager
// ---------------------------------------------------------------------------

/// Owns the language servers for one workspace: lazy start, document sync,
/// diagnostics cache and shutdown.
class LspManager {
  final List<LspServerConfig> configs;
  final Map<String, LspClient> _clients = {};
  final Map<String, Future<LspClient?>> _starting = {};
  final Map<String, String> _failures = {};
  final Set<String> _blocked = {};
  final Map<String, int> _crashCounts = {};
  final Map<String, DateTime> _lastCrash = {};
  final Map<String, List<LspDiagnostic>> diagnostics = {};
  final Map<String, int> _versions = {};
  final Map<String, String> _texts = {};
  final Map<String, int> _published = {};
  final Set<String> _open = {};
  int _epoch = 0;

  String workspace = '';

  /// Fired whenever diagnostics change, so the editor can repaint squiggles.
  void Function(String path)? onDiagnostics;

  /// Fired when a client exits unexpectedly.
  void Function(String server, String reason)? onServerExit;

  LspManager({List<LspServerConfig>? servers})
    : configs = servers ?? kDefaultLspServers;

  bool get hasServers => configs.any((config) => config.isValid);

  LspServerConfig? configFor(String path) {
    for (final config in configs) {
      if (config.isValid && config.handles(path)) return config;
    }
    return null;
  }

  /// Running servers, for the settings/status UI.
  List<String> get runningServers => _clients.values
      .map((client) => client.config.name)
      .toList(growable: false);

  String? failureFor(String server) => _failures[server];

  List<LspDiagnostic> diagnosticsFor(String path) =>
      diagnostics[path] ?? const [];

  int get errorCount =>
      diagnostics.values.expand((list) => list).where((d) => d.isError).length;

  int get warningCount => diagnostics.values
      .expand((list) => list)
      .where((d) => d.severity == LspSeverity.warning)
      .length;

  /// Crashes seen for a server since it was last restarted explicitly.
  int crashCountFor(String server) => _crashCounts[server] ?? 0;

  /// A server that crashed twice inside the restart window stays down until the
  /// user presses *Restart servers*, so a broken binary cannot spawn-loop.
  bool isBlocked(String server) => _blocked.contains(server);

  Future<LspClient?> clientFor(String path) {
    final config = configFor(path);
    if (config == null) return Future.value(null);
    if (_blocked.contains(config.name)) return Future.value(null);
    final existing = _clients[config.name];
    if (existing != null) return Future.value(existing);
    final pending = _starting[config.name];
    if (pending != null) return pending;
    final future = _start(config);
    _starting[config.name] = future;
    return future.whenComplete(() => _starting.remove(config.name));
  }

  Future<LspClient?> _start(LspServerConfig config) async {
    _failures.remove(config.name);
    try {
      final connection = await LspConnection.start(config, root: workspace);
      final client = await LspClient.initialize(
        connection,
        config,
        root: workspace,
        onNotification: _onNotification,
      );
      // A running server can still die later. Remove it and allow one lazy
      // restart; a second crash within the window blocks it.
      connection.onExit = (reason) => _onClientExit(config, reason);
      _clients[config.name] = client;
      return client;
    } catch (error) {
      _failures[config.name] = '$error';
      return null;
    }
  }

  void _onClientExit(LspServerConfig config, String reason) {
    _clients.remove(config.name);
    _failures[config.name] = 'crashed: $reason';
    onServerExit?.call(config.name, reason);
    final now = DateTime.now();
    final last = _lastCrash[config.name];
    final withinWindow =
        last != null && now.difference(last) < const Duration(seconds: 30);
    final count = withinWindow ? (_crashCounts[config.name] ?? 1) + 1 : 1;
    _crashCounts[config.name] = count;
    _lastCrash[config.name] = now;
    final hasOpenDocs = _open.any(
      (path) => configFor(path)?.name == config.name,
    );
    if (count == 1 && hasOpenDocs) {
      // The next request starts a fresh process and reopens its document.
      _failures[config.name] = 'crashed: $reason (restarted once)';
      return;
    }
    _blocked.add(config.name);
    _failures[config.name] =
        'crashed twice: $reason. Restart servers to try again.';
  }

  void _onNotification(String method, Map<String, dynamic> params) {
    if (method != 'textDocument/publishDiagnostics') return;
    final path = uriToPath(workspace, params['uri']?.toString() ?? '');
    if (path == null) return;
    final found = <LspDiagnostic>[];
    for (final raw in (params['diagnostics'] as List? ?? const [])) {
      if (raw is! Map) continue;
      found.add(LspDiagnostic.fromJson(raw.cast<String, dynamic>()));
    }
    if (found.isEmpty) {
      diagnostics.remove(path);
    } else {
      diagnostics[path] = found;
    }
    _published[path] = ++_epoch;
    onDiagnostics?.call(path);
  }

  /// Opens the document, or syncs it when the editor already has it open with
  /// different text. Feature calls go through here so a request never runs
  /// against stale content.
  Future<void> open(String path, String text) async {
    final client = await clientFor(path);
    if (client == null) return;
    if (_open.contains(path)) {
      if (_texts[path] == text) return;
      await change(path, text);
      return;
    }
    _open.add(path);
    _versions[path] = 1;
    _texts[path] = text;
    client.didOpen(path, text);
  }

  Future<void> change(String path, String text) async {
    final client = await clientFor(path);
    if (client == null || !_open.contains(path)) return;
    final version = (_versions[path] ?? 1) + 1;
    _versions[path] = version;
    _texts[path] = text;
    client.didChange(path, text, version);
  }

  Future<void> save(String path, String text) async {
    final client = await clientFor(path);
    if (client == null || !_open.contains(path)) return;
    client.didSave(path, text);
  }

  Future<void> close(String path) async {
    final client = await clientFor(path);
    if (client != null && _open.remove(path)) {
      client.didClose(path);
    }
    _versions.remove(path);
    _texts.remove(path);
    if (diagnostics.remove(path) != null) onDiagnostics?.call(path);
  }

  Future<LspCompletionResult> completions(
    String path,
    int offset,
    String text,
  ) async {
    final client = await clientFor(path);
    if (client == null) return const LspCompletionResult();
    try {
      await open(path, text);
      final completions = await client.complete(
        path,
        positionOfOffset(text, offset),
      );
      return LspCompletionResult(
        items: completions,
        server: client.config.name,
      );
    } catch (error) {
      return LspCompletionResult(error: '$error', server: client.config.name);
    }
  }

  Future<String> hover(String path, int offset, String text) async {
    final client = await clientFor(path);
    if (client == null) return '';
    try {
      await open(path, text);
      return await client.hover(path, positionOfOffset(text, offset));
    } catch (_) {
      return '';
    }
  }

  Future<List<LspLocation>> definition(
    String path,
    int offset,
    String text,
  ) async {
    final client = await clientFor(path);
    if (client == null) return const [];
    try {
      await open(path, text);
      return await client.definition(path, positionOfOffset(text, offset));
    } catch (_) {
      return const [];
    }
  }

  Future<List<LspSymbol>> symbolsFor(String path, String text) async {
    final client = await clientFor(path);
    if (client == null) return const [];
    try {
      await open(path, text);
      return await client.symbolList(path);
    } catch (_) {
      return const [];
    }
  }

  Future<String> symbols(String path, String text) async {
    final list = await symbolsFor(path, text);
    return list
        .map(
          (symbol) =>
              '${'  ' * symbol.depth}${symbol.name} · line ${symbol.line}',
        )
        .join('\n');
  }

  Future<List<LspLocation>> references(
    String path,
    int offset,
    String text,
  ) async {
    final client = await clientFor(path);
    if (client == null) return const [];
    try {
      await open(path, text);
      return await client.references(path, positionOfOffset(text, offset));
    } catch (_) {
      return const [];
    }
  }

  /// Renames the symbol at [offset] and returns the edits to apply. The caller
  /// writes the changed files, so the editor can keep open buffers in sync.
  Future<({LspWorkspaceEdit edit, String error, String server})> rename(
    String path,
    int offset,
    String text,
    String newName,
  ) async {
    final client = await clientFor(path);
    if (client == null) {
      return (edit: const LspWorkspaceEdit(), error: '', server: '');
    }
    try {
      await open(path, text);
      final edit = await client.rename(
        path,
        positionOfOffset(text, offset),
        newName,
      );
      return (edit: edit, error: '', server: client.config.name);
    } catch (error) {
      return (
        edit: const LspWorkspaceEdit(),
        error: '$error',
        server: client.config.name,
      );
    }
  }

  /// Quick fixes and refactors for [range]; diagnostics from the cache are sent
  /// along so fixes can attach to a specific warning.
  Future<({List<LspCodeAction> actions, String error, String server})>
  codeActions(String path, int offset, String text, {int? endOffset}) async {
    final client = await clientFor(path);
    if (client == null) {
      return (actions: const <LspCodeAction>[], error: '', server: '');
    }
    try {
      await open(path, text);
      final actions = await client.codeActions(
        path,
        LspRange(
          positionOfOffset(text, offset),
          positionOfOffset(text, endOffset ?? offset),
        ),
        diagnosticsFor(path),
      );
      return (actions: actions, error: '', server: client.config.name);
    } catch (error) {
      return (
        actions: const <LspCodeAction>[],
        error: '$error',
        server: client.config.name,
      );
    }
  }

  /// Runs a server command (the second half of some code actions).
  Future<String> executeCommand(
    String path,
    String command,
    List<dynamic> arguments,
  ) async {
    final client = await clientFor(path);
    if (client == null) return '';
    try {
      await client.executeCommand(command, arguments);
      return '';
    } catch (error) {
      return '$error';
    }
  }

  /// Pushes [text] to the server and waits briefly for a diagnostics publish.
  /// Used after the agent edits a file so its tool result already carries the
  /// compiler's complaints. Returns the cached list when the server is silent.
  Future<List<LspDiagnostic>> diagnose(
    String path,
    String text, {
    Duration wait = const Duration(milliseconds: 1500),
  }) async {
    if (configFor(path) == null) return const [];
    final client = await clientFor(path);
    if (client == null) return const [];
    final seen = _published[path] ?? 0;
    if (_open.contains(path)) {
      final version = (_versions[path] ?? 1) + 1;
      _versions[path] = version;
      _texts[path] = text;
      client.didChange(path, text, version);
    } else {
      _open.add(path);
      _versions[path] = 1;
      _texts[path] = text;
      client.didOpen(path, text);
    }
    final deadline = DateTime.now().add(wait);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      if ((_published[path] ?? 0) != seen) break;
    }
    return diagnosticsFor(path);
  }

  Future<String?> format(
    String path,
    String text, {
    int tabSize = 2,
    bool insertSpaces = true,
  }) async {
    final client = await clientFor(path);
    if (client == null) return null;
    try {
      await open(path, text);
      return await client.format(
        path,
        text,
        tabSize: tabSize,
        spaces: insertSpaces,
      );
    } catch (_) {
      return null;
    }
  }

  /// Loads server definitions from `.antigravity/lsp.json`, falling back to the
  /// defaults when the file is absent.
  static Future<List<LspServerConfig>> loadConfigs(String workspace) async {
    if (workspace.trim().isEmpty) return kDefaultLspServers;
    final file = File('$workspace/.antigravity/lsp.json');
    if (!await file.exists()) return kDefaultLspServers;
    try {
      final decoded = jsonDecode(await file.readAsString());
      final servers = decoded is Map ? decoded['servers'] : decoded;
      if (servers is! List) return kDefaultLspServers;
      final configs = <LspServerConfig>[];
      for (final raw in servers) {
        if (raw is! Map) continue;
        final config = LspServerConfig.fromJson(raw.cast<String, dynamic>());
        if (config.name.isEmpty || config.command.isEmpty) continue;
        configs.add(config);
      }
      return configs.isEmpty ? kDefaultLspServers : configs;
    } catch (_) {
      return kDefaultLspServers;
    }
  }

  Future<void> dispose() async {
    for (final client in _clients.values) {
      await client.connection.dispose();
    }
    _clients.clear();
    _starting.clear();
    _blocked.clear();
    _crashCounts.clear();
    _lastCrash.clear();
    diagnostics.clear();
    _versions.clear();
    _texts.clear();
    _published.clear();
    _open.clear();
  }
}

class LspCompletionResult {
  final List<LspCompletion> items;
  final String error;
  final String server;

  const LspCompletionResult({
    this.items = const [],
    this.error = '',
    this.server = '',
  });

  bool get isEmpty => items.isEmpty;
}

// ---------------------------------------------------------------------------
// Helpers for tool results
// ---------------------------------------------------------------------------

/// Workspace-relative path for [path], or `null` when it is outside.
String? workspaceRelativePath(String workspace, String path) {
  final normalizedPath = path.replaceAll('\\', '/');
  var root = workspace.replaceAll('\\', '/');
  if (root.isEmpty) return null;
  if (!root.endsWith('/')) root = '$root/';
  if (!normalizedPath.startsWith(root)) return null;
  return normalizedPath.substring(root.length);
}

/// One-line-per-problem summary appended to a tool result. Empty when there is
/// nothing to report, so callers can test with `isNotEmpty`.
String formatDiagnosticsReport(
  String path,
  List<LspDiagnostic> diagnostics, {
  int limit = 20,
}) {
  if (diagnostics.isEmpty) return '';
  final errors = diagnostics.where((d) => d.isError).length;
  final warnings = diagnostics
      .where((d) => d.severity == LspSeverity.warning)
      .length;
  final counts = [
    if (errors > 0) '$errors error${errors == 1 ? '' : 's'}',
    if (warnings > 0) '$warnings warning${warnings == 1 ? '' : 's'}',
    if (errors == 0 && warnings == 0)
      '${diagnostics.length} notice${diagnostics.length == 1 ? '' : 's'}',
  ].join(', ');
  final lines = <String>['The language server reports $counts in $path:'];
  final sorted = [...diagnostics]
    ..sort((a, b) {
      final line = a.line.compareTo(b.line);
      return line != 0 ? line : a.column.compareTo(b.column);
    });
  for (final diagnostic in sorted.take(limit)) {
    final message = diagnostic.message.replaceAll(RegExp(r'\s+'), ' ').trim();
    lines.add(
      '  ${diagnostic.line}:${diagnostic.column} ${diagnostic.severity.name}: '
      '${message.length > 200 ? '${message.substring(0, 200)}…' : message}',
    );
  }
  if (sorted.length > limit) {
    lines.add('  … ${sorted.length - limit} more');
  }
  return lines.join('\n');
}

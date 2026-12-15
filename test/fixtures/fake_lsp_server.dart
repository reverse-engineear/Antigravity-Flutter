// A minimal language server used by lsp_test.dart. Speaks JSON-RPC 2.0 with
// `Content-Length` framing over stdin/stdout, like real LSP servers do.
import 'dart:convert';
import 'dart:io';

/// Stable answers so the test can assert on exact values.
const List<String> _completionLabels = ['alpha', 'beta', 'gamma'];

Future<void> main() async {
  final framer = _Framer();
  var initialized = false;
  var opened = <String, String>{};

  try {
    await for (final chunk in stdin) {
      for (final message in framer.add(chunk)) {
        final method = message['method']?.toString();
        final id = message['id'];
        final params =
            (message['params'] as Map?)?.cast<String, dynamic>() ?? const {};

        if (id == null) {
          // Notifications.
          if (method == 'textDocument/didOpen') {
            final doc = (params['textDocument'] as Map?)?.cast<String, dynamic>() ??
                const {};
            final uri = doc['uri']?.toString() ?? '';
            final text = doc['text']?.toString() ?? '';
            opened[uri] = text;
            _publish(uri, _diagnosticsFor(text));
          } else if (method == 'textDocument/didChange') {
            final doc = (params['textDocument'] as Map?)?.cast<String, dynamic>() ??
                const {};
            final changes = (params['contentChanges'] as List?) ?? const [];
            final uri = doc['uri']?.toString() ?? '';
            if (changes.isNotEmpty) {
              final last = changes.last;
              if (last is Map && last['text'] != null) {
                opened[uri] = last['text'].toString();
              }
            }
            _publish(uri, _diagnosticsFor(opened[uri] ?? ''));
          } else if (method == 'textDocument/didClose') {
            final doc = (params['textDocument'] as Map?)?.cast<String, dynamic>() ??
                const {};
            opened.remove(doc['uri']?.toString() ?? '');
          }
          continue;
        }

        final result = _handle(method, params, initialized, opened);
        if (method == 'initialize') initialized = true;
        _write({'jsonrpc': '2.0', 'id': id, 'result': result});
        if (method == 'exit') exit(0);
      }
    }
  } catch (error) {
    stderr.writeln('fake lsp failed: $error');
    exit(1);
  }
}

dynamic _handle(
  String? method,
  Map<String, dynamic> params,
  bool initialized,
  Map<String, String> opened,
) {
  switch (method) {
    case 'initialize':
      return {
        'capabilities': {
          'completionProvider': {'triggerCharacters': ['.']},
          'hoverProvider': true,
          'definitionProvider': true,
          'referencesProvider': true,
          'documentSymbolProvider': true,
          'documentFormattingProvider': true,
          'renameProvider': true,
          'codeActionProvider': true,
          'executeCommandProvider': {'commands': ['fake.organize']},
          'textDocumentSync': 1,
        },
        'serverInfo': {'name': 'fake-lsp', 'version': '0.1.0'},
      };
    case 'shutdown':
      return null;
    case 'textDocument/completion':
      return {
        'isIncomplete': false,
        'items': [
          for (final label in _completionLabels)
            {
              'label': label,
              'kind': 3,
              'detail': 'builtin',
              'insertText': '$label()',
            },
        ],
      };
    case 'textDocument/hover':
      final uri = (params['textDocument'] as Map?)?['uri']?.toString() ?? '';
      return {
        'contents': {
          'kind': 'plaintext',
          'value': 'hover for ${Uri.parse(uri).pathSegments.last}',
        },
      };
    case 'textDocument/definition':
      final uri = (params['textDocument'] as Map?)?['uri']?.toString() ?? '';
      return [
        {
          'uri': uri,
          'range': {
            'start': {'line': 1, 'character': 0},
            'end': {'line': 1, 'character': 4},
          },
        },
      ];
    case 'textDocument/references':
      final uri = (params['textDocument'] as Map?)?['uri']?.toString() ?? '';
      return [
        for (final line in [0, 2])
          {
            'uri': uri,
            'range': {
              'start': {'line': line, 'character': 0},
              'end': {'line': line, 'character': 3},
            },
          },
      ];
    case 'textDocument/documentSymbol':
      return [
        {
          'name': 'main',
          'kind': 12,
          'range': {
            'start': {'line': 0, 'character': 0},
            'end': {'line': 3, 'character': 0},
          },
          'selectionRange': {
            'start': {'line': 0, 'character': 0},
            'end': {'line': 0, 'character': 4},
          },
          'children': [
            {
              'name': 'helper',
              'kind': 12,
              'range': {
                'start': {'line': 2, 'character': 0},
                'end': {'line': 2, 'character': 9},
              },
              'selectionRange': {
                'start': {'line': 2, 'character': 0},
                'end': {'line': 2, 'character': 6},
              },
            },
          ],
        },
      ];
    case 'textDocument/rename':
      final uri = (params['textDocument'] as Map?)?['uri']?.toString() ?? '';
      final newName = params['newName']?.toString() ?? '';
      final sibling = uri.replaceAll('a.dart', 'b.dart');
      return {
        'documentChanges': [
          {
            'textDocument': {'uri': uri, 'version': 1},
            'edits': [
              {
                'range': {
                  'start': {'line': 0, 'character': 5},
                  'end': {'line': 0, 'character': 9},
                },
                'newText': newName,
              },
            ],
          },
          if (sibling != uri)
            {
              'textDocument': {'uri': sibling, 'version': 1},
              'edits': [
                {
                  'range': {
                    'start': {'line': 1, 'character': 0},
                    'end': {'line': 1, 'character': 4},
                  },
                  'newText': newName,
                },
              ],
            },
        ],
      };
    case 'textDocument/codeAction':
      final uri = (params['textDocument'] as Map?)?['uri']?.toString() ?? '';
      return [
        {
          'title': 'Convert to var',
          'kind': 'refactor.rewrite',
          'isPreferred': true,
          'edit': {
            'changes': {
              uri: [
                {
                  'range': {
                    'start': {'line': 0, 'character': 0},
                    'end': {'line': 0, 'character': 3},
                  },
                  'newText': 'var',
                },
              ],
            },
          },
        },
        {
          'title': 'Organize imports',
          'kind': 'source.organizeImports',
          'command': {
            'title': 'Organize imports',
            'command': 'fake.organize',
            'arguments': [],
          },
        },
      ];
    case 'workspace/executeCommand':
      return null;
    case 'textDocument/formatting':
      final uri = (params['textDocument'] as Map?)?['uri']?.toString() ?? '';
      final text = opened[uri] ?? '';
      final options = (params['options'] as Map?)?.cast<String, dynamic>() ??
          const {};
      final width = (options['tabSize'] as num?)?.toInt() ?? 2;
      final formatted = text.replaceAll('\t', ' ' * width);
      return [
        {
          'range': {
            'start': {'line': 0, 'character': 0},
            'end': {'line': _lineCount(text), 'character': 0},
          },
          'newText': formatted,
        },
      ];
    default:
      return null;
  }
}

int _lineCount(String text) => '\n'.allMatches(text).length;

List<Map<String, dynamic>> _diagnosticsFor(String text) {
  final diagnostics = <Map<String, dynamic>>[];
  final lines = text.split('\n');
  for (var index = 0; index < lines.length; index++) {
    final line = lines[index];
    final todo = line.indexOf('TODO');
    if (todo >= 0) {
      diagnostics.add({
        'range': {
          'start': {'line': index, 'character': todo},
          'end': {'line': index, 'character': todo + 4},
        },
        'severity': 2,
        'source': 'fake-lsp',
        'code': 'todo',
        'message': 'Leftover TODO on line ${index + 1}.',
      });
    }
    final broken = line.indexOf('ERROR');
    if (broken >= 0) {
      diagnostics.add({
        'range': {
          'start': {'line': index, 'character': broken},
          'end': {'line': index, 'character': broken + 5},
        },
        'severity': 1,
        'source': 'fake-lsp',
        'code': 'broken',
        'message': 'ERROR marker on line ${index + 1}.',
      });
    }
  }
  return diagnostics;
}

void _publish(String uri, List<Map<String, dynamic>> diagnostics) {
  _write({
    'jsonrpc': '2.0',
    'method': 'textDocument/publishDiagnostics',
    'params': {'uri': uri, 'diagnostics': diagnostics},
  });
}

void _write(Map<String, dynamic> message) {
  final body = utf8.encode(jsonEncode(message));
  stdout.add(utf8.encode('Content-Length: ${body.length}\r\n\r\n'));
  stdout.add(body);
}

/// Reads the framed stream incrementally so a split header or body still works.
class _Framer {
  final List<int> _buffer = [];

  List<Map<String, dynamic>> add(List<int> chunk) {
    _buffer.addAll(chunk);
    final messages = <Map<String, dynamic>>[];
    while (true) {
      final headerEnd = _headerEnd();
      if (headerEnd < 0) break;
      final header =
          utf8.decode(_buffer.sublist(0, headerEnd), allowMalformed: true);
      final match =
          RegExp(r'Content-Length:\s*(\d+)', caseSensitive: false)
              .firstMatch(header);
      if (match == null) {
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
      final decoded = jsonDecode(body);
      if (decoded is Map) messages.add(decoded.cast<String, dynamic>());
    }
    return messages;
  }

  int _headerEnd() {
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

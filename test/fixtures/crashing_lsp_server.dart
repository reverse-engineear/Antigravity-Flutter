// A language server that handshakes and then dies when a document is opened.
// Used by lsp_test.dart to prove crash detection and the restart/block policy.
import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  final framer = _Framer();
  await for (final chunk in stdin) {
    for (final message in framer.add(chunk)) {
      final method = message['method']?.toString();
      final id = message['id'];
      if (method == 'initialize' && id != null) {
        _write({
          'jsonrpc': '2.0',
          'id': id,
          'result': {
            'capabilities': {'documentFormattingProvider': true},
          },
        });
        continue;
      }
      if (method == 'shutdown' && id != null) {
        _write({'jsonrpc': '2.0', 'id': id, 'result': null});
        continue;
      }
      if (method == 'textDocument/didOpen' ||
          method == 'textDocument/didChange') {
        stderr.writeln('crashing on $method');
        exit(7);
      }
      if (method == 'exit') exit(0);
    }
  }
}

void _write(Map<String, dynamic> message) {
  final json = jsonEncode(message);
  final bytes = utf8.encode(json);
  stdout.add(utf8.encode('Content-Length: ${bytes.length}\r\n\r\n'));
  stdout.add(bytes);
}

class _Framer {
  final List<int> _buffer = [];

  List<Map<String, dynamic>> add(List<int> chunk) {
    _buffer.addAll(chunk);
    final messages = <Map<String, dynamic>>[];
    while (true) {
      final headerEnd = _indexOf([13, 10, 13, 10]);
      if (headerEnd < 0) break;
      final header = utf8.decode(_buffer.sublist(0, headerEnd));
      final match = RegExp(r'Content-Length:\s*(\d+)', caseSensitive: false)
          .firstMatch(header);
      if (match == null) {
        _buffer.removeRange(0, headerEnd + 4);
        continue;
      }
      final length = int.parse(match.group(1)!);
      final start = headerEnd + 4;
      if (_buffer.length < start + length) break;
      final body = utf8.decode(_buffer.sublist(start, start + length));
      _buffer.removeRange(0, start + length);
      final decoded = jsonDecode(body);
      if (decoded is Map) messages.add(decoded.cast<String, dynamic>());
    }
    return messages;
  }

  int _indexOf(List<int> needle) {
    for (var i = 0; i + needle.length <= _buffer.length; i++) {
      var matches = true;
      for (var j = 0; j < needle.length; j++) {
        if (_buffer[i + j] != needle[j]) {
          matches = false;
          break;
        }
      }
      if (matches) return i;
    }
    return -1;
  }
}

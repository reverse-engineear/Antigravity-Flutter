// A minimal MCP stdio server used by mcp_test.dart. Speaks newline-delimited
// JSON-RPC 2.0 over stdin/stdout, like the real `@modelcontextprotocol/*`
// servers do.
import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  final lines = stdin.transform(utf8.decoder).transform(const LineSplitter());
  await for (final line in lines) {
    if (line.trim().isEmpty) continue;
    Map<String, dynamic> message;
    try {
      message = (jsonDecode(line) as Map).cast<String, dynamic>();
    } catch (_) {
      continue;
    }
    final id = message['id'];
    final method = message['method'];
    if (id == null) continue; // notification
    final params = (message['params'] as Map?)?.cast<String, dynamic>() ?? {};

    Map<String, dynamic>? result;
    Map<String, dynamic>? error;

    switch (method) {
      case 'initialize':
        result = {
          'protocolVersion': '2025-06-18',
          'capabilities': {
            'tools': <String, dynamic>{},
          },
          'serverInfo': {'name': 'test-mcp', 'version': '0.1.0'},
        };
        break;
      case 'tools/list':
        result = {
          'tools': [
            {
              'name': 'echo',
              'description': 'Echo the given text.',
              'inputSchema': {
                'type': 'object',
                'properties': {
                  'text': {'type': 'string'},
                },
                'required': ['text'],
              },
            },
            {
              'name': 'add',
              'description': 'Add two numbers.',
              'inputSchema': {
                'type': 'object',
                'properties': {
                  'a': {'type': 'number'},
                  'b': {'type': 'number'},
                },
                'required': ['a', 'b'],
              },
            },
            {
              'name': 'fail',
              'description': 'Always fails.',
              'inputSchema': {
                'type': 'object',
                'properties': <String, dynamic>{}
              },
            },
          ],
        };
        break;
      case 'tools/call':
        final name = params['name'];
        final args =
            (params['arguments'] as Map?)?.cast<String, dynamic>() ?? {};
        switch (name) {
          case 'echo':
            result = {
              'content': [
                {'type': 'text', 'text': 'echo: ${args['text']}'},
              ],
            };
            break;
          case 'add':
            final a = (args['a'] as num?)?.toDouble() ?? 0;
            final b = (args['b'] as num?)?.toDouble() ?? 0;
            result = {
              'content': [
                {'type': 'text', 'text': '${a + b}'},
              ],
            };
            break;
          case 'fail':
            result = {
              'content': [
                {'type': 'text', 'text': 'boom'},
              ],
              'isError': true,
            };
            break;
          default:
            error = {'code': -32601, 'message': 'Unknown tool: $name'};
        }
        break;
      default:
        error = {'code': -32601, 'message': 'Method not found: $method'};
        break;
    }

    final response = <String, dynamic>{
      'jsonrpc': '2.0',
      'id': id,
      if (error != null) 'error': error,
      if (result != null) 'result': result,
    };
    stdout.writeln(jsonEncode(response));
    await stdout.flush();
  }
}

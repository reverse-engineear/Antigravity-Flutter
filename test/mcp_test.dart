import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/services/mcp.dart';
import 'package:antigravity_flutter/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// Scripted streamable-HTTP MCP endpoint. Verifies the session id is echoed on
/// requests after initialize, and mixes a plain-JSON response with an SSE one.
class HttpMcpTestServer {
  final HttpServer _server;
  final List<Map<String, dynamic>> requests = [];
  final List<Map<String, String>> requestHeaders = [];

  HttpMcpTestServer._(this._server) {
    _server.listen(_handle);
  }

  static Future<HttpMcpTestServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return HttpMcpTestServer._(server);
  }

  String get url => 'http://127.0.0.1:${_server.port}/mcp';

  Future<void> _handle(HttpRequest request) async {
    final body = await utf8.decoder.bind(request).join();
    final message = (jsonDecode(body) as Map).cast<String, dynamic>();
    requests.add(message);
    final headerMap = <String, String>{};
    request.headers.forEach((name, values) {
      headerMap[name] = values.join(',');
    });
    requestHeaders.add(headerMap);

    if (message['id'] == null) {
      request.response.statusCode = HttpStatus.accepted;
      await request.response.close();
      return;
    }

    final id = message['id'];
    final method = message['method'];
    var result = <String, dynamic>{};

    if (method == 'initialize') {
      result = {
        'protocolVersion': '2025-06-18',
        'capabilities': {'tools': <String, dynamic>{}},
        'serverInfo': {'name': 'http-test', 'version': '1.0.0'},
      };
      request.response.headers.set('mcp-session-id', 'session-42');
    } else if (method == 'tools/list') {
      // Deliberately answer with SSE rather than JSON.
      request.response.headers.contentType =
          ContentType.parse('text/event-stream');
      request.response.write(
        'event: message\n'
        'data: ${jsonEncode({
              'jsonrpc': '2.0',
              'id': id,
              'result': {
                'tools': [
                  {
                    'name': 'lookup',
                    'description': 'Look up a value.',
                    'inputSchema': {
                      'type': 'object',
                      'properties': {
                        'key': {'type': 'string'},
                      },
                      'required': ['key'],
                    },
                  },
                ],
              },
            })}\n\n',
      );
      await request.response.close();
      return;
    } else if (method == 'tools/call') {
      final params = (message['params'] as Map).cast<String, dynamic>();
      final args = (params['arguments'] as Map?)?.cast<String, dynamic>() ?? {};
      result = {
        'content': [
          {'type': 'text', 'text': 'value:${args['key']}'},
        ],
      };
    }

    request.response.headers.contentType = ContentType.json;
    request.response.write(
      jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': result}),
    );
    await request.response.close();
  }

  Future<void> close() => _server.close(force: true);
}

String get _dartExecutable {
  if (Platform.executable.endsWith('dart') ||
      Platform.executable.endsWith('dart.exe')) {
    return Platform.executable;
  }
  // `flutter test` runs the test in flutter_tester, so the resolved executable
  // is not a Dart VM. Prefer the SDK's bundled Dart when Flutter set the root.
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null && flutterRoot.isNotEmpty) {
    final bundled = File(
      '$flutterRoot/bin/cache/dart-sdk/bin/dart'
      '${Platform.isWindows ? '.exe' : ''}',
    );
    if (bundled.existsSync()) return bundled.path;
  }
  final dir = Directory(Platform.resolvedExecutable).parent;
  final cacheDart = File('${dir.path}${Platform.pathSeparator}cache${Platform
      .pathSeparator}dart-sdk${Platform.pathSeparator}bin${Platform
      .pathSeparator}dart${Platform.isWindows ? '.exe' : ''}');
  if (cacheDart.existsSync()) return cacheDart.path;

  try {
    final res = Process.runSync(
        Platform.isWindows ? 'where' : 'which', ['dart']);
    if (res.exitCode == 0 && res.stdout
        .toString()
        .trim()
        .isNotEmpty) {
      final lines = res.stdout.toString().trim().split(RegExp(r'\r?\n'));
      for (final l in lines) {
        final trimmed = l.trim();
        if (trimmed.endsWith('.exe')) return trimmed;
        if (trimmed.endsWith('.bat') && Platform.isWindows) return trimmed;
      }
    }
  } catch (_) {}
  return Platform.isWindows ? 'dart.bat' : 'dart';
}

void main() {
  test('stdio: initialize, list tools, call them, and surface isError',
      () async {
    final manager = McpManager();
    final server = McpServerConfig(
      name: 'demo',
      command: _dartExecutable,
      args: [
        '${Directory.current.path}/test/fixtures/mcp_stdio_server.dart',
      ],
      timeoutMs: 20000,
    );

    await manager.sync([server]);
    final state = manager.servers.single;
    expect(state.status, 'ready', reason: state.error);
    expect(
      state.tools.map((t) => t.name),
      containsAll(['echo', 'add', 'fail']),
    );

    final specs = manager.toolSpecs;
    final echoSpec = specs.firstWhere((s) => s.name == 'mcp__demo__echo');
    expect(echoSpec.description, contains('MCP server: demo'));
    expect(echoSpec.parameters['type'], 'object');

    final echo = await manager.call('mcp__demo__echo', {'text': 'hi'});
    expect(echo.failed, isFalse);
    expect(echo.output, 'echo: hi');

    final add = await manager.call('mcp__demo__add', {'a': 2, 'b': 3.5});
    expect(add.output, '5.5');

    final failed = await manager.call('mcp__demo__fail', {});
    expect(failed.failed, isTrue);
    expect(failed.output, 'boom');

    final unknown = await manager.call('mcp__demo__nope', {});
    expect(unknown.failed, isTrue);

    await manager.dispose();
  });

  test('http: session header, SSE list response, tool call', () async {
    final server = await HttpMcpTestServer.start();
    final manager = McpManager();
    await manager.sync([
      McpServerConfig(
        name: 'remote',
        transport: 'http',
        url: server.url,
        headers: {'authorization': 'Bearer test-token'},
        timeoutMs: 20000,
      ),
    ]);

    final state = manager.servers.single;
    expect(state.status, 'ready', reason: state.error);
    expect(state.tools.single.name, 'lookup');
    expect(manager.toolSpecs.single.name, 'mcp__remote__lookup');

    final call = await manager.call('mcp__remote__lookup', {'key': 'alpha'});
    expect(call.failed, isFalse);
    expect(call.output, 'value:alpha');

    // initialize + notifications/initialized + tools/list + resources/list +
    // prompts/list + tools/call
    expect(server.requests.length, 6);
    final afterInit = server.requestHeaders.skip(1);
    for (final headers in afterInit) {
      expect(headers['mcp-session-id'], 'session-42');
    }
    expect(
      server.requests.first['params']['clientInfo']['name'],
      'antigravity-flutter',
    );

    await manager.dispose();
    await server.close();
  });

  test('invalid and disabled configs become visible states, not exceptions',
      () async {
    final manager = McpManager();
    await manager.sync([
      McpServerConfig(name: 'blank', command: ''),
      McpServerConfig(name: 'off', command: 'whatever', enabled: false),
    ]);
    expect(manager.servers.firstWhere((s) => s.config.name == 'blank').status,
        'invalid');
    expect(manager.servers.firstWhere((s) => s.config.name == 'off').status,
        'disabled');
    await manager.dispose();
  });

  test('splitCommandLine honours quotes and collapse spaces', () {
    expect(splitCommandLine(''), isEmpty);
    expect(splitCommandLine('-y  @scope/pkg'), ['-y', '@scope/pkg']);
    expect(splitCommandLine(r'-p "/tmp/my docs" --flag'), [
      '-p',
      '/tmp/my docs',
      '--flag',
    ]);
    expect(splitCommandLine("'one two' three"), ['one two', 'three']);
    expect(splitCommandLine('  spaced   out  '), ['spaced', 'out']);
  });

  test('a sync requested mid-flight is not dropped', () async {
    // Reproduces the Plugins switch race: disable a server and immediately
    // re-enable it before the first reconcile has finished. The second request
    // must still be applied.
    final manager = McpManager();
    final config = McpServerConfig(
      name: 'flip',
      command: _dartExecutable,
      args: [
        '${Directory.current.path}/test/fixtures/mcp_stdio_server.dart',
      ],
      timeoutMs: 20000,
    );
    unawaited(manager.sync([config]));
    config.enabled = false;
    unawaited(manager.sync([config]));
    config.enabled = true;
    await manager.sync([config]);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final state = manager.servers.firstWhere((s) => s.config.name == 'flip');
    expect(state.status, 'ready', reason: state.error);
    expect(state.tools, isNotEmpty);
    await manager.dispose();
  });

  test('a missing binary is reported on the server state', () async {
    final manager = McpManager();
    await manager.sync([
      McpServerConfig(
        name: 'missing',
        command: '/nonexistent/mcp-server-binary',
        timeoutMs: 5000,
      ),
    ]);
    final state = manager.servers.single;
    expect(state.status, 'error');
    expect(state.error, contains('Could not start'));
    await manager.dispose();
  });

  test('imports mcpServers JSON, bare maps, and full command lines', () {
    final fromMap = parseMcpConfigJson('''
{
  "mcpServers": {
    "filesystem": {
      "command": "npx -y @modelcontextprotocol/server-filesystem /tmp",
      "env": {"TOKEN": "abc"}
    },
    "remote": {
      "type": "http",
      "url": "https://example.com/mcp",
      "headers": {"Authorization": "Bearer t"}
    }
  }
}
''');
    expect(fromMap, hasLength(2));
    final filesystem = fromMap.firstWhere((c) => c.name == 'filesystem');
    expect(filesystem.transport, 'stdio');
    expect(filesystem.command, 'npx');
    expect(filesystem.args,
        ['-y', '@modelcontextprotocol/server-filesystem', '/tmp']);
    expect(filesystem.env['TOKEN'], 'abc');
    final remote = fromMap.firstWhere((c) => c.name == 'remote');
    expect(remote.transport, 'http');
    expect(remote.url, 'https://example.com/mcp');
    expect(remote.headers['Authorization'], 'Bearer t');

    final bare = parseMcpConfigJson(
      '{"demo": {"command": "dart", "args": ["server.dart"]}}',
    );
    expect(bare.single.name, 'demo');
    expect(bare.single.args.single, 'server.dart');

    final single = parseMcpConfigJson('{"name": "solo", "command": "npx", '
        '"args": ["-y", "pkg"]}');
    expect(single.single.name, 'solo');
    expect(single.single.args, ['-y', 'pkg']);

    expect(
      () => parseMcpConfigJson('{"notAServer": true}'),
      throwsFormatException,
    );
    expect(
      () => parseMcpConfigJson('{"command": "npx"}'),
      throwsFormatException,
    );
    expect(() => parseMcpConfigJson('not json'), throwsFormatException);
  });

  test('a config imported from JSON connects and lists tools', () async {
    final json = jsonEncode({
      'mcpServers': {
        'imported': {
          'command': '$_dartExecutable '
              '${Directory.current.path}/test/fixtures/mcp_stdio_server.dart',
        },
      },
    });
    final config = parseMcpConfigJson(json).single;
    expect(config.command, _dartExecutable);
    expect(config.args, hasLength(1));

    final manager = McpManager();
    await manager.sync([config]);
    final state = manager.servers.single;
    expect(state.status, 'ready', reason: state.error);
    expect(state.tools.map((t) => t.name), contains('echo'));
    await manager.dispose();
  });
}

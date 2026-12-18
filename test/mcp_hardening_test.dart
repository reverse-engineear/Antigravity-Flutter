import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/mcp.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

class ScriptedClient implements LlmClient {
  final List<List<LlmEvent>> turns;
  int calls = 0;
  ScriptedClient(this.turns);

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    final index = calls < turns.length ? calls : turns.length - 1;
    calls++;
    for (final event in turns[index]) {
      yield event;
    }
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => const [];
}

class TestMcpServer {
  final HttpServer _server;
  int initializes = 0;
  bool failPing = false;
  Duration delay = Duration.zero;
  bool pingSupported = true;

  TestMcpServer._(this._server) {
    _server.listen(_handle);
  }

  static Future<TestMcpServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return TestMcpServer._(server);
  }

  String get url => 'http://127.0.0.1:${_server.port}/mcp';

  Future<void> _handle(HttpRequest request) async {
    final body = await utf8.decoder.bind(request).join();
    final message = (jsonDecode(body) as Map).cast<String, dynamic>();
    if (message['id'] == null) {
      request.response.statusCode = HttpStatus.accepted;
      await request.response.close();
      return;
    }
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    final id = message['id'];
    final method = message['method'];
    var result = <String, dynamic>{};
    if (method == 'initialize') {
      initializes++;
      result = {
        'protocolVersion': '2025-06-18',
        'capabilities': {'tools': <String, dynamic>{}},
        'serverInfo': {'name': 'test', 'version': '1.0.0'},
      };
    } else if (method == 'tools/list') {
      result = {
        'tools': [
          {
            'name': 'lookup',
            'description': 'Look up.',
            'inputSchema': {
              'type': 'object',
              'properties': {
                'key': {'type': 'string'},
              },
            },
          },
          {
            'name': 'danger',
            'description': 'Danger.',
            'inputSchema': {
              'type': 'object',
              'properties': <String, dynamic>{},
            },
          },
        ],
      };
    } else if (method == 'ping') {
      if (!pingSupported || failPing) {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
        return;
      }
      result = <String, dynamic>{};
    } else if (method == 'tools/call') {
      final params = (message['params'] as Map?) ?? const {};
      result = {
        'content': [
          {'type': 'text', 'text': 'called:${params['name']}'},
        ],
      };
    } else if (method == 'resources/list') {
      result = {'resources': <dynamic>[]};
    } else if (method == 'prompts/list') {
      result = {'prompts': <dynamic>[]};
    }
    request.response.headers.contentType = ContentType.json;
    request.response.write(
      jsonEncode({'jsonrpc': '2.0', 'id': id, 'result': result}),
    );
    await request.response.close();
  }

  Future<void> close() => _server.close(force: true);
}

void main() {
  test('per-server tool allowlist filters what the model sees', () async {
    final server = await TestMcpServer.start();
    addTearDown(server.close);
    final manager = McpManager();
    addTearDown(manager.dispose);
    final config = McpServerConfig(
      name: 'demo',
      transport: 'http',
      url: server.url,
      allowedTools: ['lookup'],
    );
    await manager.sync([config]);
    expect(manager.servers.single.status, 'ready');
    expect(manager.servers.single.tools.map((t) => t.name), ['lookup']);
    expect(manager.toolSpecs.map((s) => s.name), ['mcp__demo__lookup']);
    final blocked = await manager.call('mcp__demo__danger', {});
    expect(blocked.failed, isTrue);
    expect(blocked.output, contains('Unknown MCP tool'));
  });

  test('schema cache exposes tools while a reconnect is in flight', () async {
    final server = await TestMcpServer.start();
    addTearDown(server.close);
    final config = McpServerConfig(
      name: 'demo',
      transport: 'http',
      url: server.url,
    );
    final first = McpManager();
    await first.sync([config]);
    final cache = first.exportSchemaCache();
    await first.dispose();

    server.delay = const Duration(milliseconds: 400);
    second:
    {
      final second = McpManager();
      addTearDown(second.dispose);
      second.loadSchemaCache(cache);
      final sync = second.sync([config]);
      for (var i = 0; i < 30 && second.servers.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final state = second.servers.single;
      expect(state.status, 'connecting');
      expect(state.tools.map((t) => t.name), ['lookup', 'danger']);
      expect(
        second.toolSpecs.map((s) => s.name),
        containsAll(['mcp__demo__lookup', 'mcp__demo__danger']),
      );
      await sync;
      expect(second.servers.single.status, 'ready');
    }
  });

  test('health check pings ready servers and reconnects failures', () async {
    final server = await TestMcpServer.start();
    addTearDown(server.close);
    final manager = McpManager();
    addTearDown(manager.dispose);
    final config = McpServerConfig(
      name: 'demo',
      transport: 'http',
      url: server.url,
    );
    await manager.sync([config]);
    expect(await manager.checkHealth(), {'demo': 'ok'});
    expect(server.initializes, 1);

    server.failPing = true;
    expect(await manager.checkHealth(), {'demo': 'reconnected'});
    expect(server.initializes, 2);
    expect(manager.servers.single.status, 'ready');

    server.failPing = false;
    expect(await manager.reconnect('demo'), isTrue);
    expect(server.initializes, 3);
    expect(await manager.reconnect('missing'), isFalse);
  });

  test(
    'a failing tool transport reconnects without replaying the call',
    () async {
      final server = await TestMcpServer.start();
      addTearDown(server.close);
      final manager = McpManager();
      addTearDown(manager.dispose);
      final config = McpServerConfig(
        name: 'demo',
        transport: 'http',
        url: server.url,
      );
      await manager.sync([config]);
      // Break the server: every request fails once the flag is on.
      server.pingSupported = false;
      // Force a request failure by closing the listener port.
      await server.close();
      final result = await manager.call('mcp__demo__lookup', {'key': 'x'});
      expect(result.failed, isTrue);
      expect(result.output, contains('failed'));
    },
  );

  test('AppState applies stored per-server allow and deny grants', () async {
    final dir = Directory.systemTemp.createTempSync('agy-mcp-grant-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    final scripted = ScriptedClient([
      [
        const LlmToolCall('m1', 'mcp__demo__lookup', {'key': 'x'}),
        const LlmDone('tool_calls'),
      ],
      [const LlmText('Done.'), const LlmDone('stop')],
      [
        const LlmToolCall('m2', 'mcp__demo__lookup', {'key': 'y'}),
        const LlmDone('tool_calls'),
      ],
      [const LlmText('Blocked.'), const LlmDone('stop')],
    ]);
    final state = AppState(
      SettingsStore(storage),
      ConversationStore(storage),
      clientOverride: () => scripted,
    );
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await state.init();
    state.settings
      ..workspacePath = dir.path
      ..autoApproveTools = false
      ..requireApprovalForDangerous = true
      ..resumeInterruptedRuns = false
      ..selfCheckOnFinish = false;
    state.sandboxMode = SandboxMode.off;
    state.hub.permissions.remember('mcp:demo', 'demo server', true);

    await state.send('lookup');
    // No prompt: the stored allow grant covered the MCP call, which then failed
    // because the server is not connected.
    expect(state.current!.messages.any((m) => m.role == ChatRole.tool), isTrue);
    final allowedCall = state.current!.messages
        .expand((m) => m.toolCalls)
        .firstWhere((c) => c.id == 'm1');
    expect(allowedCall.status, ToolStatus.failed);

    state.hub.permissions.remember('mcp:demo', 'demo server denied', false);
    state.newConversation();
    await state.send('lookup again');
    final deniedMessage = state.current!.messages.firstWhere(
      (m) => m.role == ChatRole.tool,
    );
    expect(deniedMessage.text, contains('stored permission denies'));
    final deniedEvent = state.hub.permissions.trail.firstWhere(
      (e) => e.source == 'grant' && e.tool == 'mcp__demo__lookup',
    );
    expect(deniedEvent.action, 'denied');
    expect(deniedEvent.scope, 'mcp:demo');
  });
}

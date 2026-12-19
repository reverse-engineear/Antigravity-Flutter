import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/browser.dart';
import 'package:antigravity_flutter/core/services/egress.dart';
import 'package:antigravity_flutter/core/services/mcp.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeCdp implements CdpTransport {
  final StreamController<Map<String, dynamic>> _controller =
      StreamController<Map<String, dynamic>>.broadcast();
  final List<Map<String, dynamic>> sent = [];

  @override
  Stream<Map<String, dynamic>> get messages => _controller.stream;

  @override
  void send(Map<String, dynamic> message) {
    sent.add(message);
    final result = switch (message['method']) {
      'Target.createTarget' => <String, dynamic>{'targetId': 'tab-1'},
      'Target.attachToTarget' => <String, dynamic>{'sessionId': 'session-1'},
      _ => <String, dynamic>{},
    };
    _controller.add({'id': message['id'], 'result': result});
  }

  void event(String method, Map<String, dynamic> params) {
    _controller.add({'method': method, 'params': params});
  }

  List<Map<String, dynamic>> commands(String method) =>
      sent.where((m) => m['method'] == method).toList();

  @override
  Future<void> close() async => _controller.close();
}

void main() {
  test(
    'in-page browser requests are intercepted and blocked by egress policy',
    () async {
      final policy = EgressPolicy.fromSettings(
        blockByDefault: true,
        allowedHosts: 'example.com',
        allowedTools: 'browser',
        proxy: '',
      );
      final cdp = FakeCdp();
      final blocked = <String>[];
      final session = BrowserSession(
        cdp,
        const BrowserConfig(),
        requestPolicy: (uri) => policy.check(uri, tool: 'browser'),
        onRequestDecision: (uri, decision) => blocked.add(uri.host),
      );
      await session.attach();
      expect(cdp.commands('Fetch.enable'), hasLength(1));

      cdp.event('Fetch.requestPaused', {
        'requestId': 'r1',
        'request': {'url': 'https://evil.test/steal'},
      });
      cdp.event('Fetch.requestPaused', {
        'requestId': 'r2',
        'request': {'url': 'https://example.com/data'},
      });
      cdp.event('Fetch.requestPaused', {
        'requestId': 'r3',
        'request': {'url': 'data:text/plain,hi'},
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(session.blockedRequests, 1);
      expect(session.blockedUrls, ['https://evil.test/steal']);
      expect(blocked, ['evil.test']);
      final failed = cdp.commands('Fetch.failRequest');
      expect(failed, hasLength(1));
      expect(failed.single['params']['requestId'], 'r1');
      expect(failed.single['params']['errorReason'], 'BlockedByClient');
      final continued = cdp.commands('Fetch.continueRequest');
      expect(continued.map((c) => c['params']['requestId']).toList(), [
        'r2',
        'r3',
      ]);
    },
  );

  test(
    'HTTP MCP servers are denied before connecting when egress blocks them',
    () async {
      var requests = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        requests++;
        final body = await utf8.decoder.bind(request).join();
        final message = jsonDecode(body) as Map<String, dynamic>;
        final method = message['method'];
        var result = <String, dynamic>{};
        if (method == 'initialize') {
          result = {
            'protocolVersion': '2025-06-18',
            'capabilities': {},
            'serverInfo': {'name': 'egress-test', 'version': '1'},
          };
        } else if (method == 'tools/list') {
          result = {'tools': <dynamic>[]};
        } else if (method == 'resources/list') {
          result = {'resources': <dynamic>[]};
        } else if (method == 'prompts/list') {
          result = {'prompts': <dynamic>[]};
        }
        if (message['id'] == null) {
          request.response.statusCode = HttpStatus.accepted;
        } else {
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'jsonrpc': '2.0',
              'id': message['id'],
              'result': result,
            }),
          );
        }
        await request.response.close();
      });
      final config = McpServerConfig(
        name: 'remote',
        transport: 'http',
        url: 'http://127.0.0.1:${server.port}/mcp',
      );

      final deniedManager = McpManager()
        ..egressCheck = (uri) =>
            const EgressPolicy(blockByDefault: true).check(uri, tool: 'mcp');
      addTearDown(deniedManager.dispose);
      await deniedManager.sync([config]);
      final denied = deniedManager.servers.single;
      expect(denied.status, 'error');
      expect(denied.error, contains('Egress policy'));
      expect(requests, 0);

      final allowedPolicy = EgressPolicy.fromSettings(
        blockByDefault: true,
        allowedHosts: '127.0.0.1',
        allowedTools: 'mcp',
        proxy: '',
      );
      final allowedManager = McpManager()
        ..egressCheck = (uri) => allowedPolicy.check(uri, tool: 'mcp');
      addTearDown(allowedManager.dispose);
      await allowedManager.sync([config]);
      expect(
        allowedManager.servers.single.status,
        'ready',
        reason: allowedManager.servers.single.error,
      );
      expect(requests, greaterThan(0));
    },
  );
}

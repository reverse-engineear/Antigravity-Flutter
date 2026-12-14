import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:antigravity_flutter/core/services/mcp_oauth.dart';
import 'package:antigravity_flutter/core/services/oauth.dart';

/// Tiny OAuth authorization server that speaks protected-resource metadata,
/// RFC 8414 metadata, dynamic registration and the token endpoint.
class FakeAuthServer {
  late HttpServer server;
  final List<String> log = [];
  int tokenCalls = 0;
  String lastVerifier = '';
  String lastResource = '';

  Uri get base => Uri.parse('http://127.0.0.1:${server.port}');
  Uri get resource => Uri.parse('${base.toString()}/mcp');

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = request.uri.path;
      log.add('${request.method} $path');
      request.response.headers.contentType = ContentType.json;
      if (path == '/.well-known/oauth-protected-resource') {
        request.response.write(jsonEncode({
          'resource': resource.toString(),
          'authorization_servers': [base.toString()],
          'scopes_supported': ['mcp:tools'],
        }));
      } else if (path == '/.well-known/oauth-authorization-server') {
        request.response.write(jsonEncode({
          'issuer': base.toString(),
          'authorization_endpoint': '${base.toString()}/authorize',
          'token_endpoint': '${base.toString()}/token',
          'registration_endpoint': '${base.toString()}/register',
          'scopes_supported': ['mcp:tools', 'offline_access'],
          'code_challenge_methods_supported': ['S256'],
        }));
      } else if (path == '/register') {
        final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        final uris = (body['redirect_uris'] as List?) ?? const [];
        expect(uris, isNotEmpty);
        request.response.write(jsonEncode({
          'client_id': 'client-1',
          'token_endpoint_auth_method': 'none',
        }));
      } else if (path == '/token') {
        tokenCalls += 1;
        final body = Uri.splitQueryString(await utf8.decoder.bind(request).join());
        if (body['grant_type'] == 'refresh_token') {
          expect(body['refresh_token'], 'refresh-1');
          request.response.write(jsonEncode({
            'access_token': 'access-2',
            'expires_in': 3600,
            'token_type': 'Bearer',
          }));
        } else {
          expect(body['code'], 'code-1');
          expect(body['client_id'], 'client-1');
          expect(body['code_challenge_method'], isNull);
          lastVerifier = body['code_verifier'] ?? '';
          lastResource = body['resource'] ?? '';
          request.response.write(jsonEncode({
            'access_token': 'access-1',
            'refresh_token': 'refresh-1',
            'expires_in': 3600,
            'token_type': 'Bearer',
            'scope': body['scope'] ?? '',
          }));
        }
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
  }

  Future<void> stop() => server.close(force: true);
}

void main() {
  test('discovers metadata, registers, authorizes and refreshes', () async {
    final auth = FakeAuthServer();
    await auth.start();
    addTearDown(auth.stop);

    final client = http.Client();
    final oauth = McpOAuth(
      client: client,
      timeout: const Duration(seconds: 3),
    );

    final resource = await oauth.discoverResource(auth.resource);
    expect(resource, isNotNull);
    expect(resource!.authorizationServers, [auth.base.toString()]);
    expect(resource.scopes, ['mcp:tools']);

    final metadata = await oauth.discoverServer(auth.base);
    expect(metadata, isNotNull);
    expect(metadata!.registrationEndpoint, '${auth.base}/register');
    expect(metadata.supportsPkce, isTrue);

    String? authorizeUrl;
    final session = await oauth.authorize(
      auth.resource.toString(),
      openBrowser: (url) async {
        authorizeUrl = url.toString();
        final redirect = url.queryParameters['redirect_uri']!;
        final state = url.queryParameters['state']!;
        expect(url.queryParameters['code_challenge_method'], 'S256');
        expect(url.queryParameters['code_challenge'], isNotEmpty);
        expect(url.queryParameters['scope'], contains('mcp:tools'));
        // Act like the consent page: hand the code back to the loopback port.
        final response = await client.get(
          Uri.parse('$redirect?code=code-1&state=$state'),
        );
        expect(response.statusCode, 200);
      },
    );

    expect(authorizeUrl, isNotNull);
    expect(session.label, '127.0.0.1');
    expect(session.credentials.accessToken, 'access-1');
    expect(auth.lastVerifier, isNotEmpty);
    expect(auth.lastResource, auth.resource.toString());
    expect(auth.log, contains('POST /register'));

    final headers = await oauth.headersFor(auth.resource);
    expect(headers['authorization'], 'Bearer access-1');

    // Expire the token and confirm the refresh path swaps it.
    session.credentials = OAuthCredentials(
      accessToken: session.credentials.accessToken,
      refreshToken: session.credentials.refreshToken,
      expiresAt: DateTime.now().toUtc().subtract(const Duration(minutes: 5)),
    );
    final refreshed = await oauth.headersFor(auth.resource);
    expect(refreshed['authorization'], 'Bearer access-2');
    expect(auth.tokenCalls, 2);

    final restored = McpOAuthStore()..load(oauth.store.toJson());
    expect(restored.forUrl(auth.resource)!.credentials.accessToken, 'access-2');
    expect(oauth.store.describe(), contains('127.0.0.1'));
    expect(oauth.store.remove(auth.resource), isTrue);
    expect(oauth.store.forUrl(auth.resource), isNull);
  });

  test('reports missing metadata instead of hanging', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    });
    final oauth = McpOAuth(timeout: const Duration(milliseconds: 500));
    final url = Uri.parse('http://127.0.0.1:${server.port}/mcp');
    expect(await oauth.discoverResource(url), isNull);
    expect(oauth.store.forUrl(url), isNull);
    await expectLater(
      oauth.authorize(url.toString()),
      throwsA(isA<McpOAuthException>()),
    );
  });

  test('headers are empty without a stored session', () async {
    final oauth = McpOAuth();
    final headers = await oauth.headersFor(Uri.parse('https://mcp.test/rpc'));
    expect(headers, isEmpty);
  });
}

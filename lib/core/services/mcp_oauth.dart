import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'oauth.dart';

/// OAuth 2.1 support for remote MCP servers: protected-resource metadata
/// (RFC 9728), authorization-server metadata (RFC 8414 / OIDC discovery),
/// dynamic client registration (RFC 7591) and PKCE. Tokens are cached per
/// resource URL and refreshed with the stored refresh token.
class ProtectedResourceMetadata {
  final String resource;
  final List<String> authorizationServers;
  final List<String> scopes;

  const ProtectedResourceMetadata({
    this.resource = '',
    this.authorizationServers = const [],
    this.scopes = const [],
  });

  static ProtectedResourceMetadata? fromJson(Map<String, dynamic> json) {
    final servers = (json['authorization_servers'] as List?)
            ?.map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const <String>[];
    return ProtectedResourceMetadata(
      resource: json['resource']?.toString() ?? '',
      authorizationServers: servers,
      scopes: (json['scopes_supported'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
    );
  }
}

class OAuthServerMetadata {
  final String issuer;
  final String authorizationEndpoint;
  final String tokenEndpoint;
  final String registrationEndpoint;
  final List<String> scopes;
  final List<String> challengeMethods;

  const OAuthServerMetadata({
    required this.issuer,
    required this.authorizationEndpoint,
    required this.tokenEndpoint,
    this.registrationEndpoint = '',
    this.scopes = const [],
    this.challengeMethods = const ['S256'],
  });

  bool get supportsPkce =>
      challengeMethods.isEmpty ||
      challengeMethods.any((m) => m.toLowerCase().contains('s256'));

  static OAuthServerMetadata? fromJson(Map<String, dynamic> json) {
    final authorization = json['authorization_endpoint']?.toString() ?? '';
    final token = json['token_endpoint']?.toString() ?? '';
    if (authorization.isEmpty || token.isEmpty) return null;
    return OAuthServerMetadata(
      issuer: json['issuer']?.toString() ?? '',
      authorizationEndpoint: authorization,
      tokenEndpoint: token,
      registrationEndpoint: json['registration_endpoint']?.toString() ?? '',
      scopes: (json['scopes_supported'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      challengeMethods: (json['code_challenge_methods_supported'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const ['S256'],
    );
  }
}

/// Everything needed to talk to one MCP server's authorization server again.
class McpOAuthSession {
  final String resource;
  final String clientId;
  final String clientSecret;
  final String authorizationEndpoint;
  final String tokenEndpoint;
  final String scope;
  OAuthCredentials credentials;

  McpOAuthSession({
    required this.resource,
    required this.clientId,
    this.clientSecret = '',
    required this.authorizationEndpoint,
    required this.tokenEndpoint,
    this.scope = '',
    required this.credentials,
  });

  String get label {
    final uri = Uri.tryParse(resource);
    return uri?.host.isNotEmpty == true ? uri!.host : resource;
  }

  Map<String, dynamic> toJson() => {
        'resource': resource,
        'clientId': clientId,
        'clientSecret': clientSecret,
        'authorizationEndpoint': authorizationEndpoint,
        'tokenEndpoint': tokenEndpoint,
        'scope': scope,
        'credentials': credentials.toJson(),
      };

  factory McpOAuthSession.fromJson(Map<String, dynamic> json) =>
      McpOAuthSession(
        resource: json['resource']?.toString() ?? '',
        clientId: json['clientId']?.toString() ?? '',
        clientSecret: json['clientSecret']?.toString() ?? '',
        authorizationEndpoint: json['authorizationEndpoint']?.toString() ?? '',
        tokenEndpoint: json['tokenEndpoint']?.toString() ?? '',
        scope: json['scope']?.toString() ?? '',
        credentials: OAuthCredentials.fromJson(
          (json['credentials'] as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{},
        ),
      );
}

class McpOAuthStore {
  final Map<String, McpOAuthSession> sessions = {};

  void load(Map<String, dynamic>? json) {
    sessions.clear();
    final raw = json?['sessions'];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is Map) {
          final session = McpOAuthSession.fromJson(
            entry.cast<String, dynamic>(),
          );
          if (session.resource.isNotEmpty) {
            sessions[session.resource] = session;
          }
        }
      }
    }
  }

  Map<String, dynamic> toJson() => {
        'sessions': sessions.values.map((s) => s.toJson()).toList(),
      };

  McpOAuthSession? forUrl(Uri url) => sessions[_key(url)];

  void put(McpOAuthSession session) => sessions[session.resource] = session;

  bool remove(Uri url) => sessions.remove(_key(url)) != null;

  void clear() => sessions.clear();

  String describe() {
    if (sessions.isEmpty) return 'No MCP tokens stored.';
    return sessions.values.map((session) {
      final expiry = session.credentials.expiresAt;
      final when = expiry == null
          ? 'no expiry'
          : 'expires ${expiry.toUtc().toIso8601String()}';
      return '- ${session.label}: ${session.scope.isEmpty ? 'default scope' : session.scope} ($when)';
    }).join('\n');
  }

  /// Canonical key: scheme + host + path, dropping query and trailing slash.
  static String _key(Uri url) {
    final normalized = Uri(
      scheme: url.scheme,
      host: url.host,
      port: url.hasPort ? url.port : null,
      path: url.path.replaceAll(RegExp(r'/+$'), ''),
    );
    return normalized.toString();
  }
}

class McpOAuthException implements Exception {
  final String message;
  McpOAuthException(this.message);

  @override
  String toString() => message;
}

/// Discovers and runs the OAuth flow for MCP servers that advertise it.
class McpOAuth {
  final http.Client client;
  final McpOAuthStore store;
  final Duration timeout;

  /// Called after tokens change so the caller can persist the store.
  void Function()? onChanged;

  McpOAuth({
    http.Client? client,
    McpOAuthStore? store,
    this.timeout = const Duration(seconds: 20),
  })  : client = client ?? http.Client(),
        store = store ?? McpOAuthStore();

  /// Fetches `/.well-known/oauth-protected-resource` for a server URL.
  Future<ProtectedResourceMetadata?> discoverResource(Uri serverUrl) async {
    for (final candidate in _resourceMetadataUrls(serverUrl)) {
      final json = await _getJson(candidate);
      if (json != null) return ProtectedResourceMetadata.fromJson(json);
    }
    return null;
  }

  /// Fetches authorization-server metadata for an issuer.
  Future<OAuthServerMetadata?> discoverServer(Uri issuer) async {
    final origin = Uri(scheme: issuer.scheme, host: issuer.host, port: issuer.hasPort ? issuer.port : null);
    final path = issuer.path.replaceAll(RegExp(r'/+$'), '');
    final candidates = <Uri>[
      origin.replace(path: '/.well-known/oauth-authorization-server$path'),
      if (path.isNotEmpty)
        origin.replace(path: '$path/.well-known/oauth-authorization-server'),
      origin.replace(path: '/.well-known/openid-configuration$path'),
      origin.replace(path: '$path/.well-known/openid-configuration'),
      origin.replace(path: '/.well-known/openid-configuration'),
    ];
    for (final candidate in candidates) {
      final json = await _getJson(candidate);
      if (json == null) continue;
      final metadata = OAuthServerMetadata.fromJson(json);
      if (metadata != null) return metadata;
    }
    return null;
  }

  /// Runs discovery, registration and the PKCE loopback flow. Returns the
  /// stored session on success.
  Future<McpOAuthSession> authorize(
    String serverUrl, {
    Future<void> Function(Uri url)? openBrowser,
    Map<String, String> extraHeaders = const {},
  }) async {
    final url = Uri.tryParse(serverUrl);
    if (url == null || !url.hasScheme || url.host.isEmpty) {
      throw McpOAuthException('"$serverUrl" is not an absolute URL.');
    }
    final resource = await discoverResource(url);
    final issuers = resource != null && resource.authorizationServers.isNotEmpty
        ? resource.authorizationServers
        : [url.toString()];
    OAuthServerMetadata? metadata;
    for (final issuer in issuers) {
      final parsed = Uri.tryParse(issuer);
      if (parsed == null) continue;
      metadata = await discoverServer(parsed);
      if (metadata != null) break;
    }
    if (metadata == null) {
      throw McpOAuthException(
        'No OAuth metadata found for ${url.host}. The server may not support '
        'sign-in; add an Authorization header instead.',
      );
    }
    if (!metadata.supportsPkce) {
      throw McpOAuthException(
        '${url.host} only supports the "plain" PKCE challenge, which this '
        'client does not send.',
      );
    }

    final scopes = <String>{
      ...?resource?.scopes,
      ...metadata.scopes.where((s) => resource?.scopes.isEmpty ?? true),
    }.toList();
    final scope = scopes.join(' ');

    // Reserve a loopback port first so the registered redirect URI matches the
    // listener the flow will open.
    final probe = await _reservePort();
    final redirect = 'http://127.0.0.1:$probe/callback';

    var clientId = '';
    var clientSecret = '';
    if (metadata.registrationEndpoint.isNotEmpty) {
      final registered = await _register(
        metadata.registrationEndpoint,
        redirect,
        scope,
        extraHeaders: extraHeaders,
      );
      clientId = registered.$1;
      clientSecret = registered.$2;
    }
    if (clientId.isEmpty) {
      throw McpOAuthException(
        '${url.host} did not provide a client id and has no registration '
        'endpoint. Configure an Authorization header instead.',
      );
    }

    final flow = OAuthFlow(
      OAuthConfig(
        clientId: clientId,
        authorizationEndpoint: metadata.authorizationEndpoint,
        tokenEndpoint: metadata.tokenEndpoint,
        scopes: scopes,
        port: probe,
      ),
      client: client,
      timeout: const Duration(minutes: 3),
    );
    final credentials = await flow.authorize(
      openBrowser: openBrowser,
      clientSecret: clientSecret,
      extra: {'resource': serverUrl},
    );
    if (credentials.accessToken.isEmpty) {
      throw McpOAuthException('${url.host} returned an empty access token.');
    }
    final session = McpOAuthSession(
      resource: McpOAuthStore._key(url),
      clientId: clientId,
      clientSecret: clientSecret,
      authorizationEndpoint: metadata.authorizationEndpoint,
      tokenEndpoint: metadata.tokenEndpoint,
      scope: credentials.scope.isEmpty ? scope : credentials.scope,
      credentials: credentials,
    );
    store.put(session);
    onChanged?.call();
    return session;
  }

  /// Authorization headers for [serverUrl], refreshing an expired token first.
  Future<Map<String, String>> headersFor(Uri serverUrl) async {
    final session = store.forUrl(serverUrl);
    if (session == null) return const {};
    if (!session.credentials.expired) return _headers(session);
    if (session.credentials.refreshToken.isEmpty) return _headers(session);
    final refreshed = await _refresh(session);
    return _headers(refreshed);
  }

  Future<McpOAuthSession> _refresh(McpOAuthSession session) async {
    final flow = OAuthFlow(
      OAuthConfig(
        clientId: session.clientId,
        authorizationEndpoint: session.authorizationEndpoint,
        tokenEndpoint: session.tokenEndpoint,
      ),
      client: client,
    );
    final credentials = await flow.refresh(
      session.credentials,
      session.clientSecret,
    );
    final updated = McpOAuthSession(
      resource: session.resource,
      clientId: session.clientId,
      clientSecret: session.clientSecret,
      authorizationEndpoint: session.authorizationEndpoint,
      tokenEndpoint: session.tokenEndpoint,
      scope: session.scope,
      credentials: credentials,
    );
    store.put(updated);
    onChanged?.call();
    return updated;
  }

  Map<String, String> _headers(McpOAuthSession session) => {
        'authorization':
            '${session.credentials.tokenType} ${session.credentials.accessToken}',
      };

  Future<(String, String)> _register(
    String endpoint,
    String redirect,
    String scope, {
    Map<String, String> extraHeaders = const {},
  }) async {
    try {
      final response = await client
          .post(
            Uri.parse(endpoint),
            headers: {
              'content-type': 'application/json',
              'accept': 'application/json',
              ...extraHeaders,
            },
            body: jsonEncode({
              'client_name': 'Antigravity Flutter',
              'redirect_uris': [redirect],
              'grant_types': ['authorization_code', 'refresh_token'],
              'response_types': ['code'],
              'token_endpoint_auth_method': 'none',
              if (scope.isNotEmpty) 'scope': scope,
            }),
          )
          .timeout(timeout);
      if (response.statusCode >= 400) {
        throw McpOAuthException(
          'Client registration failed with HTTP ${response.statusCode}: '
          '${response.body}',
        );
      }
      final data = jsonDecode(response.body);
      if (data is! Map) {
        throw McpOAuthException('Registration returned invalid JSON.');
      }
      return (
        data['client_id']?.toString() ?? '',
        data['client_secret']?.toString() ?? '',
      );
    } on FormatException {
      throw McpOAuthException('Registration endpoint returned invalid JSON.');
    }
  }

  /// Binds an ephemeral loopback port, records it and releases it so the
  /// authorization listener can reclaim the same port for the registered
  /// redirect URI.
  Future<int> _reservePort() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close(force: true);
    return port;
  }

  List<Uri> _resourceMetadataUrls(Uri serverUrl) {
    final origin = Uri(
      scheme: serverUrl.scheme,
      host: serverUrl.host,
      port: serverUrl.hasPort ? serverUrl.port : null,
    );
    final path = serverUrl.path.replaceAll(RegExp(r'/+$'), '');
    return [
      if (path.isNotEmpty)
        origin.replace(path: '/.well-known/oauth-protected-resource$path'),
      origin.replace(path: '/.well-known/oauth-protected-resource'),
    ];
  }

  Future<Map<String, dynamic>?> _getJson(Uri url) async {
    try {
      final response =
          await client.get(url, headers: const {'accept': 'application/json'})
              .timeout(timeout);
      if (response.statusCode != 200) return null;
      final data = jsonDecode(response.body);
      return data is Map ? data.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }
}

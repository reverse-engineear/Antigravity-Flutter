import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

class PkcePair {
  final String verifier;
  final String challenge;
  const PkcePair(this.verifier, this.challenge);

  /// RFC 7636 S256: base64url(sha256(verifier)) without padding.
  factory PkcePair.generate() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final verifier = base64Url.encode(bytes).replaceAll('=', '');
    final digest = sha256.convert(utf8.encode(verifier));
    final challenge = base64Url.encode(digest.bytes).replaceAll('=', '');
    return PkcePair(verifier, challenge);
  }
}

class OAuthCredentials {
  final String accessToken;
  final String refreshToken;
  final DateTime? expiresAt;
  final String scope;
  final String tokenType;

  const OAuthCredentials({
    required this.accessToken,
    this.refreshToken = '',
    this.expiresAt,
    this.scope = '',
    this.tokenType = 'Bearer',
  });

  bool get expired =>
      expiresAt != null &&
      expiresAt!.subtract(const Duration(seconds: 60)).isBefore(DateTime.now());

  Map<String, dynamic> toJson() => {
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'expiresAt': expiresAt?.toUtc().toIso8601String(),
        'scope': scope,
        'tokenType': tokenType,
      };

  factory OAuthCredentials.fromJson(Map<String, dynamic> json) =>
      OAuthCredentials(
        accessToken: json['accessToken']?.toString() ?? '',
        refreshToken: json['refreshToken']?.toString() ?? '',
        expiresAt:
            DateTime.tryParse(json['expiresAt']?.toString() ?? '')?.toUtc(),
        scope: json['scope']?.toString() ?? '',
        tokenType: json['tokenType']?.toString() ?? 'Bearer',
      );

  static OAuthCredentials fromTokenResponse(Map<String, dynamic> json) {
    final expiresIn = (json['expires_in'] as num?)?.toInt() ?? 0;
    return OAuthCredentials(
      accessToken: json['access_token']?.toString() ?? '',
      refreshToken: json['refresh_token']?.toString() ?? '',
      expiresAt: expiresIn > 0
          ? DateTime.now().toUtc().add(Duration(seconds: expiresIn))
          : null,
      scope: json['scope']?.toString() ?? '',
      tokenType: json['token_type']?.toString() ?? 'Bearer',
    );
  }
}

class OAuthConfig {
  final String clientId;
  final String authorizationEndpoint;
  final String tokenEndpoint;
  final List<String> scopes;
  final int port;

  const OAuthConfig({
    required this.clientId,
    required this.authorizationEndpoint,
    required this.tokenEndpoint,
    this.scopes = const [],
    this.port = 0,
  });

  String get redirectUri => 'http://127.0.0.1:$port/callback';
}

/// Authorization-code flow with PKCE on a loopback listener, matching the
/// pattern the shipped app uses for Google and GitHub sign-in. The browser is
/// opened through the platform handler; the tokens never leave this process.
class OAuthFlow {
  final OAuthConfig config;
  final http.Client client;
  final Duration timeout;

  OAuthFlow(
    this.config, {
    http.Client? client,
    this.timeout = const Duration(minutes: 3),
  }) : client = client ?? http.Client();

  Future<OAuthCredentials> authorize({
    Future<void> Function(Uri url)? openBrowser,
    String clientSecret = '',
    Map<String, String> extra = const {},
  }) async {
    if (config.clientId.trim().isEmpty) {
      throw StateError('OAuth client id is not configured.');
    }
    final pkce = PkcePair.generate();
    final state = base64Url
        .encode(List<int>.generate(16, (_) => Random.secure().nextInt(256)))
        .replaceAll('=', '');
    final server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      config.port,
    );
    final redirect = 'http://127.0.0.1:${server.port}/callback';
    final scopes = config.scopes.isEmpty ? '' : config.scopes.join(' ');
    final url = Uri.parse(config.authorizationEndpoint).replace(
      queryParameters: {
        'client_id': config.clientId,
        'redirect_uri': redirect,
        'response_type': 'code',
        'scope': scopes,
        'state': state,
        'code_challenge': pkce.challenge,
        'code_challenge_method': 'S256',
        'access_type': 'offline',
        'prompt': 'consent',
      },
    );
    // Subscribe before opening the browser: the consent page redirect must be
    // handled even if the browser navigates instantly.
    final codeFuture = _awaitCallback(server, state);
    await openBrowser?.call(url);
    try {
      final code = await codeFuture.timeout(timeout);
      return await exchange(
        code,
        redirect,
        pkce.verifier,
        clientSecret: clientSecret,
        extra: extra,
      );
    } finally {
      await server.close(force: true);
    }
  }

  Future<String> _awaitCallback(HttpServer server, String state) async {
    late StreamSubscription<HttpRequest> subscription;
    final completer = Completer<String>();
    subscription = server.listen((request) async {
      if (request.uri.path != '/callback') {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }
      final params = request.uri.queryParameters;
      var body = '';
      if (params['state'] != null && params['state'] != state) {
        request.response.statusCode = HttpStatus.badRequest;
        body = 'State mismatch. Close this tab and try again.';
        completer.completeError(StateError('OAuth state mismatch.'));
      } else if (params['error'] != null) {
        request.response.statusCode = HttpStatus.badRequest;
        body = 'Authorization failed: ${params['error']}';
        completer.completeError(
          StateError('OAuth error: ${params['error_description'] ??
              params['error']}'),
        );
      } else {
        body = 'Authorization complete. You can close this tab.';
        completer.complete(params['code'] ?? '');
      }
      request.response.headers.contentType = ContentType.html;
      request.response.write(
        '<!doctype html><meta charset="utf-8">'
        '<body style="font:15px system-ui;padding:48px">$body</body>',
      );
      await request.response.close();
      await subscription.cancel();
    });
    return completer.future;
  }

  Future<OAuthCredentials> exchange(
    String code,
    String redirect,
    String verifier, {
    String clientSecret = '',
    Map<String, String> extra = const {},
  }) async {
    final response = await client
        .post(
          Uri.parse(config.tokenEndpoint),
          headers: const {'content-type': 'application/x-www-form-urlencoded'},
          body: {
            'client_id': config.clientId,
            if (clientSecret.isNotEmpty) 'client_secret': clientSecret,
            'code': code,
            'code_verifier': verifier,
            'grant_type': 'authorization_code',
            'redirect_uri': redirect,
            ...extra,
          },
        )
        .timeout(timeout);
    final json = _decodeToken(response);
    return OAuthCredentials.fromTokenResponse(json);
  }

  Future<OAuthCredentials> refresh(
    OAuthCredentials credentials,
    String clientSecret,
  ) async {
    if (credentials.refreshToken.isEmpty) {
      throw StateError('No refresh token is stored.');
    }
    final response = await client
        .post(
          Uri.parse(config.tokenEndpoint),
          headers: const {'content-type': 'application/x-www-form-urlencoded'},
          body: {
            'client_id': config.clientId,
            if (clientSecret.isNotEmpty) 'client_secret': clientSecret,
            'refresh_token': credentials.refreshToken,
            'grant_type': 'refresh_token',
          },
        )
        .timeout(timeout);
    final json = _decodeToken(response);
    return OAuthCredentials.fromTokenResponse({
      ...json,
      'refresh_token': json['refresh_token'] ??
          credentials.refreshToken,
    });
  }

  Map<String, dynamic> _decodeToken(http.Response response) {
    final data = jsonDecode(response.body);
    if (response.statusCode >= 400 || data is! Map) {
      throw StateError(
        'Token endpoint returned HTTP ${response.statusCode}: '
        '${data is Map ? data['error_description'] ?? data['error'] : response.body}',
      );
    }
    return data.cast<String, dynamic>();
  }
}

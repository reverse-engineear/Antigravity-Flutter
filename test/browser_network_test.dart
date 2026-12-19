import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/browser.dart';
import 'package:antigravity_flutter/core/services/browser_network.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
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
  test('browser network settings survive a JSON round trip', () {
    final settings = AppSettings(
      browserProxy: 'proxy.local:3128',
      browserProxyUsername: 'puser',
      browserProxyPassword: 'ppass',
      browserBasicAuthHosts: 'example.com',
      browserBasicAuthUsername: 'buser',
      browserBasicAuthPassword: 'bpass',
      browserClientCertificateUrls: 'https://example.com',
      browserClientCertificateIssuer: 'Corp CA',
    );
    final copy = AppSettings.fromJson(settings.toJson());
    expect(copy.browserProxy, 'proxy.local:3128');
    expect(copy.browserProxyUsername, 'puser');
    expect(copy.browserProxyPassword, 'ppass');
    expect(copy.browserBasicAuthHosts, 'example.com');
    expect(copy.browserBasicAuthUsername, 'buser');
    expect(copy.browserBasicAuthPassword, 'bpass');
    expect(copy.browserClientCertificateUrls, 'https://example.com');
    expect(copy.browserClientCertificateIssuer, 'Corp CA');
    final defaults = AppSettings.fromJson(const {});
    expect(defaults.browserProxy, isEmpty);
    expect(defaults.browserClientCertificateUrls, isEmpty);
  });

  test(
    'proxy resolution prefers an explicit browser proxy and rejects bad values',
    () {
      final fallback = BrowserProxyConfig.resolve(
        configured: '',
        fallback: '127.0.0.1:8080',
      );
      expect(fallback.proxy, '127.0.0.1:8080');
      expect(fallback.invalid, isEmpty);

      final explicit = BrowserProxyConfig.resolve(
        configured: 'http://proxy.local:3128',
        fallback: '127.0.0.1:8080',
      );
      expect(explicit.proxy, 'proxy.local:3128');

      final withCreds = BrowserProxyConfig.resolve(
        configured: 'http://user:secret@proxy.local:3128',
      );
      expect(withCreds.proxy, isEmpty);
      expect(withCreds.invalid, contains('credentials'));

      final invalid = BrowserProxyConfig.resolve(configured: 'socks://proxy');
      expect(invalid.proxy, isEmpty);
      expect(invalid.invalid, isNotEmpty);
    },
  );

  test(
    'launch arguments include proxy and bypass list only when configured',
    () {
      final dir = Directory.systemTemp.createTempSync('agy-bargs-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final withProxy = browserLaunchArgs(
        const BrowserConfig(proxy: 'proxy.local:3128', headless: true),
        noSandbox: true,
        userDataDir: dir,
      );
      expect(withProxy, contains('--proxy-server=http://proxy.local:3128'));
      expect(
        withProxy,
        contains('--proxy-bypass-list=localhost;127.0.0.1;[::1]'),
      );
      expect(withProxy, contains('--headless=new'));
      expect(withProxy, contains('--no-sandbox'));

      final direct = browserLaunchArgs(
        const BrowserConfig(headless: false),
        noSandbox: false,
        userDataDir: dir,
      );
      expect(direct.any((arg) => arg.startsWith('--proxy-server=')), isFalse);
      expect(
        direct.any((arg) => arg.startsWith('--proxy-bypass-list=')),
        isFalse,
      );
      expect(direct, isNot(contains('--headless=new')));
      expect(direct, isNot(contains('--no-sandbox')));
      expect(direct.last, 'about:blank');
    },
  );

  test(
    'basic auth host patterns match hosts with optional ports and wildcards',
    () {
      final rules = parseBrowserAuthHosts(
        'example.com, *.internal.test, api.example.com:8443\n# comment',
      );
      expect(
        browserAuthHostMatches(rules, Uri.parse('https://example.com/x')),
        isTrue,
      );
      expect(
        browserAuthHostMatches(rules, Uri.parse('https://sub.internal.test/')),
        isTrue,
      );
      expect(
        browserAuthHostMatches(rules, Uri.parse('https://internal.test/')),
        isTrue,
      );
      expect(
        browserAuthHostMatches(
          rules,
          Uri.parse('https://api.example.com:8443/'),
        ),
        isTrue,
      );
      expect(
        browserAuthHostMatches(
          rules,
          Uri.parse('https://api.example.com:9443/'),
        ),
        isFalse,
      );
      expect(
        browserAuthHostMatches(rules, Uri.parse('https://evil.test/')),
        isFalse,
      );
      expect(
        browserAuthHostMatches(const [], Uri.parse('https://example.com')),
        isFalse,
      );
    },
  );

  test(
    'CDP auth challenges use proxy and host-scoped basic credentials',
    () async {
      final cdp = FakeCdp();
      const config = BrowserConfig(
        proxy: 'proxy.local:3128',
        proxyUsername: 'puser',
        proxyPassword: 'ppass',
        basicAuthHostPatterns: ['example.com', '*.internal.test'],
        basicAuthUsername: 'buser',
        basicAuthPassword: 'bpass',
      );
      final session = BrowserSession(cdp, config);
      await session.attach();

      final enable = cdp.commands('Fetch.enable').single;
      expect((enable['params'] as Map)['handleAuthRequests'], isTrue);

      cdp.event('Fetch.authRequired', {
        'requestId': 'p1',
        'authChallenge': {
          'source': 'Proxy',
          'origin': 'http://proxy.local:3128',
          'scheme': 'basic',
        },
        'request': {'url': 'http://example.com/'},
      });
      cdp.event('Fetch.authRequired', {
        'requestId': 's1',
        'authChallenge': {
          'source': 'Server',
          'origin': 'https://example.com',
          'scheme': 'basic',
        },
        'request': {'url': 'https://example.com/'},
      });
      cdp.event('Fetch.authRequired', {
        'requestId': 's2',
        'authChallenge': {
          'source': 'Server',
          'origin': 'https://evil.test',
          'scheme': 'basic',
        },
        'request': {'url': 'https://evil.test/'},
      });
      // Request interception without an egress policy still continues the request.
      cdp.event('Fetch.requestPaused', {
        'requestId': 'r1',
        'request': {'url': 'https://example.com/asset.js'},
      });
      await Future<void>.delayed(const Duration(milliseconds: 40));

      final replies = cdp.commands('Fetch.continueWithAuth');
      expect(replies, hasLength(3));
      final p1 = replies.firstWhere((m) => m['params']['requestId'] == 'p1');
      expect(p1['params']['authChallengeResponse'], {
        'response': 'ProvideCredentials',
        'username': 'puser',
        'password': 'ppass',
      });
      final s1 = replies.firstWhere((m) => m['params']['requestId'] == 's1');
      expect(s1['params']['authChallengeResponse'], {
        'response': 'ProvideCredentials',
        'username': 'buser',
        'password': 'bpass',
      });
      final s2 = replies.firstWhere((m) => m['params']['requestId'] == 's2');
      expect(s2['params']['authChallengeResponse'], {'response': 'CancelAuth'});
      expect(session.authProvided, 2);
      expect(session.authCancelled, 1);
      expect(
        cdp.commands('Fetch.continueRequest').single['params']['requestId'],
        'r1',
      );
      await session.close();
    },
  );

  test(
    'no Fetch interception when there is no policy or auth config',
    () async {
      final cdp = FakeCdp();
      final session = BrowserSession(cdp, const BrowserConfig());
      await session.attach();
      expect(cdp.commands('Fetch.enable'), isEmpty);
      await session.close();
    },
  );

  test('client certificate policy builds, installs and clears', () async {
    final built = buildAutoSelectCertificatePolicy(
      'https://example.com\n# comment\nhttps://[*.]internal.test',
      issuerCommonName: 'Corp CA',
    );
    expect(built.error, isNull);
    final decoded = jsonDecode(built.json!) as Map<String, dynamic>;
    final entries = (decoded['AutoSelectCertificateForUrls'] as List)
        .map((entry) => jsonDecode(entry as String) as Map<String, dynamic>)
        .toList();
    expect(entries, hasLength(2));
    expect(entries[0]['pattern'], 'https://example.com');
    expect(entries[0]['filter'], {
      'ISSUER': {'CN': 'Corp CA'},
    });
    expect(entries[1]['pattern'], 'https://[*.]internal.test');

    final invalid = buildAutoSelectCertificatePolicy('ftp://example.com');
    expect(invalid.error, contains('http(s)'));
    expect(buildAutoSelectCertificatePolicy('  # nothing').json, isNull);

    final dir = Directory.systemTemp.createTempSync('agy-certpol-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final targets = [
      '${dir.path}/chrome/antigravity.json',
      '${dir.path}/chromium/antigravity.json',
    ];
    final wrote = await syncAutoSelectCertificatePolicy(
      patterns: 'https://example.com',
      issuerCommonName: 'Corp CA',
      paths: targets,
    );
    expect(wrote.ok, isTrue);
    expect(wrote.written, targets);
    for (final path in targets) {
      final text = File(path).readAsStringSync();
      expect(text, contains('AutoSelectCertificateForUrls'));
      expect(text, contains('Corp CA'));
    }
    final cleared = await syncAutoSelectCertificatePolicy(
      patterns: '',
      paths: targets,
    );
    expect(cleared.ok, isTrue);
    expect(cleared.message, contains('cleared'));
    for (final path in targets) {
      expect(File(path).existsSync(), isFalse);
    }
  });

  test(
    'AppState applies browser network settings and the certificate policy',
    () async {
      final data = Directory.systemTemp.createTempSync('agy-bnet-data-');
      final policyDir = Directory.systemTemp.createTempSync('agy-bnet-pol-');
      addTearDown(() {
        try {
          data.deleteSync(recursive: true);
          policyDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final storage = Storage(directory: data, enforcePermissions: false);
      final state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
      );
      addTearDown(state.dispose);
      await state.init();

      state.setBrowserProxy('127.0.0.1:8888');
      expect(state.browserProxyConfig.proxy, '127.0.0.1:8888');
      state.setBrowserProxyCredentials(username: 'u', password: 'secret');
      expect(state.settings.browserProxyUsername, 'u');
      expect(state.settings.browserProxyPassword, 'secret');

      state.setBrowserProxy('http://u:p@proxy:8080');
      expect(state.browserProxyConfig.invalid, contains('credentials'));
      state.setBrowserProxy('');

      state.setBrowserBasicAuth(
        hosts: 'example.com\n*.test',
        username: 'buser',
        password: 'bpass',
      );
      expect(state.settings.browserBasicAuthHosts, contains('example.com'));
      expect(state.settings.browserBasicAuthUsername, 'buser');

      state.setBrowserClientCertificateUrls('https://example.com');
      state.setBrowserClientCertificateIssuer('Corp CA');
      final target = '${policyDir.path}/policy.json';
      final message = await state.applyBrowserClientCertificatePolicy(
        paths: [target],
      );
      expect(message, contains('written'));
      final json =
          jsonDecode(File(target).readAsStringSync()) as Map<String, dynamic>;
      expect(json['AutoSelectCertificateForUrls'], hasLength(1));
    },
  );
}

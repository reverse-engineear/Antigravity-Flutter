import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/egress.dart';
import 'package:antigravity_flutter/core/services/tools.dart';

void main() {
  group('host rules', () {
    test('match exact hosts, wildcards and ports', () {
      final exact = EgressHostRule.parse('example.com')!;
      expect(exact.matches(Uri.parse('https://example.com/a')), isTrue);
      expect(exact.matches(Uri.parse('https://api.example.com/a')), isFalse);

      final wildcard = EgressHostRule.parse('*.example.com')!;
      expect(wildcard.matches(Uri.parse('https://example.com/')), isTrue);
      expect(wildcard.matches(Uri.parse('https://api.example.com/')), isTrue);
      expect(
        wildcard.matches(Uri.parse('https://example.com.evil.test/')),
        isFalse,
      );

      final port = EgressHostRule.parse('example.com:8443')!;
      expect(port.matches(Uri.parse('https://example.com:8443/')), isTrue);
      expect(port.matches(Uri.parse('https://example.com/')), isFalse);

      final url = EgressHostRule.parse('https://Example.com/path')!;
      expect(url.host, 'example.com');
      expect(url.matches(Uri.parse('https://example.com/x')), isTrue);
      expect(EgressHostRule.parse('   '), isNull);
    });
  });

  group('policy decisions', () {
    EgressPolicy policy({
      bool block = false,
      String hosts = '',
      String tools = 'web_fetch,browser',
      String proxy = '',
    }) =>
        EgressPolicy.fromSettings(
          blockByDefault: block,
          allowedHosts: hosts,
          allowedTools: tools,
          proxy: proxy,
        );

    test('open policy allows any HTTP host but not other schemes', () {
      final open = policy();
      expect(open.check(Uri.parse('https://any.test/'),
          tool: 'web_fetch').allowed, isTrue);
      expect(open.check(Uri.parse('file:///etc/passwd'),
          tool: 'web_fetch').allowed, isFalse);
      expect(open.checkTool('mcp__x').allowed, isTrue);
    });

    test('a host allowlist narrows even when blocking is off', () {
      final p = policy(hosts: 'docs.example.com\n*.internal.test');
      expect(p.check(Uri.parse('https://docs.example.com/a'),
          tool: 'web_fetch').allowed, isTrue);
      expect(p.check(Uri.parse('https://api.internal.test/a'),
          tool: 'web_fetch').allowed, isTrue);
      expect(p.check(Uri.parse('https://evil.test/a'),
          tool: 'web_fetch').allowed, isFalse);
    });

    test('block by default requires both the tool and the host', () {
      final p = policy(block: true, hosts: 'docs.example.com');
      expect(p.checkTool('web_fetch').allowed, isTrue);
      expect(p.checkTool('run_command').allowed, isFalse);
      expect(p.checkTool('browser_navigate').allowed, isTrue);
      expect(
        p.check(Uri.parse('https://docs.example.com/x'), tool: 'web_fetch')
            .allowed,
        isTrue,
      );
      final wrongHost = p.check(
        Uri.parse('https://other.test/x'),
        tool: 'web_fetch',
      );
      expect(wrongHost.allowed, isFalse);
      expect(wrongHost.reason, contains('not in the allowed hosts'));
      final wrongTool = p.check(
        Uri.parse('https://docs.example.com/x'),
        tool: 'run_command',
      );
      expect(wrongTool.allowed, isFalse);
      expect(wrongTool.reason, contains('not allowed to use the network'));
    });

    test('block by default with no hosts blocks everything', () {
      final p = policy(block: true, hosts: '');
      final decision = p.check(
        Uri.parse('https://example.com/'),
        tool: 'web_fetch',
      );
      expect(decision.allowed, isFalse);
      expect(decision.reason, contains('no hosts are allowlisted'));
    });

    test('tool prefixes cover browser and mcp names', () {
      final p = policy(block: true, hosts: 'example.com', tools: 'mcp');
      expect(p.checkTool('mcp__server__tool').allowed, isTrue);
      expect(p.checkTool('browser_open').allowed, isFalse);
    });
  });

  group('proxy', () {
    test('accepts host:port and http URLs, rejects credentials', () {
      expect(
        EgressPolicy.fromSettings(
          blockByDefault: false,
          allowedHosts: '',
          allowedTools: '',
          proxy: '127.0.0.1:8080',
        ).findProxy(Uri.parse('https://example.com/')),
        'PROXY 127.0.0.1:8080',
      );
      expect(
        EgressPolicy.fromSettings(
          blockByDefault: false,
          allowedHosts: '',
          allowedTools: '',
          proxy: 'http://proxy.test:3128',
        ).proxy,
        'proxy.test:3128',
      );
      final withCreds = EgressPolicy.fromSettings(
        blockByDefault: false,
        allowedHosts: '',
        allowedTools: '',
        proxy: 'http://user:pass@proxy.test:3128',
      );
      expect(withCreds.proxy, isEmpty);
      expect(withCreds.invalidProxy, contains('credentials'));
      final invalid = EgressPolicy.fromSettings(
        blockByDefault: false,
        allowedHosts: '',
        allowedTools: '',
        proxy: '::::',
      );
      expect(invalid.proxy, isEmpty);
      expect(invalid.invalidProxy, isNotEmpty);
      // Loopback never uses a proxy.
      expect(
        EgressPolicy.fromSettings(
          blockByDefault: false,
          allowedHosts: '',
          allowedTools: '',
          proxy: 'proxy.test:3128',
        ).findProxy(Uri.parse('http://localhost:3000/')),
        isNull,
      );
    });

    test('settings round-trip the egress fields', () {
      final settings = AppSettings(
        egressBlockByDefault: true,
        egressAllowedHosts: 'example.com\n*.test',
        egressAllowedTools: 'web_fetch,mcp',
        egressProxy: 'proxy.test:3128',
      );
      final copy = AppSettings.fromJson(settings.toJson());
      expect(copy.egressBlockByDefault, isTrue);
      expect(copy.egressAllowedHosts, 'example.com\n*.test');
      expect(copy.egressAllowedTools, 'web_fetch,mcp');
      expect(copy.egressProxy, 'proxy.test:3128');
    });
  });

  group('tool runner', () {
    test('refuses web_fetch before opening a socket when blocked', () async {
      final dir = Directory.systemTemp.createTempSync('agy-egress-');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final runner = ToolRunner(
        dir.path,
        egress: EgressPolicy.fromSettings(
          blockByDefault: true,
          allowedHosts: '',
          allowedTools: 'web_fetch',
          proxy: '',
        ),
      );
      // Port 1 is closed; the assertion is on the policy text, so a request
      // would show a SocketException instead.
      final result = await runner.run('web_fetch', {
        'url': 'https://example.com/',
      });
      expect(result.failed, isTrue);
      expect(result.output, contains('Egress policy'));
      expect(result.output, contains('no hosts are allowlisted'));
    });

    test('refuses a tool that is not on the allowlist', () async {
      final dir = Directory.systemTemp.createTempSync('agy-egress-');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final runner = ToolRunner(
        dir.path,
        egress: EgressPolicy.fromSettings(
          blockByDefault: true,
          allowedHosts: 'example.com',
          allowedTools: 'browser',
          proxy: '',
        ),
      );
      final result = await runner.run('web_fetch', {
        'url': 'https://example.com/',
      });
      expect(result.failed, isTrue);
      expect(result.output, contains('web_fetch is not allowed'));
    });
  });
}

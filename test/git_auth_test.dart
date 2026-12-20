import 'dart:io';

import 'package:antigravity_flutter/core/services/git_auth.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('remote parsing', () {
    test('classifies HTTPS, SSH, scp and local remotes', () {
      final https = parseGitRemote('https://github.com/acme/app.git')!;
      expect(https.isHttps, isTrue);
      expect(https.host, 'github.com');
      expect(https.method, GitAuthMethod.httpsHelper);

      final ssh = parseGitRemote('ssh://git@example.com:2222/repo.git')!;
      expect(ssh.isSsh, isTrue);
      expect(ssh.username, 'git');
      expect(ssh.method, GitAuthMethod.ssh);

      final scp = parseGitRemote('git@github.com:acme/app.git')!;
      expect(scp.isSsh, isTrue);
      expect(scp.host, 'github.com');

      final local = parseGitRemote('/srv/git/app.git')!;
      expect(local.method, GitAuthMethod.local);
      expect(parseGitRemote('   '), isNull);
    });

    test('embedded credentials are detected and masked', () {
      final remote = parseGitRemote('https://me:ghp_secret@example.com/a.git')!;
      expect(remote.embeddedCredentials, isTrue);
      expect(remote.username, 'me');
      expect(remote.displayUrl, isNot(contains('ghp_secret')));
      expect(remote.displayUrl, contains('<redacted>@example.com'));
      expect(
        redactGitUrl('https://me:token@example.com/a.git'),
        'https://<redacted>@example.com/a.git',
      );
    });

    test('the helper argument carries variable names, not the token', () {
      const auth = GitAuth(username: 'alice', token: 'ghp_super_secret');
      expect(auth.helperArg, contains(r'$GIT_TOKEN'));
      expect(auth.helperArg, isNot(contains('ghp_super_secret')));
      expect(auth.prependTo(['push']).take(2), ['-c', anything]);
      expect(auth.prependTo(['push']).last, 'push');
      expect(auth.environment['GIT_TOKEN'], 'ghp_super_secret');
      expect(auth.environment['GIT_TERMINAL_PROMPT'], '0');
      expect(const GitAuth().prependTo(['push']), ['push']);
    });
  });

  group('failure messages', () {
    test('SSH failures name the SSH method', () {
      final remote = parseGitRemote('git@github.com:acme/app.git')!;
      final message = describeGitAuthFailure(
        remote,
        'git@github.com: Permission denied (publickey).',
        tokenStored: false,
      );
      expect(message, contains('SSH key'));
      expect(message, contains('ssh-add'));
      expect(message, contains('Permission denied'));
    });

    test('HTTPS failures distinguish a stored token from none', () {
      final remote = parseGitRemote('https://example.com/a.git')!;
      final noToken = describeGitAuthFailure(
        remote,
        'remote: Invalid username or password.\n'
            'fatal: Authentication failed for https://example.com/a.git',
        tokenStored: false,
      );
      expect(noToken, contains('No token is stored'));
      expect(noToken, contains('HTTPS'));
      final withToken = describeGitAuthFailure(
        remote,
        'fatal: Authentication failed',
        tokenStored: true,
        backend: 'file vault',
      );
      expect(withToken, contains('rejected'));
      expect(withToken, contains('file vault'));
      expect(withToken, contains('HTTPS token'));
    });

    test('unrelated output passes through without a wrong hint', () {
      final remote = parseGitRemote('https://example.com/a.git')!;
      final message = describeGitAuthFailure(
        remote,
        'fatal: repository not found',
        tokenStored: false,
      );
      expect(message, contains('repository not found'));
      expect(message, contains('HTTPS system credential helper'));
      expect(message, isNot(contains('stored')));
    });

    test('a host key failure names known_hosts, not a token', () {
      final remote = parseGitRemote('ssh://git@example.com/a.git')!;
      final message = describeGitAuthFailure(
        remote,
        'Host key verification failed.',
        tokenStored: false,
      );
      expect(message, contains('known_hosts'));
      expect(message, contains('SSH key'));
    });
  });

  test('tokens are stored in the vault, not settings.json', () async {
    final dir = Directory.systemTemp.createTempSync('agy-git-auth-');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    addTearDown(state.dispose);
    await state.init();

    final remote = parseGitRemote('https://github.com/acme/app.git')!;
    expect(state.gitTokenStored(remote), isFalse);
    final error = await state.storeGitToken(remote, 'ghp_test_token_value');
    expect(error, isNull, reason: 'vault backend: ${state.gitTokenBackend}');
    expect(state.gitTokenStored(remote), isTrue);
    expect(state.vault.get('git:github.com'), 'ghp_test_token_value');

    await state.settingsStore.save();
    final settings = File('${dir.path}/settings.json');
    expect(settings.existsSync(), isTrue);
    expect(settings.readAsStringSync(), isNot(contains('ghp_test_token_value')));
    final files = dir
        .listSync(recursive: true)
        .whereType<File>()
        .map((file) => file.path)
        .where((path) => !path.endsWith('secrets.index.json'))
        .toList();
    // The encrypted vault is the only place the value may live on disk.
    for (final path in files) {
      if (path.endsWith('settings.json') || path.endsWith('conversations.json')) {
        continue;
      }
      final text = File(path).readAsStringSync();
      if (text.contains('ghp_test_token_value')) {
        expect(path, contains('secret'),
            reason: 'a token must only be written by the secret backend');
      }
    }

    await state.clearGitToken(remote);
    expect(state.gitTokenStored(remote), isFalse);
  });
}

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/automation.dart';
import 'package:antigravity_flutter/core/services/permissions.dart';

/// Permission scopes are the difference between "allow this command" and
/// "allow every command". The scope must follow the tool's real argument name.
void main() {
  group('scopeForTool', () {
    test('run_command scopes to the binary, not the whole shell', () {
      expect(
        scopeForTool('run_command', const {'CommandLine': 'git status'}),
        'command:git',
      );
      expect(
        scopeForTool('run_command', const {'CommandLine': '  npm test'}),
        'command:npm',
      );
      // Older callers used `command`.
      expect(scopeForTool('run_command', const {'command': 'ls -la'}), 'command:ls');
      expect(scopeForTool('run_command', const {'CommandLine': '  '}), 'command');
    });

    test('file writes scope to the path', () {
      expect(
        scopeForTool('write_file', const {'path': 'lib/a.dart'}),
        'fs.write:lib/a.dart',
      );
      expect(scopeForTool('edit_file', const {'file': 'x'}), 'fs.write:x');
    });

    test('mcp and browser tools group by server and family', () {
      expect(scopeForTool('mcp__github__create_issue', const {}), 'mcp:github');
      expect(scopeForTool('browser_click', const {}), 'browser');
      expect(scopeForTool('computer_click', const {}), 'computer');
    });
  });

  group('PermissionStore', () {
    test('an allow grant preauthorizes matching scopes', () {
      final store = PermissionStore();
      store.remember('command:git', 'git', true);
      expect(store.preauthorized('command:git')?.allowed, isTrue);
      expect(store.preauthorized('command:npm'), isNull);
    });

    test('a deny grant wins over a later prompt', () {
      final store = PermissionStore();
      store.remember('fs.write:/etc', 'etc', false);
      expect(store.preauthorized('fs.write:/etc/passwd')?.allowed, isFalse);
    });

    test('grants and audit survive a JSON round trip', () {
      final store = PermissionStore();
      store.remember('command:git', 'git', true);
      store.remember('mcp:github', 'github', false);
      final copy = PermissionStore()..load(store.toJson());
      expect(copy.grants.length, 2);
      expect(copy.audit.length, 2);
      expect(copy.preauthorized('command:git')?.allowed, isTrue);
    });

    test('revoke removes a single grant and records it', () {
      final store = PermissionStore();
      store.remember('command:git', 'git', true);
      final id = store.grants.single.id;
      store.revoke(id);
      expect(store.grants, isEmpty);
      expect(store.audit.first, contains('revoked'));
    });

    test('revokeAll clears grants and is auditable', () {
      final store = PermissionStore();
      store.remember('command:git', 'git', true);
      store.revokeAll();
      expect(store.grants, isEmpty);
      expect(store.audit.first, 'revoked all grants');
      expect(store.describe(), 'No stored permission grants.');
    });

    test('expired grants are not returned', () {
      final store = PermissionStore();
      store.grants.add(
        PermissionGrant(
          id: 'old',
          scope: 'command:git',
          label: 'git',
          createdAt: DateTime.now().toUtc().subtract(const Duration(days: 2)),
          expiresAt: DateTime.now().toUtc().subtract(const Duration(days: 1)),
        ),
      );
      expect(store.lookup('command:git'), isNull);
    });

    test('wildcard and path-prefix matches', () {
      final wildcard = PermissionGrant(
        id: 'w',
        scope: 'fs.write:*',
        label: 'all writes',
        createdAt: _epoch,
      );
      expect(wildcard.matches('fs.write:/a'), isTrue);
      final prefix = PermissionGrant(
        id: 'p',
        scope: 'fs.write:/a',
        label: 'a',
        createdAt: _epoch,
      );
      expect(prefix.matches('fs.write:/a/b'), isTrue);
      expect(prefix.matches('fs.write:/ab'), isFalse);
    });
  });
}

final _epoch = DateTime.utc(2026);

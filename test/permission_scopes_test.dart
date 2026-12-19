import 'dart:async';
import 'dart:io';

import 'package:antigravity_flutter/core/models/automation.dart';
import 'package:antigravity_flutter/core/services/permissions.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/automation/automation_panels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('permission store scopes', () {
    test(
      'session grants are not written; project grants are workspace-bound',
      () {
        final store = PermissionStore();
        store.remember('mcp:demo', 'demo', true, persistent: false);
        expect(store.preauthorized('mcp:demo')?.allowed, isTrue);
        expect(store.toJson()['grants'], isEmpty);

        store.remember(
          'fs.write:/a',
          'project write',
          true,
          persistent: true,
          workspace: '/projects/alpha/',
        );
        final roundTrip = PermissionStore()..load(store.toJson());
        expect(
          roundTrip
              .preauthorized('fs.write:/a/x', workspace: '/projects/alpha')
              ?.allowed,
          isTrue,
        );
        expect(
          roundTrip.preauthorized('fs.write:/a/x', workspace: '/projects/beta'),
          isNull,
        );
        expect(roundTrip.preauthorized('fs.write:/a/x')?.allowed, isTrue);
      },
    );
  });

  group('AppState permission lifetimes', () {
    late Directory dir;
    late Storage storage;
    late AppState state;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('agy-scopes-');
      storage = Storage(directory: dir, enforcePermissions: false);
      state = AppState(SettingsStore(storage), ConversationStore(storage));
      state.settings
        ..workspacePath = '/projects/alpha'
        ..resumeInterruptedRuns = false;
    });

    tearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    Future<void> approve(String duration) async {
      final completer = Completer<bool>();
      state.pendingPermission = PendingPermission(
        'mcp:demo',
        'call demo',
        true,
        completer,
      );
      state.resolvePermissionChoice(true, duration);
      expect(await completer.future, isTrue);
      expect(state.pendingPermission, isNull);
    }

    test('once allows the call without storing a grant', () async {
      await approve('once');
      expect(state.hub.permissions.grants, isEmpty);
      expect(state.hub.permissions.preauthorized('mcp:demo'), isNull);
      expect(
        state.hub.permissions.trail.first.reason,
        contains('allowed once'),
      );
    });

    test('session is remembered now but not persisted', () async {
      await approve('session');
      expect(state.hub.permissions.grants, hasLength(1));
      expect(state.hub.permissions.grants.single.persistent, isFalse);
      expect(state.hub.permissions.preauthorized('mcp:demo')?.allowed, isTrue);
      expect(state.hub.permissions.toJson()['grants'], isEmpty);
    });

    test('project is persisted only for the same workspace', () async {
      await approve('project');
      final grant = state.hub.permissions.grants.single;
      expect(grant.persistent, isTrue);
      expect(grant.workspace, '/projects/alpha');
      expect(
        state.hub.permissions
            .preauthorized('mcp:demo', workspace: '/projects/alpha')
            ?.allowed,
        isTrue,
      );
      expect(
        state.hub.permissions.preauthorized(
          'mcp:demo',
          workspace: '/projects/beta',
        ),
        isNull,
      );
      final copy = PermissionStore()..load(state.hub.permissions.toJson());
      expect(copy.grants.single.workspace, '/projects/alpha');
    });

    test('always persists across workspaces and deny is stored', () async {
      await approve('always');
      expect(
        state.hub.permissions
            .preauthorized('mcp:demo', workspace: '/projects/beta')
            ?.allowed,
        isTrue,
      );
      final completer = Completer<bool>();
      state.pendingPermission = PendingPermission(
        'command:git',
        'git push',
        true,
        completer,
      );
      state.resolvePermissionChoice(false, 'always');
      expect(await completer.future, isFalse);
      final deny = state.hub.permissions.preauthorized('command:git');
      expect(deny?.allowed, isFalse);
    });

    testWidgets('the permission dialog offers once/session/project/always', (
      tester,
    ) async {
      final completer = Completer<bool>();
      state.pendingPermission = PendingPermission(
        'mcp:demo',
        'call demo',
        false,
        completer,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ListenableBuilder(
            listenable: state,
            builder: (context, _) => PermissionGate(
              state: state,
              child: const Scaffold(body: Text('behind')),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Permission request'), findsOneWidget);
      await tester.tap(find.text('This session'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Once').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Allow'));
      await tester.pumpAndSettle();
      expect(await completer.future, isTrue);
      expect(state.hub.permissions.grants, isEmpty);
    });
  });
}

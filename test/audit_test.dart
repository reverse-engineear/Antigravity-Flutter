import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/audit_export.dart';
import 'package:antigravity_flutter/core/services/egress.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/permissions.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/services/tools.dart';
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

Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('condition not met within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  group('PermissionStore audit trail', () {
    test('records structured events and preserves the legacy strings', () {
      final store = PermissionStore();
      store.record(
        tool: 'run_command',
        scope: 'command:git',
        action: 'denied',
        source: 'user',
        reason: 'user said no',
        conversationId: 'c1',
      );
      store.remember('command:git', 'git status', true);
      store.revoke(store.grants.single.id);
      store.revokeAll();

      expect(store.audit.first, 'revoked all grants');
      expect(store.trail.first.action, 'revoked');
      expect(
        store.trail.map((e) => e.action).toList(),
        containsAll(['denied', 'allowed', 'revoked']),
      );
      final denied = store.trail.firstWhere((e) => e.action == 'denied');
      expect(denied.tool, 'run_command');
      expect(denied.scope, 'command:git');
      expect(denied.reason, 'user said no');
      expect(denied.conversationId, 'c1');
      expect(denied.summary, contains('DENIED'));
    });

    test('scrubs credentials and home paths before storage', () {
      final home =
          Platform.environment['HOME'] ??
          Platform.environment['USERPROFILE'] ??
          '/root';
      final store = PermissionStore();
      store.record(
        tool: 'run_command',
        scope: 'command:curl',
        action: 'allowed',
        source: 'runner',
        reason:
            'Authorization: Bearer abcdefghijklmnop '
            'and --token sk-1234567890abcdefghij at $home/project',
      );
      final stored = store.trail.single;
      expect(stored.reason, isNot(contains('abcdefghijklmnop')));
      expect(stored.reason, isNot(contains('sk-1234567890abcdefghij')));
      expect(stored.reason, contains('[REDACTED]'));
      expect(stored.reason, contains('~/project'));
    });

    test('events survive a JSON round trip and stay capped', () {
      final store = PermissionStore();
      for (var i = 0; i < PermissionStore.maxTrail + 20; i++) {
        store.record(
          tool: 'read_file',
          scope: 'fs.read:$i',
          action: 'allowed',
          source: 'tool_runner',
        );
      }
      expect(store.trail.length, PermissionStore.maxTrail);

      store.record(
        tool: 'write_file',
        scope: 'fs.write:a.txt',
        action: 'denied',
        source: 'plan',
        reason: 'Plan mode is read-only',
      );
      final copy = PermissionStore()..load(store.toJson());
      expect(copy.trail.length, PermissionStore.maxTrail);
      expect(copy.trail.first.scope, 'fs.write:a.txt');
      expect(copy.trail.first.action, 'denied');
      expect(copy.trail.first.reason, 'Plan mode is read-only');
    });
  });

  group('ToolRunner decisions', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('agy-audit-'));
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('a plan-mode refusal is a denied decision', () async {
      final decisions = <ToolDecision>[];
      final runner = ToolRunner(
        dir.path,
        mode: 'Plan',
        onDecision: decisions.add,
      );
      final result = await runner.run('write_file', {
        'path': 'a.txt',
        'content': 'x',
      });
      expect(result.failed, isTrue);
      expect(result.denied, isTrue);
      expect(decisions.single.allowed, isFalse);
      expect(decisions.single.tool, 'write_file');
      expect(decisions.single.scope, 'fs.write:a.txt');
      expect(decisions.single.reason, contains('Plan mode'));
    });

    test('a dangerous command with no confirmer is denied', () async {
      final decisions = <ToolDecision>[];
      final runner = ToolRunner(
        dir.path,
        sandboxMode: SandboxMode.off,
        onDecision: decisions.add,
      );
      final result = await runner.run('run_command', {
        'CommandLine': 'git push --force origin main',
      });
      expect(result.denied, isTrue);
      expect(decisions.single.allowed, isFalse);
      expect(decisions.single.scope, 'command:git');
      expect(decisions.single.reason, contains('explicit approval'));
    });

    test('an egress refusal is recorded as denied', () async {
      final decisions = <ToolDecision>[];
      final runner = ToolRunner(
        dir.path,
        egress: const EgressPolicy(blockByDefault: true),
        onDecision: decisions.add,
      );
      final result = await runner.run('web_fetch', {
        'url': 'https://example.com/data',
      });
      expect(result.denied, isTrue);
      expect(decisions.single.allowed, isFalse);
      expect(decisions.single.scope, 'web');
      expect(decisions.single.reason, isNotEmpty);
    });

    test('a workspace escape is recorded as denied', () async {
      final decisions = <ToolDecision>[];
      final runner = ToolRunner(dir.path, onDecision: decisions.add);
      final result = await runner.run('read_file', {'path': '../outside.txt'});
      expect(result.denied, isTrue);
      expect(decisions.single.allowed, isFalse);
      expect(decisions.single.reason, contains('Path escapes the workspace'));
    });

    test('an allowed read is recorded as allowed', () async {
      File('${dir.path}/note.txt').writeAsStringSync('hello');
      final decisions = <ToolDecision>[];
      final runner = ToolRunner(dir.path, onDecision: decisions.add);
      final result = await runner.run('read_file', {'path': 'note.txt'});
      expect(result.failed, isFalse);
      expect(result.denied, isFalse);
      expect(decisions.single.allowed, isTrue);
      expect(decisions.single.scope, 'fs.read:note.txt');
    });
  });

  group('audit export', () {
    test('CSV escapes commas, quotes and newlines', () {
      final events = [
        AuditEvent(
          time: DateTime.utc(2026, 12, 18, 10),
          tool: 'run_command',
          scope: 'command:echo',
          action: 'denied',
          source: 'user',
          reason: 'said "no", then\nstopped',
          conversationId: 'c1',
        ),
      ];
      final csv = auditCsv(events);
      expect(
        csv,
        startsWith('time,tool,scope,action,source,reason,conversationId\n'),
      );
      expect(csv, contains('2026-12-18T10:00:00.000Z'));
      expect(csv, contains('"said ""no"", then\nstopped"'));
    });

    test('JSON export round-trips the events', () {
      final events = [
        AuditEvent(
          time: DateTime.utc(2026, 12, 18, 10),
          tool: 'web_fetch',
          scope: 'web',
          action: 'denied',
          source: 'tool_runner',
          reason: 'blocked',
        ),
      ];
      final decoded = jsonDecode(auditJson(events)) as Map<String, dynamic>;
      expect(decoded['events'], hasLength(1));
      final first = (decoded['events'] as List).single as Map;
      expect(first['scope'], 'web');
      expect(first['action'], 'denied');
    });

    test('writeAuditExport writes csv and json into app storage', () async {
      final dir = Directory.systemTemp.createTempSync('agy-audit-exp-');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final storage = Storage(directory: dir, enforcePermissions: false);
      final store = PermissionStore()
        ..record(
          tool: 'read_file',
          scope: 'fs.read:a.txt',
          action: 'allowed',
          source: 'tool_runner',
        );
      final csv = await writeAuditExport(
        store: store,
        storage: storage,
        format: 'csv',
      );
      expect(csv.path, endsWith('audit.csv'));
      expect(csv.readAsStringSync(), contains('fs.read:a.txt'));
      final jsonFile = await writeAuditExport(
        store: store,
        storage: storage,
        format: 'json',
      );
      expect(jsonFile.path, endsWith('audit.json'));
      expect(
        (jsonDecode(jsonFile.readAsStringSync()) as Map)['events'],
        hasLength(1),
      );
    });
  });

  group('AppState wiring', () {
    late Directory dir;
    late Storage storage;
    late AppState state;

    Future<void> setUpState(List<List<LlmEvent>> turns) async {
      dir = Directory.systemTemp.createTempSync('agy-audit-loop-');
      storage = Storage(directory: dir, enforcePermissions: false);
      final scripted = ScriptedClient(turns);
      state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
        clientOverride: () => scripted,
      );
      await state.init();
      state.settings
        ..workspacePath = dir.path
        ..autoApproveTools = false
        ..requireApprovalForDangerous = true
        ..resumeInterruptedRuns = false
        ..selfCheckOnFinish = false;
      state.sandboxMode = SandboxMode.off;
    }

    tearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('a user-denied approval is recorded with its source', () async {
      await setUpState([
        [
          const LlmToolCall('call_1', 'run_command', {
            'CommandLine': 'rm -rf /',
          }),
          const LlmDone('tool_calls'),
        ],
        [const LlmText('Stopped.'), const LlmDone('stop')],
      ]);
      final running = state.send('delete');
      await waitFor(() => state.pendingApproval != null);
      state.resolveApproval(false);
      await running;

      final event = state.hub.permissions.trail.firstWhere(
        (e) => e.action == 'denied' && e.tool == 'run_command',
      );
      expect(event.source, 'approval');
      expect(event.scope, 'command:rm');
      expect(event.conversationId, isNotEmpty);
    });

    test('an approved command records the runner decision', () async {
      await setUpState([
        [
          const LlmToolCall('call_1', 'run_command', {
            'CommandLine': 'echo hi',
          }),
          const LlmDone('tool_calls'),
        ],
        [const LlmText('Done.'), const LlmDone('stop')],
      ]);
      final running = state.send('echo hi');
      await waitFor(() => state.pendingApproval != null);
      state.resolveApproval(true);
      await running;

      final event = state.hub.permissions.trail.firstWhere(
        (e) => e.tool == 'run_command' && e.source == 'tool_runner',
      );
      expect(event.action, 'allowed');
      expect(event.scope, 'command:echo');
    });

    test('a plan-mode refusal is recorded', () async {
      await setUpState([
        [
          const LlmToolCall('call_1', 'write_file', {
            'path': 'a.txt',
            'content': 'x',
          }),
          const LlmDone('tool_calls'),
        ],
        [const LlmText('Plan only.'), const LlmDone('stop')],
      ]);
      state.mode = 'Plan';
      await state.send('write a file');

      final event = state.hub.permissions.trail.firstWhere(
        (e) => e.source == 'plan',
      );
      expect(event.action, 'denied');
      expect(event.tool, 'write_file');
      expect(event.scope, 'fs.write:a.txt');
      expect(File('${dir.path}/a.txt').existsSync(), isFalse);
    });
  });
}

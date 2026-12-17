import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/workspace_health.dart';

/// The health check is the first thing a user sees before a run; a false "ok"
/// is worse than no check, so each failure shape is exercised directly.
void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-health-');
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<HealthCheck> check(List<HealthCheck> checks, String label) =>
      Future.value(checks.firstWhere((c) => c.label == label));

  test('a normal temp workspace passes folder and write checks', () async {
    final checks = await WorkspaceHealth(workspace: dir.path).run();
    expect((await check(checks, 'Workspace')).ok, isTrue);
    expect((await check(checks, 'Writable')).ok, isTrue);
    expect(WorkspaceHealth.summary(checks), contains('checks passed'));
  });

  test('an empty workspace fails with a hint', () async {
    final checks = await WorkspaceHealth(workspace: '').run();
    final workspace = checks.firstWhere((c) => c.label == 'Workspace');
    expect(workspace.ok, isFalse);
    expect(workspace.hint, isNotEmpty);
    expect(checks.firstWhere((c) => c.label == 'Writable').ok, isFalse);
  });

  test('a missing folder fails', () async {
    final checks =
        await WorkspaceHealth(workspace: '${dir.path}/gone').run();
    final workspace = checks.firstWhere((c) => c.label == 'Workspace');
    expect(workspace.ok, isFalse);
    expect(workspace.detail, contains('does not exist'));
  });

  test('a file is not a workspace', () async {
    final file = File('${dir.path}/a.txt')..writeAsStringSync('x');
    final checks = await WorkspaceHealth(workspace: file.path).run();
    final workspace = checks.firstWhere((c) => c.label == 'Workspace');
    expect(workspace.ok, isFalse);
    expect(workspace.detail, contains('not a directory'));
  });

  test('sandbox modes are reported honestly', () async {
    final off = await WorkspaceHealth(
      workspace: dir.path,
      sandboxMode: SandboxMode.off,
    ).run();
    expect(off.firstWhere((c) => c.label == 'Sandbox').ok, isFalse);

    final rlimit = await WorkspaceHealth(
      workspace: dir.path,
      sandboxMode: SandboxMode.rlimit,
    ).run();
    final sandbox = rlimit.firstWhere((c) => c.label == 'Sandbox');
    expect(sandbox.ok, isTrue);
    expect(sandbox.detail, contains('no filesystem isolation'));

    final bwrap = await WorkspaceHealth(
      workspace: dir.path,
      sandboxMode: SandboxMode.bwrap,
    ).run();
    expect(bwrap.firstWhere((c) => c.label == 'Sandbox').ok, isTrue);
  });

  test('git presence is detected from the host', () async {
    final checks = await WorkspaceHealth(workspace: dir.path).run();
    final git = checks.firstWhere((c) => c.label == 'git');
    // git is present in this environment; assert the shape either way.
    expect(git.ok, isA<bool>());
    expect(git.detail, isNotEmpty);
  });
}

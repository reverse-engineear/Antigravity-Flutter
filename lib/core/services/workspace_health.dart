/// Read-only checks shown before the first agent run.
///
/// The point is to fail loudly on the host problems that otherwise surface as
/// a confusing tool error five minutes into a task: no workspace, a path that
/// is not a directory, a directory the app cannot write, a missing git binary,
/// or a sandbox that fell back to resource limits.
library;

import 'dart:io';

import 'sandbox.dart';

class HealthCheck {
  final String label;
  final bool ok;
  final String detail;
  final String hint;

  const HealthCheck({
    required this.label,
    required this.ok,
    required this.detail,
    this.hint = '',
  });
}

class WorkspaceHealth {
  final String workspace;
  final SandboxMode sandboxMode;

  const WorkspaceHealth({
    required this.workspace,
    this.sandboxMode = SandboxMode.rlimit,
  });

  Future<List<HealthCheck>> run() async {
    final checks = <HealthCheck>[];
    final root = workspace.trim();
    checks.add(await _workspace(root));
    checks.add(await _writable(root));
    checks.add(_sandbox());
    checks.add(
      await _binary('git', 'Git integration and the side-panel review'),
    );
    final shell = Platform.isWindows ? 'cmd' : 'sh';
    checks.add(await _binary(shell, 'Command execution'));
    return checks;
  }

  Future<HealthCheck> _workspace(String root) async {
    if (root.isEmpty) {
      return const HealthCheck(
        label: 'Workspace',
        ok: false,
        detail: 'No folder is selected.',
        hint: 'Open a folder from the sidebar before running the agent.',
      );
    }
    final type = FileSystemEntity.typeSync(root);
    if (type == FileSystemEntityType.notFound) {
      return HealthCheck(
        label: 'Workspace',
        ok: false,
        detail: '$root does not exist.',
        hint: 'Pick an existing folder, or create it first.',
      );
    }
    if (type != FileSystemEntityType.directory) {
      return HealthCheck(
        label: 'Workspace',
        ok: false,
        detail: '$root is not a directory.',
        hint: 'Choose a folder, not a file.',
      );
    }
    return HealthCheck(label: 'Workspace', ok: true, detail: root);
  }

  Future<HealthCheck> _writable(String root) async {
    if (root.isEmpty || !Directory(root).existsSync()) {
      return const HealthCheck(
        label: 'Writable',
        ok: false,
        detail: 'Skipped: no usable workspace.',
      );
    }
    final probe = File(
      '$root/.antigravity-health-'
      '${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      probe.writeAsStringSync('ok');
      probe.deleteSync();
      return const HealthCheck(
        label: 'Writable',
        ok: true,
        detail: 'The agent can create and delete files here.',
      );
    } catch (error) {
      try {
        if (probe.existsSync()) probe.deleteSync();
      } catch (_) {}
      return HealthCheck(
        label: 'Writable',
        ok: false,
        detail: 'Cannot write: $error',
        hint: 'Check ownership and permissions, or choose another folder.',
      );
    }
  }

  HealthCheck _sandbox() => switch (sandboxMode) {
    SandboxMode.bwrap => const HealthCheck(
      label: 'Sandbox',
      ok: true,
      detail: 'bubblewrap namespace sandbox (probe passed).',
    ),
    SandboxMode.rlimit => const HealthCheck(
      label: 'Sandbox',
      ok: true,
      detail:
          'Resource limits only; no filesystem isolation on this '
          'host. Commands can write outside the workspace.',
      hint:
          'Run on a host where the bubblewrap probe passes for real '
          'confinement.',
    ),
    SandboxMode.off => const HealthCheck(
      label: 'Sandbox',
      ok: false,
      detail: 'Sandbox disabled.',
      hint:
          'Enable it in Settings > Security unless you accept that '
          'commands run with the app\'s full permissions.',
    ),
  };

  Future<HealthCheck> _binary(String name, String purpose) async {
    try {
      final result = await Process.run(Platform.isWindows ? 'where' : 'which', [
        name,
      ]);
      final paths = result.stdout
          .toString()
          .split(RegExp(r'\r?\n'))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      if (result.exitCode == 0 && paths.isNotEmpty) {
        return HealthCheck(label: name, ok: true, detail: paths.first);
      }
    } catch (_) {}
    return HealthCheck(
      label: name,
      ok: false,
      detail: '$name is not on PATH ($purpose).',
      hint: 'Install $name or fix PATH for the desktop session.',
    );
  }

  static String summary(List<HealthCheck> checks) {
    final failed = checks.where((check) => !check.ok).length;
    return failed == 0
        ? 'All ${checks.length} checks passed.'
        : '$failed of ${checks.length} checks need attention.';
  }
}

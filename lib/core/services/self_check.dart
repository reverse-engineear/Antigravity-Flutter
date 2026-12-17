/// Detects the project's own test command, so the agent can check its work
/// before declaring a task done instead of trusting that the edits compile.
///
/// Detection is deliberately conservative: only a command the repository
/// already advertises (a test script, a known manifest) is returned, and the
/// caller still runs it through the normal sandbox and tool policy.
library;

import 'dart:convert';
import 'dart:io';

class SelfCheckCommand {
  final String command;
  final String label;

  const SelfCheckCommand(this.command, this.label);
}

/// Returns the most specific check for [root], or null when the project does
/// not declare one. No command is invented for a directory with no manifest.
SelfCheckCommand? detectSelfCheck(String root) {
  if (root.trim().isEmpty) return null;
  final dir = Directory(root);
  if (!dir.existsSync()) return null;
  bool has(String name) => File('$root/$name').existsSync();

  if (has('pubspec.yaml')) {
    return const SelfCheckCommand('flutter test', 'Flutter tests');
  }
  if (has('package.json')) {
    final command = _npmTest(root);
    if (command != null) return SelfCheckCommand(command, 'npm tests');
  }
  if (has('Cargo.toml')) {
    return const SelfCheckCommand('cargo test --quiet', 'Cargo tests');
  }
  if (has('go.mod')) {
    return const SelfCheckCommand('go test ./...', 'Go tests');
  }
  if (has('pyproject.toml') ||
      has('setup.py') ||
      has('pytest.ini') ||
      has('tox.ini')) {
    return const SelfCheckCommand(
      'python3 -m pytest -q',
      'pytest',
    );
  }
  if (has('Makefile')) {
    final makefile = File('$root/Makefile');
    try {
      final text = makefile.readAsStringSync();
      if (RegExp(r'^test:', multiLine: true).hasMatch(text)) {
        return const SelfCheckCommand('make test', 'make test');
      }
    } catch (_) {}
  }
  return null;
}

String? _npmTest(String root) {
  try {
    final decoded =
        jsonDecode(File('$root/package.json').readAsStringSync());
    if (decoded is! Map) return null;
    final scripts = decoded['scripts'];
    if (scripts is! Map) return null;
    final test = scripts['test']?.toString() ?? '';
    if (test.trim().isEmpty) return null;
    // `npm test` is the project's own script; do not guess a runner.
    return 'npm test --silent';
  } catch (_) {
    return null;
  }
}

import 'dart:io';

class RuleFile {
  final String path;
  final String label;
  final String content;

  const RuleFile({
    required this.path,
    required this.label,
    required this.content,
  });
}

class ProjectRules {
  final List<RuleFile> files;
  final String global;

  const ProjectRules({this.files = const [], this.global = ''});

  bool get isEmpty => files.isEmpty && global.trim().isEmpty;

  /// Full rules text injected into the system prompt. Files are labelled so the
  /// model can cite which rule applied.
  String compose() {
    final buffer = StringBuffer();
    if (global.trim().isNotEmpty) {
      buffer.writeln('## Global rules');
      buffer.writeln(global.trim());
      buffer.writeln();
    }
    for (final file in files) {
      buffer.writeln('## ${file.label}');
      final content = file.content.trim();
      buffer.writeln(
        content.length > 24000
            ? '${content.substring(0, 24000)}\n… truncated'
            : content,
      );
      buffer.writeln();
    }
    return buffer.toString().trim();
  }
}

/// Loads project rule files the way Antigravity does for its context: an
/// `AGENTS.md` at the workspace root, plus `.antigravity/rules.md` (and its
/// `AGENTS.md`). Global rules come from settings.
Future<ProjectRules> loadProjectRules(String workspace, String global) async {
  final files = <RuleFile>[];
  if (workspace.trim().isNotEmpty) {
    final candidates = <({String relative, String label})>[
      (
        relative: 'AGENTS.md',
        label: 'AGENTS.md (project)',
      ),
      (
        relative: '.antigravity/rules.md',
        label: '.antigravity/rules.md',
      ),
      (
        relative: '.antigravity/AGENTS.md',
        label: '.antigravity/AGENTS.md',
      ),
    ];
    for (final candidate in candidates) {
      final file = File('$workspace/${candidate.relative}');
      try {
        if (!await file.exists()) continue;
        final stat = await file.stat();
        if (stat.size > 128 * 1024) continue;
        files.add(
          RuleFile(
            // Workspace-relative so the editor's path guard accepts it.
            path: candidate.relative,
            label: candidate.label,
            content: await file.readAsString(),
          ),
        );
      } catch (_) {
        // A malformed or unreadable rules file should not block the agent.
      }
    }
  }
  return ProjectRules(files: files, global: global);
}

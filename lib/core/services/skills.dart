import 'dart:io';

import 'frontmatter.dart';

/// A reusable instruction bundle, discovered from
/// `.antigravity/skills/<name>/SKILL.md` in the workspace or the user's home.
class SkillDefinition {
  final String id;
  final String name;
  final String description;
  final String body;
  final String path;
  final bool enabled;

  const SkillDefinition({
    required this.id,
    required this.name,
    required this.description,
    required this.body,
    this.path = '',
    this.enabled = true,
  });

  static SkillDefinition? parse(String source, {String path = '', String id = ''}) {
    final front = FrontMatter.parse(source);
    final name = front.fields['name']?.trim() ?? '';
    final body = front.body.trim();
    if (name.isEmpty && body.isEmpty) return null;
    return SkillDefinition(
      id: id.isNotEmpty
          ? id
          : (front.fields['id']?.trim().isNotEmpty == true
              ? front.fields['id']!.trim()
              : _slug(name.isEmpty ? path : name)),
      name: name.isEmpty ? _slug(path) : name,
      description: front.fields['description']?.trim() ?? '',
      body: body,
      path: path,
    );
  }

  static String _slug(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');

  String get summary =>
      description.isEmpty ? '$name · ${body.split('\n').first}' : description;
}

/// Discovers skills from a list of roots. Each root contains one directory per
/// skill with a `SKILL.md`; a single root-level `SKILL.md` is also accepted.
class SkillLibrary {
  final List<SkillDefinition> skills = [];
  final Set<String> disabled = {};

  Future<void> discover(List<String> roots) async {
    final found = <String, SkillDefinition>{};
    for (final root in roots) {
      if (root.trim().isEmpty) continue;
      final dir = Directory(root);
      if (!await dir.exists()) continue;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! Directory) continue;
        final file = File('${entity.path}/SKILL.md');
        if (!await file.exists()) continue;
        try {
          final parsed = SkillDefinition.parse(
            await file.readAsString(),
            path: file.path,
            id: entity.uri.pathSegments.last,
          );
          if (parsed != null) found[parsed.id] = parsed;
        } catch (_) {
          // Unreadable skill files are skipped rather than failing discovery.
        }
      }
      final direct = File('${dir.path}/SKILL.md');
      if (await direct.exists()) {
        try {
          final parsed = SkillDefinition.parse(
            await direct.readAsString(),
            path: direct.path,
            id: 'workspace',
          );
          if (parsed != null) found[parsed.id] = parsed;
        } catch (_) {}
      }
    }
    skills
      ..clear()
      ..addAll(
        found.values.toList()..sort((a, b) => a.name.compareTo(b.name)),
      );
  }

  List<SkillDefinition> get active =>
      skills.where((s) => !disabled.contains(s.id)).toList();

  SkillDefinition? byName(String name) {
    final wanted = name.toLowerCase();
    for (final skill in skills) {
      if (skill.id.toLowerCase() == wanted || skill.name.toLowerCase() == wanted) {
        return skill;
      }
    }
    return null;
  }

  /// Picks the skills whose name/description share vocabulary with the prompt.
  /// Name hits weigh more than description hits.
  List<SkillDefinition> match(String prompt, {int limit = 3}) {
    final wanted = prompt
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length > 3)
        .toSet();
    if (wanted.isEmpty) return const [];
    final scored = <(SkillDefinition, int)>[];
    for (final skill in active) {
      final nameTokens = skill.name
          .toLowerCase()
          .split(RegExp(r'[^a-z0-9]+'))
          .where((t) => t.length > 3)
          .toSet();
      final descTokens = '${skill.description} ${skill.body}'
          .toLowerCase()
          .split(RegExp(r'[^a-z0-9]+'))
          .where((t) => t.length > 3)
          .toSet();
      final score = wanted.intersection(nameTokens).length * 3 +
          wanted.intersection(descTokens).length;
      if (score > 0) scored.add((skill, score));
    }
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final entry in scored.take(limit)) entry.$1];
  }

  String renderPrompt(String prompt) {
    final selected = match(prompt);
    if (selected.isEmpty) return '';
    final buffer = StringBuffer('Relevant skills (follow their instructions):\n');
    for (final skill in selected) {
      buffer.writeln('### ${skill.name}');
      if (skill.description.isNotEmpty) buffer.writeln(skill.description);
      buffer.writeln(skill.body);
      buffer.writeln();
    }
    return buffer.toString().trimRight();
  }

  String describe() {
    if (skills.isEmpty) return 'No skills found.';
    final buffer = StringBuffer();
    for (final skill in skills) {
      buffer.writeln(
        '- ${skill.id} [${disabled.contains(skill.id) ? 'off' : 'on'}] ${skill.name}: ${skill.summary}',
      );
    }
    return buffer.toString().trimRight();
  }
}

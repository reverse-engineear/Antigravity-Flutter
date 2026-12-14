import 'dart:io';

import 'frontmatter.dart';

/// A named subagent blueprint. The shipped harness exposes `define_subagent`
/// and a registry of custom agents; this is the durable definition it edits.
class AgentDefinition {
  final String id;
  final String name;
  final String description;
  final String instructions;
  final String model;
  final List<String> tools;
  final bool builtin;

  const AgentDefinition({
    required this.id,
    required this.name,
    required this.description,
    required this.instructions,
    this.model = '',
    this.tools = const [],
    this.builtin = false,
  });

  static AgentDefinition? parse(String source, {String id = '', String path = ''}) {
    final front = FrontMatter.parse(source);
    final name = front.fields['name']?.trim() ?? '';
    final body = front.body.trim();
    if (name.isEmpty && body.isEmpty) return null;
    final rawId = id.isNotEmpty
        ? id
        : (front.fields['id']?.trim().isNotEmpty == true
            ? front.fields['id']!.trim()
            : _slug(name));
    return AgentDefinition(
      id: rawId,
      name: name.isEmpty ? _slug(path) : name,
      description: front.fields['description']?.trim() ?? '',
      instructions: body,
      model: front.fields['model']?.trim() ?? '',
      tools: front.list('tools'),
    );
  }

  static String _slug(String text) {
    final slug = text
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return slug.isEmpty ? 'agent' : slug;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'instructions': instructions,
        'model': model,
        'tools': tools,
      };

  factory AgentDefinition.fromJson(Map<String, dynamic> json) => AgentDefinition(
        id: json['id']?.toString() ?? '',
        name: json['name']?.toString() ?? '',
        description: json['description']?.toString() ?? '',
        instructions: json['instructions']?.toString() ?? '',
        model: json['model']?.toString() ?? '',
        tools: (json['tools'] as List? ?? const [])
            .map((e) => e.toString())
            .toList(),
      );

  String render() {
    final buffer = StringBuffer('You are the "${name}" subagent.');
    if (description.isNotEmpty) buffer.writeln(description);
    if (tools.isNotEmpty) {
      buffer.writeln('Restrict yourself to these tools: ${tools.join(', ')}.');
    }
    if (instructions.isNotEmpty) {
      buffer.writeln();
      buffer.writeln(instructions);
    }
    return buffer.toString().trimRight();
  }
}

class AgentLibrary {
  final List<AgentDefinition> definitions = [];

  void load(Map<String, dynamic>? json) {
    definitions.clear();
    final raw = json?['agents'];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is Map) {
          definitions.add(
            AgentDefinition.fromJson(entry.cast<String, dynamic>()),
          );
        }
      }
    }
  }

  Map<String, dynamic> toJson() => {
        'agents': definitions
            .where((d) => !d.builtin)
            .map((d) => d.toJson())
            .toList(),
      };

  Future<void> discover(List<String> roots) async {
    for (final root in roots) {
      if (root.trim().isEmpty) continue;
      final dir = Directory(root);
      if (!await dir.exists()) continue;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File || !entity.path.toLowerCase().endsWith('.md')) {
          continue;
        }
        try {
          final parsed = AgentDefinition.parse(
            await entity.readAsString(),
            id: entity.uri.pathSegments.last.replaceAll('.md', ''),
            path: entity.path,
          );
          if (parsed == null) continue;
          final index = definitions.indexWhere((d) => d.id == parsed.id);
          if (index >= 0) {
            definitions[index] = parsed;
          } else {
            definitions.add(parsed);
          }
        } catch (_) {}
      }
    }
  }

  AgentDefinition? byId(String id) {
    final wanted = id.toLowerCase();
    for (final def in definitions) {
      if (def.id.toLowerCase() == wanted || def.name.toLowerCase() == wanted) {
        return def;
      }
    }
    return null;
  }

  AgentDefinition add(AgentDefinition definition) {
    definitions.removeWhere((d) => d.id == definition.id);
    definitions.add(definition);
    return definition;
  }

  bool remove(String id) {
    final before = definitions.length;
    definitions.removeWhere((d) => d.id == id);
    return definitions.length < before;
  }

  String describe() {
    if (definitions.isEmpty) return 'No custom agents defined.';
    final buffer = StringBuffer();
    for (final def in definitions) {
      buffer.writeln(
        '- ${def.id} · ${def.name}: ${def.description.isEmpty ? 'custom subagent' : def.description}',
      );
    }
    return buffer.toString().trimRight();
  }
}

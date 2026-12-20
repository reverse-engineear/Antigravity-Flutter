import 'dart:convert';
import 'dart:io';

import 'builtin_packs.dart';

/// A rule pack: one markdown file of instructions, optionally declaring which
/// model it was written for.
///
/// The declaration is front-matter, so a pack collected from elsewhere can be
/// dropped into `rules/` unchanged:
///
/// ```markdown
/// ---
/// model: Gemini 3 Pro
/// description: House style for this repo
/// ---
/// # Rules
/// ...
/// ```
///
/// `content` is the body with the front-matter removed, so the block is never
/// injected into the prompt as if it were an instruction.
class RuleFile {
  final String path;
  final String label;
  final String content;
  final String model;
  final String description;

  /// Optional self-test: a prompt whose reply should contain [keywords]. The
  /// pair lets a pack be checked against the model it names without guessing.
  final String probe;
  final List<String> keywords;

  /// True when the pack is compiled into the app (`builtin:<id>`) rather than
  /// read from the workspace. A built-in pack is only injected when active.
  final bool builtin;

  /// Absolute path for a rule file that lives under an extra workspace root
  /// (multi-root workspaces), so the UI can preview it. Empty for the primary
  /// workspace, where [path] is already workspace-relative.
  final String rootPath;

  const RuleFile({
    required this.path,
    required this.label,
    required this.content,
    this.model = '',
    this.description = '',
    this.probe = '',
    this.keywords = const [],
    this.builtin = false,
    this.rootPath = '',
  });

  /// A pack that names a model can be activated as a unit; an unlabelled file
  /// is context that is always injected, as before.
  bool get isPack => model.trim().isNotEmpty;
}

class ProjectRules {
  final List<RuleFile> files;
  final String global;

  /// Workspace-relative path of the active pack, or empty for "inject every
  /// rule file". The model binding only applies to the active pack.
  final String active;

  const ProjectRules({
    this.files = const [],
    this.global = '',
    this.active = '',
  });

  bool get isEmpty =>
      global.trim().isEmpty &&
      files.where((file) => !file.builtin).isEmpty &&
      activeFile == null;

  RuleFile? get activeFile {
    if (active.trim().isEmpty) return null;
    for (final file in files) {
      if (file.path == active) return file;
    }
    return null;
  }

  /// The model label declared by the active pack, or empty. An unknown label
  /// is resolved by the caller, which can fall back to the selected model.
  String get activeModel => activeFile?.model.trim() ?? '';

  /// Full rules text injected into the system prompt. Files are labelled so the
  /// model can cite which rule applied. When a pack is active only that pack
  /// (plus global rules) is injected; otherwise every file is.
  String compose() {
    final buffer = StringBuffer();
    if (global.trim().isNotEmpty) {
      buffer.writeln('## Global rules');
      buffer.writeln(global.trim());
      buffer.writeln();
    }
    final selected = activeFile;
    // Inactive built-in packs stay dormant: they are only injected when chosen
    // as the active pack.
    final chosen = selected == null
        ? files.where((file) => !file.builtin).toList()
        : [selected];
    for (final file in chosen) {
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

/// Splits optional front-matter from a rule file. Two shapes are accepted, both
/// fenced so a markdown body cannot be misread as metadata:
///
/// - `key: value` lines (quoted values allowed),
/// - a single JSON object (`{"model": "..."}`).
///
/// Recognised keys: `model` (binding), `description`, `probe` (a self-test
/// prompt) and `expect` (comma-separated words the probe reply should contain).
///
/// An unterminated fence is treated as ordinary content: a half-written pack
/// must not silently lose its instructions.
({Map<String, String> meta, String body}) parseRuleFrontMatter(String raw) {
  final text = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
  final lines = text.split('\n');
  if (lines.isEmpty || lines.first.trim() != '---') {
    return (meta: const {}, body: text);
  }
  var end = -1;
  for (var i = 1; i < lines.length; i++) {
    final trimmed = lines[i].trim();
    if (trimmed == '---' || trimmed == '...') {
      end = i;
      break;
    }
  }
  if (end < 0) return (meta: const {}, body: text);
  final block = lines.sublist(1, end).join('\n').trim();
  final meta = <String, String>{};
  if (block.startsWith('{')) {
    try {
      final decoded = jsonDecode(block);
      if (decoded is Map) {
        for (final entry in decoded.entries) {
          final value = entry.value;
          if (value is String && value.trim().isNotEmpty) {
            meta[entry.key.toString().toLowerCase()] = value.trim();
          }
        }
      }
    } catch (_) {
      // Malformed JSON front-matter leaves the pack unlabelled rather than
      // hiding its instructions.
    }
  } else {
    for (final line in block.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final colon = trimmed.indexOf(':');
      if (colon <= 0) continue;
      final key = trimmed.substring(0, colon).trim().toLowerCase();
      var value = trimmed.substring(colon + 1).trim();
      if (value.length >= 2 &&
          ((value.startsWith('"') && value.endsWith('"')) ||
              (value.startsWith("'") && value.endsWith("'")))) {
        value = value.substring(1, value.length - 1).trim();
      }
      if (key.isNotEmpty && value.isNotEmpty) meta[key] = value;
    }
  }
  return (meta: meta, body: lines.sublist(end + 1).join('\n').trimLeft());
}

/// An extra folder mounted beside the primary workspace root (multi-root /
/// monorepo). Rule files from every root are loaded with labels showing which
/// root they came from.
class RuleRoot {
  final String id;
  final String name;
  final String path;

  const RuleRoot({required this.id, required this.name, required this.path});
}

/// Loads project rule files the way Antigravity does for its context: an
/// `AGENTS.md` at the workspace root, plus `.antigravity/rules.md` (and its
/// `AGENTS.md`), plus any `*.md` pack in `rules/`. Extra workspace roots get
/// the same treatment, with root-qualified labels and stable synthetic ids so
/// packs in different roots cannot collide. Global rules come from settings.
Future<ProjectRules> loadProjectRules(
  String workspace,
  String global, {
  String active = '',
  List<RuleRoot> extraRoots = const [],
}) async {
  final files = <RuleFile>[];
  if (workspace.trim().isNotEmpty) {
    final root = await _canonical(workspace);
    final candidates = <({String relative, String label})>[
      (relative: 'AGENTS.md', label: 'AGENTS.md (project)'),
      (relative: '.antigravity/rules.md', label: '.antigravity/rules.md'),
      (relative: '.antigravity/AGENTS.md', label: '.antigravity/AGENTS.md'),
    ];
    for (final candidate in candidates) {
      await _addRuleFile(files, root, candidate.relative, candidate.label);
    }
    await _addRuleDirectory(files, root, 'rules');
  }
  for (final extra in extraRoots) {
    if (extra.path.trim().isEmpty) continue;
    final root = await _canonical(extra.path);
    final prefix = 'root:${extra.id}';
    final name = extra.name.trim().isEmpty ? 'root' : extra.name.trim();
    final candidates = <({String relative, String label})>[
      (relative: 'AGENTS.md', label: '$name/AGENTS.md'),
      (relative: '.antigravity/rules.md', label: '$name/.antigravity/rules.md'),
      (
        relative: '.antigravity/AGENTS.md',
        label: '$name/.antigravity/AGENTS.md',
      ),
    ];
    for (final candidate in candidates) {
      await _addRuleFile(
        files,
        root,
        candidate.relative,
        candidate.label,
        pathPrefix: prefix,
        rootPath: extra.path.trim(),
      );
    }
    await _addRuleDirectory(
      files,
      root,
      'rules',
      pathPrefix: prefix,
      labelPrefix: name,
      rootPath: extra.path.trim(),
    );
  }
  for (final builtin in kBuiltinPacks) {
    final parsed = parseRuleFrontMatter(builtin.raw);
    files.add(
      RuleFile(
        path: 'builtin:${builtin.id}',
        label: builtin.label,
        content: parsed.body,
        model: parsed.meta['model'] ?? '',
        description: parsed.meta['description'] ?? '',
        probe: parsed.meta['probe'] ?? '',
        keywords: (parsed.meta['expect'] ?? '')
            .split(',')
            .map((word) => word.trim())
            .where((word) => word.isNotEmpty)
            .toList(),
        builtin: true,
      ),
    );
  }
  return ProjectRules(files: files, global: global, active: active.trim());
}

Future<void> _addRuleFile(
  List<RuleFile> files,
  String root,
  String relative,
  String label, {
  String pathPrefix = '',
  String rootPath = '',
}) async {
  try {
    final file = File('$root/$relative');
    if (!await file.exists()) return;
    // A symlinked rule file must still resolve inside the workspace, otherwise
    // a downloaded pack could pull arbitrary host text into the prompt.
    final resolved = await file.resolveSymbolicLinks();
    if (!_inside(root, resolved)) return;
    final stat = await file.stat();
    if (stat.size > 128 * 1024) return;
    final raw = await file.readAsString();
    final parsed = parseRuleFrontMatter(raw);
    files.add(
      RuleFile(
        // Workspace-relative, or `root:<id>/...` for an extra root, so the
        // editor's path guard and the active-pack id stay unambiguous.
        path: pathPrefix.isEmpty ? relative : '$pathPrefix/$relative',
        label: label,
        content: parsed.body,
        rootPath: rootPath.isEmpty ? '' : '$rootPath/$relative',
        model: parsed.meta['model'] ?? '',
        description: parsed.meta['description'] ?? '',
        probe: parsed.meta['probe'] ?? '',
        keywords: (parsed.meta['expect'] ?? '')
            .split(',')
            .map((word) => word.trim())
            .where((word) => word.isNotEmpty)
            .toList(),
      ),
    );
  } catch (_) {
    // A malformed or unreadable rules file should not block the agent.
  }
}

/// Scans a pack directory (`rules/*.md`). Ordering is by file name so the list
/// is stable between reloads; the directory is capped so a huge drop-in folder
/// cannot stall a run.
Future<void> _addRuleDirectory(
  List<RuleFile> files,
  String root,
  String relative, {
  String pathPrefix = '',
  String labelPrefix = '',
  String rootPath = '',
}) async {
  const int maxPacks = 32;
  try {
    final dir = Directory('$root/$relative');
    if (!await dir.exists()) return;
    final entries = await dir
        .list(followLinks: false)
        .where((entry) => entry is File)
        .cast<File>()
        .toList();
    entries.sort((a, b) => a.path.compareTo(b.path));
    var added = 0;
    for (final entry in entries) {
      if (added >= maxPacks) break;
      final name = entry.uri.pathSegments.last;
      if (!name.toLowerCase().endsWith('.md')) continue;
      final before = files.length;
      final child = '$relative/$name';
      final label = labelPrefix.isEmpty ? child : '$labelPrefix/$child';
      await _addRuleFile(
        files,
        root,
        child,
        label,
        pathPrefix: pathPrefix,
        rootPath: pathPrefix.isEmpty
            ? ''
            : (rootPath.isEmpty ? root : rootPath),
      );
      if (files.length > before) added++;
    }
  } catch (_) {
    // A missing or unreadable pack directory is not an error.
  }
}

Future<String> _canonical(String path) async {
  try {
    return await Directory(path).resolveSymbolicLinks();
  } catch (_) {
    return path;
  }
}

bool _inside(String root, String path) {
  String norm(String value) {
    var clean = value.replaceAll('\\', '/');
    while (clean.length > 1 && clean.endsWith('/')) {
      clean = clean.substring(0, clean.length - 1);
    }
    return Platform.isWindows ? clean.toLowerCase() : clean;
  }

  final base = norm(root);
  final target = norm(path);
  return target == base || target.startsWith('$base/');
}

import 'dart:convert';

import '../models/automation.dart';

class MemoryHit {
  final MemoryEntry entry;
  final double score;
  const MemoryHit(this.entry, this.score);
}

/// Token-overlap retrieval with a recency prior. Deterministic, so the memory
/// panel and the prompt builder always agree on what was recalled.
class MemoryStore {
  final List<MemoryEntry> entries = [];
  static const int maxEntries = 400;

  void load(Map<String, dynamic>? json) {
    entries.clear();
    final raw = json?['entries'];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is Map) {
          entries.add(MemoryEntry.fromJson(entry.cast<String, dynamic>()));
        }
      }
    }
  }

  Map<String, dynamic> toJson() => {
        'entries': entries.map((e) => e.toJson()).toList(),
      };

  /// Adds a note. `workspace` scope is tagged with the project so recall in
  /// another repository does not surface this one's facts.
  MemoryEntry add(
    String text, {
    String scope = 'workspace',
    List<String> tags = const [],
    String project = '',
  }) {
    final now = DateTime.now().toUtc();
    final effectiveScope = scope == 'workspace' && project.trim().isNotEmpty
        ? 'workspace@${project.trim()}'
        : scope;
    final entry = MemoryEntry(
      id: 'mem_${now.microsecondsSinceEpoch}',
      text: text.trim(),
      scope: effectiveScope,
      tags: tags,
      createdAt: now,
      updatedAt: now,
    );
    entries.add(entry);
    if (entries.length > maxEntries) entries.removeAt(0);
    return entry;
  }

  /// Edits the text, tags or scope of an existing note. Returns false when the
  /// id is gone, so the UI can refresh instead of silently doing nothing.
  bool update(
    String id, {
    String? text,
    List<String>? tags,
    String? scope,
  }) {
    final index = entries.indexWhere((entry) => entry.id == id);
    if (index < 0) return false;
    final entry = entries[index];
    final nextText = text?.trim();
    entries[index] = entry.copyWith(
      text: nextText == null || nextText.isEmpty ? entry.text : nextText,
      tags: tags ?? entry.tags,
      scope: scope ?? entry.scope,
      updatedAt: DateTime.now().toUtc(),
    );
    return true;
  }

  bool remove(String id) {
    final before = entries.length;
    entries.removeWhere((e) => e.id == id);
    return entries.length < before;
  }

  void touch(String id) {
    final index = entries.indexWhere((e) => e.id == id);
    if (index < 0) return;
    final entry = entries[index];
    entries[index] = entry.copyWith(
      uses: entry.uses + 1,
      updatedAt: DateTime.now().toUtc(),
    );
  }

  static Set<String> _tokens(String text) => text
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9_./-]+'))
      // A trailing full stop or slash is punctuation, not part of a word, but
      // an inner dot (`a.dart`) or slash (`src/lib`) is meaningful.
      .map((token) => token.replaceAll(RegExp(r'^[._/-]+|[._/-]+$'), ''))
      .where((token) => token.length > 2)
      .toSet();

  /// True when a note may be shown to [project]: global/user notes always,
  /// project notes only in that project. Legacy `workspace` notes predate
  /// scoping and stay visible until the user edits their scope.
  static bool visibleIn(MemoryEntry entry, String project) {
    if (project.trim().isEmpty) return true;
    final scope = entry.scope;
    if (scope == 'global' || scope == 'user') return true;
    if (scope == 'workspace') return true;
    if (scope.startsWith('workspace@')) {
      return scope.substring('workspace@'.length) == project.trim();
    }
    return true;
  }

  List<MemoryHit> search(String query, {int limit = 6, String project = ''}) {
    final visible = entries.where((entry) => visibleIn(entry, project));
    final wanted = _tokens(query);
    if (wanted.isEmpty) {
      final recent = [...visible]
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return [for (final e in recent.take(limit)) MemoryHit(e, 0)];
    }
    final now = DateTime.now().toUtc();
    final hits = <MemoryHit>[];
    for (final entry in visible) {
      final have = _tokens('${entry.text} ${entry.tags.join(' ')}');
      if (have.isEmpty) continue;
      final overlap = wanted.intersection(have).length.toDouble();
      if (overlap == 0) continue;
      final ageDays = now.difference(entry.updatedAt).inHours / 24.0;
      // Decay is a gentle prior: a month-old exact match still beats a fresh
      // vague one, and repeated use nudges a note up without dominating.
      final recency = 1.0 / (1.0 + ageDays / 30.0);
      final score =
          overlap / wanted.length + 0.15 * recency + 0.02 * entry.uses;
      hits.add(MemoryHit(entry, score));
    }
    hits.sort((a, b) => b.score.compareTo(a.score));
    return hits.take(limit).toList();
  }

  String render(String query, {int limit = 6, String project = ''}) {
    final hits = search(query, limit: limit, project: project);
    if (hits.isEmpty) return '';
    final buffer = StringBuffer();
    for (final hit in hits) {
      buffer.writeln('- ${hit.entry.text}');
    }
    return buffer.toString().trimRight();
  }

  /// A scope label without the project path, for compact UI text.
  static String scopeLabel(String scope) {
    final at = scope.indexOf('@');
    return at < 0 ? scope : scope.substring(0, at);
  }

  /// Merges near-duplicate notes by keeping the newest wording and drops the
  /// older copy. The shipped runtime asks a model to consolidate; this is the
  /// deterministic fallback used when no model call is available.
  int consolidate() {
    final seen = <String, int>{};
    var removed = 0;
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final key = _tokens(entry.text).toList()..sort();
      final signature = key.take(8).join(' ');
      if (signature.isEmpty) continue;
      final first = seen[signature];
      if (first == null) {
        seen[signature] = i;
        continue;
      }
      if (entries[first].updatedAt.isBefore(entry.updatedAt)) {
        entries[first] = entry;
      }
      entries.removeAt(i);
      i--;
      removed++;
    }
    return removed;
  }

  String describe() {
    if (entries.isEmpty) return 'No memories stored.';
    final buffer = StringBuffer();
    for (final entry in entries.reversed.take(30)) {
      buffer.writeln('- [${entry.scope}] ${entry.text}');
    }
    return buffer.toString().trimRight();
  }

  String encodeJson() => jsonEncode(toJson());
}

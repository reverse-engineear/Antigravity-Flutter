/// Crash recovery for unsaved editor buffers.
///
/// The editor writes a buffer here after a short idle pause, and clears the
/// entry on save or discard. On the next launch the entries become dirty tabs,
/// so a crash or a closed window never silently loses typing. Buffers are
/// capped in count and size, and the file is written atomically so a crash
/// during the write cannot corrupt the previous recovery state.
library;

import 'dart:convert';

import './storage.dart';

class EditorRecoveryEntry {
  final String path;
  final String text;
  final DateTime updatedAt;

  const EditorRecoveryEntry({
    required this.path,
    required this.text,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'path': path,
        'text': text,
        'updatedAt': updatedAt.toUtc().toIso8601String(),
      };

  factory EditorRecoveryEntry.fromJson(Map<String, dynamic> json) =>
      EditorRecoveryEntry(
        path: json['path']?.toString() ?? '',
        text: json['text']?.toString() ?? '',
        updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? '')
                ?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );
}

class EditorRecovery {
  static const String fileName = 'editor-recovery.json';

  /// Bounds: a runaway paste cannot grow the recovery file without limit.
  static const int maxBuffers = 20;
  static const int maxBufferBytes = 512 * 1024;

  final Storage storage;
  final Map<String, EditorRecoveryEntry> _entries = {};
  bool loaded = false;

  EditorRecovery(this.storage);

  List<EditorRecoveryEntry> get entries {
    final list = _entries.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  Future<void> load() async {
    _entries.clear();
    final json = await storage.readJson(fileName);
    final raw = json?['buffers'];
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map) continue;
        final entry =
            EditorRecoveryEntry.fromJson(item.cast<String, dynamic>());
        if (entry.path.isEmpty) continue;
        if (entry.text.length > maxBufferBytes) continue;
        _entries[entry.path] = entry;
      }
    }
    loaded = true;
  }

  /// Stores a dirty buffer. Callers pass only text that differs from disk;
  /// clearing is a separate, explicit action.
  Future<void> put(String path, String text, {DateTime? now}) async {
    if (path.isEmpty) return;
    if (text.length > maxBufferBytes) {
      // Too large to recover safely; keep the previous entry rather than
      // replacing it with a truncated buffer.
      return;
    }
    _entries[path] = EditorRecoveryEntry(
      path: path,
      text: text,
      updatedAt: (now ?? DateTime.now()).toUtc(),
    );
    _prune();
    await _write();
  }

  Future<void> remove(String path) async {
    if (_entries.remove(path) == null) return;
    await _write();
  }

  Future<void> clear() async {
    if (_entries.isEmpty) return;
    _entries.clear();
    await _write();
  }

  void _prune() {
    if (_entries.length <= maxBuffers) return;
    final oldest = entries.skip(maxBuffers).map((e) => e.path).toList();
    for (final path in oldest) {
      _entries.remove(path);
    }
  }

  Future<void> _write() async {
    await storage.writeJsonAtomic(fileName, {
      'buffers': entries.map((e) => e.toJson()).toList(),
    });
  }

  String encodeJson() => jsonEncode({
        'buffers': entries.map((e) => e.toJson()).toList(),
      });
}

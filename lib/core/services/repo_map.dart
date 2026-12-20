import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart' as crypto;

import 'workspace_fs.dart';

/// One symbol found in a workspace file.
class RepoSymbol {
  final String name;
  final String kind;
  final int line;

  const RepoSymbol({
    required this.name,
    required this.kind,
    required this.line,
  });

  Map<String, dynamic> toJson() => {'name': name, 'kind': kind, 'line': line};

  factory RepoSymbol.fromJson(Map<String, dynamic> json) => RepoSymbol(
    name: '${json['name'] ?? ''}',
    kind: '${json['kind'] ?? ''}',
    line: (json['line'] as num?)?.toInt() ?? 0,
  );
}

class RepoFile {
  final String hash;
  final List<RepoSymbol> symbols;

  const RepoFile({required this.hash, required this.symbols});

  Map<String, dynamic> toJson() => {
    'hash': hash,
    'symbols': symbols.map((s) => s.toJson()).toList(),
  };

  factory RepoFile.fromJson(Map<String, dynamic> json) => RepoFile(
    hash: '${json['hash'] ?? ''}',
    symbols: [
      for (final raw in (json['symbols'] as List? ?? const []))
        if (raw is Map) RepoSymbol.fromJson(raw.cast<String, dynamic>()),
    ],
  );
}

class RepoMapRefreshStats {
  final int files;
  final int symbols;
  final int parsedFiles;
  final int reusedFiles;
  final int removedFiles;

  const RepoMapRefreshStats({
    required this.files,
    required this.symbols,
    required this.parsedFiles,
    required this.reusedFiles,
    required this.removedFiles,
  });
}

class RepoMatch {
  final String path;
  final RepoSymbol symbol;
  final double score;

  const RepoMatch({
    required this.path,
    required this.symbol,
    required this.score,
  });
}

/// Map of top-level symbols across a workspace, with an incremental cache in
/// `<workspace>/.antigravity/repo_map.json`. Extraction is a small pure-Dart
/// symbol scanner (classes, functions, interfaces, types) for common
/// languages; it avoids a native tree-sitter runtime dependency.
class RepoMap {
  static const String cachePath = '.antigravity/repo_map.json';
  static const int maxFiles = 400;
  static const int maxBytes = 200 * 1024;
  static const Set<String> _skipDirs = {
    '.git',
    'build',
    '.dart_tool',
    'node_modules',
    '.antigravity',
    'dist',
    '.idea',
    'fixtures',
  };
  static const Map<String, String> _languageByExtension = {
    '.dart': 'dart',
    '.py': 'python',
    '.js': 'javascript',
    '.jsx': 'javascript',
    '.mjs': 'javascript',
    '.ts': 'typescript',
    '.tsx': 'typescript',
    '.go': 'go',
    '.rs': 'rust',
    '.java': 'java',
    '.kt': 'kotlin',
    '.kts': 'kotlin',
    '.cs': 'csharp',
    '.c': 'c',
    '.h': 'c',
    '.cpp': 'cpp',
    '.cc': 'cpp',
    '.hpp': 'cpp',
    '.rb': 'ruby',
    '.sh': 'shell',
    '.swift': 'swift',
  };

  final Map<String, RepoFile> files = {};
  bool _loaded = false;

  int get symbolCount =>
      files.values.fold<int>(0, (sum, f) => sum + f.symbols.length);

  bool get isEmpty => files.isEmpty;

  void clear() {
    files.clear();
    _loaded = true;
  }

  Map<String, dynamic> toJson() => {
    'files': {
      for (final entry in files.entries) entry.key: entry.value.toJson(),
    },
  };

  void loadJson(Map<String, dynamic>? json) {
    files.clear();
    final raw = json?['files'];
    if (raw is Map) {
      for (final entry in raw.entries) {
        if (entry.value is Map) {
          files[entry.key.toString()] = RepoFile.fromJson(
            (entry.value as Map).cast<String, dynamic>(),
          );
        }
      }
    }
    _loaded = true;
  }

  Future<void> load(WorkspaceFs fs) async {
    if (_loaded) return;
    final read = await fs.read(cachePath);
    if (read.text == null) {
      _loaded = true;
      return;
    }
    try {
      loadJson((jsonDecode(read.text!) as Map).cast<String, dynamic>());
    } catch (_) {
      clear();
    }
  }

  Future<void> save(WorkspaceFs fs) async {
    await fs.write(cachePath, jsonEncode(toJson()));
  }

  static String? _languageOf(String path) {
    final lower = path.replaceAll('\\', '/').toLowerCase();
    final dot = lower.lastIndexOf('.');
    if (dot < 0) return null;
    return _languageByExtension[lower.substring(dot)];
  }

  static bool _isIndexable(String path) {
    final parts = path.replaceAll('\\', '/').split('/');
    if (parts.any(_skipDirs.contains)) return false;
    final name = parts.last;
    if (name.startsWith('.')) return false;
    return _languageOf(path) != null;
  }

  static List<RepoSymbol> extractSymbols(String path, String text) {
    final language = _languageOf(path);
    if (language == null) return const [];
    final symbols = <RepoSymbol>[];
    final seen = <String>{};
    void add(String name, String kind, int line) {
      final clean = name.trim();
      if (clean.isEmpty || clean.length > 120) return;
      final key = '$kind:$clean:$line';
      if (seen.add(key)) {
        symbols.add(RepoSymbol(name: clean, kind: kind, line: line));
      }
    }

    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.length > 240) continue;
      final trimmed = line.trimLeft();
      final lineNo = i + 1;
      switch (language) {
        case 'dart':
          var m = RegExp(
            r'^(?:abstract\s+|base\s+|final\s+|sealed\s+|interface\s+)*(class|mixin|enum|extension|typedef)\s+([A-Za-z_][A-Za-z0-9_]*)',
          ).firstMatch(trimmed);
          if (m != null) {
            add(m.group(2)!, m.group(1)!, lineNo);
            continue;
          }
          m = RegExp(
            r'^(?:extern\s+|static\s+)?(?:[A-Za-z_][A-Za-z0-9_<>,? ]*\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*\([^;]*\)\s*(?:async\s*)?(?:=>|\{|$)',
          ).firstMatch(trimmed);
          if (m != null &&
              !const {
                'if',
                'for',
                'while',
                'switch',
                'catch',
                'return',
              }.contains(m.group(1)) &&
              !trimmed.startsWith('//')) {
            add(m.group(1)!, 'function', lineNo);
          }
          break;
        case 'python':
          var m = RegExp(
            r'^(class|def)\s+([A-Za-z_][A-Za-z0-9_]*)',
          ).firstMatch(trimmed);
          if (m != null) {
            add(
              m.group(2)!,
              m.group(1) == 'class' ? 'class' : 'function',
              lineNo,
            );
          }
          break;
        case 'javascript':
        case 'typescript':
          var m = RegExp(
            r'^(?:export\s+)?(?:default\s+)?(?:async\s+)?(class|function|interface|type|enum)\s+([A-Za-z_$][A-Za-z0-9_$]*)',
          ).firstMatch(trimmed);
          if (m != null) add(m.group(2)!, m.group(1)!, lineNo);
          m = RegExp(
            r'^(?:export\s+)?(?:const|let|var)\s+([A-Za-z_$][A-Za-z0-9_$]*)\s*=\s*(?:async\s*)?(?:\([^)]*\)\s*=>|function)',
          ).firstMatch(trimmed);
          if (m != null) add(m.group(1)!, 'function', lineNo);
          break;
        case 'go':
          var m = RegExp(
            r'^func\s+(?:\([^)]*\)\s*)?([A-Za-z_][A-Za-z0-9_]*)',
          ).firstMatch(trimmed);
          if (m != null) add(m.group(1)!, 'function', lineNo);
          m = RegExp(r'^type\s+([A-Za-z_][A-Za-z0-9_]*)').firstMatch(trimmed);
          if (m != null) add(m.group(1)!, 'type', lineNo);
          break;
        case 'rust':
          var m = RegExp(
            r'^(?:pub(?:\([^)]*\))?\s+)?(?:async\s+)?(fn|struct|enum|trait|type|mod)\s+([A-Za-z_][A-Za-z0-9_]*)',
          ).firstMatch(trimmed);
          if (m != null) {
            add(
              m.group(2)!,
              m.group(1) == 'fn' ? 'function' : m.group(1)!,
              lineNo,
            );
          }
          break;
        case 'java':
        case 'kotlin':
        case 'csharp':
          var m = RegExp(
            r'^(?:public|private|protected|internal|static|final|abstract|open|sealed|data|suspend|\s)*(class|interface|enum|record|object|fun|void|fun\s+interface)\s+([A-Za-z_][A-Za-z0-9_]*)',
          ).firstMatch(trimmed);
          if (m != null) {
            add(m.group(2)!, m.group(1)!.replaceAll(' ', '_'), lineNo);
          }
          break;
        case 'c':
        case 'cpp':
          var m = RegExp(
            r'^(?:class|struct|enum(?:\s+class)?|union)\s+([A-Za-z_][A-Za-z0-9_]*)',
          ).firstMatch(trimmed);
          if (m != null) add(m.group(1)!, 'type', lineNo);
          m = RegExp(
            r'^(?:[A-Za-z_][A-Za-z0-9_:<>*&\s]+)\s+([A-Za-z_][A-Za-z0-9_]*)\s*\([^;]*\)\s*\{$',
          ).firstMatch(trimmed);
          if (m != null) add(m.group(1)!, 'function', lineNo);
          break;
        case 'ruby':
          var m = RegExp(
            r'^(class|module|def)\s+([A-Za-z_][A-Za-z0-9_?!]*)',
          ).firstMatch(trimmed);
          if (m != null) {
            add(
              m.group(2)!,
              m.group(1) == 'def' ? 'function' : m.group(1)!,
              lineNo,
            );
          }
          break;
        case 'swift':
          var m = RegExp(
            r'^(?:public|private|internal|fileprivate|open|final|static|\s)*(class|struct|enum|protocol|func)\s+([A-Za-z_][A-Za-z0-9_]*)',
          ).firstMatch(trimmed);
          if (m != null) {
            add(
              m.group(2)!,
              m.group(1) == 'func' ? 'function' : m.group(1)!,
              lineNo,
            );
          }
          break;
        case 'shell':
          var m = RegExp(
            r'^(?:function\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*\(\)\s*\{?',
          ).firstMatch(trimmed);
          if (m != null) add(m.group(1)!, 'function', lineNo);
          break;
      }
    }
    return symbols;
  }

  Future<RepoMapRefreshStats> refresh({
    required WorkspaceFs fs,
    int maxFiles = 400,
  }) async {
    await load(fs);
    final all = await fs.files(maxDepth: 8, maxEntries: 1200, limit: 800);
    final candidates = all.where(_isIndexable).take(maxFiles).toList()..sort();
    final candidateSet = candidates.toSet();
    var removed = 0;
    for (final path in files.keys.toList()) {
      if (!candidateSet.contains(path)) {
        files.remove(path);
        removed++;
      }
    }
    var parsed = 0;
    var reused = 0;
    for (final path in candidates) {
      final read = await fs.read(path, maxBytes: maxBytes);
      final text = read.text;
      if (text == null || text.trim().isEmpty) {
        files.remove(path);
        continue;
      }
      final hash = crypto.sha256.convert(utf8.encode(text)).toString();
      final existing = files[path];
      if (existing != null && existing.hash == hash) {
        reused++;
        continue;
      }
      files[path] = RepoFile(hash: hash, symbols: extractSymbols(path, text));
      parsed++;
    }
    return RepoMapRefreshStats(
      files: files.length,
      symbols: symbolCount,
      parsedFiles: parsed,
      reusedFiles: reused,
      removedFiles: removed,
    );
  }

  static List<String> _tokens(String query) => query
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9_]+'))
      .where((token) => token.length > 1)
      .toList();

  /// Ranks symbols in this map for [query]. Symbol-name matches weigh more
  /// than path matches; ties prefer shorter names and earlier declaration.
  List<RepoMatch> rank(String query, {int limit = 20}) {
    final tokens = _tokens(query);
    if (tokens.isEmpty) return const [];
    final lower = query.toLowerCase();
    final matches = <RepoMatch>[];
    for (final entry in files.entries) {
      final pathLower = entry.key.toLowerCase();
      final pathHits = tokens.where(pathLower.contains).length;
      for (final symbol in entry.value.symbols) {
        final name = symbol.name.toLowerCase();
        var score = 0.0;
        if (name == lower) score += 20;
        if (name.startsWith(lower)) score += 8;
        if (name.contains(lower)) score += 5;
        for (final token in tokens) {
          if (name == token) {
            score += 6;
          } else if (name.startsWith(token)) {
            score += 3;
          } else if (name.contains(token)) {
            score += 2;
          }
        }
        if (pathHits > 0) score += pathHits * 1.5;
        if (score <= 0) continue;
        if (symbol.kind == 'class' ||
            symbol.kind == 'interface' ||
            symbol.kind == 'enum' ||
            symbol.kind == 'struct') {
          score += 0.25;
        }
        score -= math.min(symbol.name.length, 60) * 0.01;
        score -= math.min(symbol.line, 2000) * 0.001;
        matches.add(RepoMatch(path: entry.key, symbol: symbol, score: score));
      }
    }
    matches.sort((a, b) => b.score.compareTo(a.score));
    return matches.take(limit).toList();
  }

  /// Compact text for the system prompt: the highest-ranked declarations for
  /// the user's message, capped at [maxChars] and [maxFiles].
  String contextFor(String query, {int maxChars = 1800, int maxFiles = 20}) {
    final matches = rank(query, limit: 120);
    if (matches.isEmpty) return '';
    final byFile = <String, List<RepoMatch>>{};
    for (final match in matches) {
      byFile.putIfAbsent(match.path, () => []).add(match);
      if (byFile.length >= maxFiles) break;
    }
    final buffer = StringBuffer();
    for (final entry in byFile.entries) {
      final line = StringBuffer(entry.key);
      line.write(': ');
      line.write(
        entry.value
            .map((m) => '${m.symbol.kind} ${m.symbol.name}@${m.symbol.line}')
            .join(', '),
      );
      if (buffer.length + line.length + 1 > maxChars) break;
      buffer.writeln(line);
    }
    return buffer.toString().trimRight();
  }

  /// Overall map for an empty query / tool call without a query: files with
  /// the most symbols first.
  String overview({int maxChars = 4000, int maxFiles = 40}) {
    final entries = files.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.symbols.length.compareTo(
          a.value.symbols.length,
        );
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    final buffer = StringBuffer();
    for (final entry in entries.take(maxFiles)) {
      final names = entry.value.symbols
          .take(12)
          .map((s) => '${s.kind} ${s.name}@${s.line}')
          .join(', ');
      final line = names.isEmpty ? entry.key : '${entry.key}: $names';
      if (buffer.length + line.length + 1 > maxChars) break;
      buffer.writeln(line);
    }
    return buffer.toString().trimRight();
  }
}

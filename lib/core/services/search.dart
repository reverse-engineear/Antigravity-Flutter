import 'dart:convert';
import 'dart:io';

import 'workspace.dart';
import 'workspace_fs.dart';

/// One matched line in the workspace search results.
class SearchHit {
  final String path;
  final int line;
  final int column;
  final String preview;
  final int length;

  const SearchHit({
    required this.path,
    required this.line,
    required this.column,
    required this.preview,
    this.length = 0,
  });

  String get location => '$path:$line:$column';
}

class WorkspaceSearchResult {
  final List<SearchHit> hits;
  final int filesScanned;
  final int filesMatched;
  final bool truncated;
  final String? error;

  const WorkspaceSearchResult({
    this.hits = const [],
    this.filesScanned = 0,
    this.filesMatched = 0,
    this.truncated = false,
    this.error,
  });

  bool get isEmpty => hits.isEmpty;
}

/// Case-insensitive substring search across the workspace, mirroring the
/// editor's search view: skip directories, ignore binary and oversized files,
/// honour an `include` filter and stop after [maxResults] hits.
Future<WorkspaceSearchResult> searchWorkspace(
  String root,
  String query, {
  bool caseSensitive = false,
  bool regex = false,
  String include = '',
  int maxResults = 200,
  int maxFileBytes = 1024 * 1024,
  int maxFiles = 4000,
}) async {
  final needle = query.trim();
  if (root.trim().isEmpty) {
    return const WorkspaceSearchResult(error: 'No workspace configured.');
  }
  if (needle.isEmpty) return const WorkspaceSearchResult();

  RegExp pattern;
  try {
    pattern = RegExp(
      regex ? needle : RegExp.escape(needle),
      caseSensitive: caseSensitive,
    );
  } on FormatException catch (error) {
    return WorkspaceSearchResult(error: 'Invalid pattern: ${error.message}');
  }

  final includeMatchers = _parseInclude(include);
  final rootDir = Directory(root);
  if (!await rootDir.exists()) {
    return WorkspaceSearchResult(error: 'Workspace not found: $root');
  }

  final hits = <SearchHit>[];
  var scanned = 0;
  var matchedFiles = 0;
  var truncated = false;

  await for (final entity in rootDir.list(recursive: true, followLinks: false)) {
    if (hits.length >= maxResults || scanned >= maxFiles) {
      truncated = true;
      break;
    }
    if (entity is! File) continue;
    final relative = _relative(root, entity.path);
    if (relative.isEmpty) continue;
    if (_skipped(relative)) continue;
    if (includeMatchers.isNotEmpty &&
        !includeMatchers.any((m) => m.hasMatch(_basename(relative)))) {
      continue;
    }
    scanned++;
    String text;
    try {
      final size = await entity.length();
      if (size > maxFileBytes) continue;
      final bytes = await entity.readAsBytes();
      if (_looksBinary(bytes)) continue;
      text = utf8.decode(bytes, allowMalformed: true);
    } catch (_) {
      continue;
    }
    var fileMatched = false;
    final lines = const LineSplitter().convert(text);
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      for (final match in pattern.allMatches(line)) {
        fileMatched = true;
        hits.add(
          SearchHit(
            path: relative,
            line: i + 1,
            column: match.start + 1,
            preview: line.trimRight(),
            length: match.end - match.start,
          ),
        );
        if (hits.length >= maxResults) {
          truncated = true;
          break;
        }
      }
      if (truncated) break;
    }
    if (fileMatched) matchedFiles++;
  }

  return WorkspaceSearchResult(
    hits: hits,
    filesScanned: scanned,
    filesMatched: matchedFiles,
    truncated: truncated,
  );
}

/// Replaces every match in [paths], returning `(files changed, replacements)`.
/// Callers are expected to record checkpoints before using this.
Future<({int files, int replacements, String? error})> replaceInWorkspace(
  String root,
  String query,
  String replacement, {
  bool caseSensitive = false,
  bool regex = false,
  String include = '',
  List<String>? only,
  int maxFiles = 4000,
}) async {
  final needle = query.trim();
  if (root.trim().isEmpty) return (files: 0, replacements: 0, error: 'No workspace configured.');
  if (needle.isEmpty) return (files: 0, replacements: 0, error: null);
  RegExp pattern;
  try {
    pattern = RegExp(
      regex ? needle : RegExp.escape(needle),
      caseSensitive: caseSensitive,
    );
  } on FormatException catch (error) {
    return (files: 0, replacements: 0, error: 'Invalid pattern: ${error.message}');
  }

  final includeMatchers = _parseInclude(include);
  final rootDir = Directory(root);
  if (!await rootDir.exists()) {
    return (files: 0, replacements: 0, error: 'Workspace not found: $root');
  }
  final wanted = only?.map((p) => p.replaceAll('\\', '/')).toSet();

  var filesChanged = 0;
  var replacements = 0;
  var scanned = 0;
  await for (final entity in rootDir.list(recursive: true, followLinks: false)) {
    if (scanned >= maxFiles) break;
    if (entity is! File) continue;
    final relative = _relative(root, entity.path);
    if (relative.isEmpty || _skipped(relative)) continue;
    if (wanted != null && !wanted.contains(relative)) continue;
    if (includeMatchers.isNotEmpty &&
        !includeMatchers.any((m) => m.hasMatch(_basename(relative)))) {
      continue;
    }
    scanned++;
    String text;
    try {
      final size = await entity.length();
      if (size > 4 * 1024 * 1024) continue;
      final bytes = await entity.readAsBytes();
      if (_looksBinary(bytes)) continue;
      text = utf8.decode(bytes, allowMalformed: true);
    } catch (_) {
      continue;
    }
    final count = pattern.allMatches(text).length;
    if (count == 0) continue;
    await entity.writeAsString(text.replaceAll(pattern, replacement));
    filesChanged++;
    replacements += count;
  }
  return (files: filesChanged, replacements: replacements, error: null);
}

String _relative(String root, String path) {
  final normalizedRoot = root.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
  final normalized = path.replaceAll('\\', '/');
  if (!normalized.startsWith('$normalizedRoot/')) return '';
  return normalized.substring(normalizedRoot.length + 1);
}

bool _skipped(String relative) {
  for (final segment in relative.split('/')) {
    if (kWorkspaceSkipDirectories.contains(segment)) return true;
  }
  final name = _basename(relative);
  return name.endsWith('.lock') ||
      name == '.DS_Store' ||
      name.endsWith('.min.js') ||
      name.endsWith('.map');
}

bool _looksBinary(List<int> bytes) {
  final limit = bytes.length < 4096 ? bytes.length : 4096;
  for (var i = 0; i < limit; i++) {
    if (bytes[i] == 0) return true;
  }
  return false;
}

String _basename(String path) {
  final index = path.lastIndexOf('/');
  return index < 0 ? path : path.substring(index + 1);
}

/// `*.dart, *.ts` style filters matched against the file name.
List<RegExp> _parseInclude(String include) {
  final parts = include
      .split(',')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty);
  return [for (final part in parts) _globToRegExp(part)];
}

RegExp _globToRegExp(String glob) {
  final buffer = StringBuffer('^');
  for (final rune in glob.runes) {
    final character = String.fromCharCode(rune);
    if (character == '*') {
      buffer.write('.*');
    } else if (character == '?') {
      buffer.write('.');
    } else {
      buffer.write(RegExp.escape(character));
    }
  }
  buffer.write(r'$');
  return RegExp(buffer.toString(), caseSensitive: false);
}

/// Workspace search backed by a [WorkspaceFs], used when the checkout lives on
/// a remote host. Runs the server's `grep`, so include globs and binary
/// heuristics are the remote toolchain's rather than the local ones.
Future<WorkspaceSearchResult> searchWorkspaceFs(
  WorkspaceFs fs,
  String query, {
  bool caseSensitive = false,
  bool regex = false,
  int maxResults = 200,
}) async {
  final needle = query.trim();
  if (needle.isEmpty) return const WorkspaceSearchResult();
  final pattern = regex ? needle : RegExp.escape(needle);
  final raw = await fs.grep(
    pattern,
    '.',
    limit: maxResults,
    caseSensitive: caseSensitive,
  );
  final hits = <SearchHit>[];
  final files = <String>{};
  for (final line in raw.split('\n')) {
    final first = line.indexOf(':');
    if (first <= 0) continue;
    final second = line.indexOf(':', first + 1);
    if (second < 0) continue;
    final path = line.substring(0, first);
    final lineNumber = int.tryParse(line.substring(first + 1, second));
    if (lineNumber == null) continue;
    final text = line.substring(second + 1).replaceFirst(RegExp(r'^ '), '');
    files.add(path);
    final column = text.indexOf(needle);
    hits.add(
      SearchHit(
        path: path,
        line: lineNumber,
        column: column < 0 ? 1 : column + 1,
        preview: text,
        length: regex ? 0 : needle.length,
      ),
    );
    if (hits.length >= maxResults) break;
  }
  return WorkspaceSearchResult(
    hits: hits,
    filesScanned: files.length,
    filesMatched: files.length,
    truncated: hits.length >= maxResults,
  );
}

/// Replace-all over a remote workspace. Only files that matched are touched.
Future<({int files, int replacements, String? error})> replaceInWorkspaceFs(
  WorkspaceFs fs,
  String query,
  String replacement, {
  bool caseSensitive = false,
  bool regex = false,
  List<String>? only,
  int maxFiles = 400,
}) async {
  if (query.isEmpty) return (files: 0, replacements: 0, error: null);
  final RegExp pattern;
  try {
    pattern = RegExp(
      regex ? query : RegExp.escape(query),
      caseSensitive: caseSensitive,
    );
  } catch (error) {
    return (files: 0, replacements: 0, error: 'Invalid pattern: $error');
  }
  final paths = only ?? await fs.files(limit: maxFiles);
  var files = 0;
  var replacements = 0;
  for (final path in paths.take(maxFiles)) {
    final read = await fs.read(path);
    final text = read.text;
    if (text == null) continue;
    final matches = pattern.allMatches(text).length;
    if (matches == 0) continue;
    final updated = text.replaceAll(pattern, replacement);
    final error = await fs.write(path, updated);
    if (error != null) {
      return (files: files, replacements: replacements, error: error);
    }
    files++;
    replacements += matches;
  }
  return (files: files, replacements: replacements, error: null);
}

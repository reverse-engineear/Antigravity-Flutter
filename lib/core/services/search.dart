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

  /// For multi-root searches: which root produced the hit and the path inside
  /// that root. Empty for legacy single-root hits.
  final String rootId;
  final String rootName;
  final String relativePath;

  const SearchHit({
    required this.path,
    required this.line,
    required this.column,
    required this.preview,
    this.length = 0,
    this.rootId = '',
    this.rootName = '',
    this.relativePath = '',
  });

  String get location => '$path:$line:$column';

  /// Path relative to the root that produced this hit.
  String get relative => relativePath.isEmpty ? path : relativePath;

  SearchHit inRoot({required String id, required String name}) => SearchHit(
    path: path,
    line: line,
    column: column,
    preview: preview,
    length: length,
    rootId: id,
    rootName: name,
    relativePath: relative,
  );
}

/// A root included in a multi-root workspace search.
class SearchRoot {
  final String id;
  final String name;
  final String path;

  const SearchRoot({required this.id, required this.name, required this.path});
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

/// One line that a replace would change.
class ReplacePreviewEntry {
  final String path;
  final int line;
  final String before;
  final String after;

  const ReplacePreviewEntry({
    required this.path,
    required this.line,
    required this.before,
    required this.after,
  });
}

/// What a replace would do, without writing anything.
class ReplacePreview {
  final List<ReplacePreviewEntry> entries;
  final int files;
  final int replacements;
  final bool truncated;
  final String? error;

  const ReplacePreview({
    this.entries = const [],
    this.files = 0,
    this.replacements = 0,
    this.truncated = false,
    this.error,
  });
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
  List<String> ignore = const [],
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
  // Iterative bounded walk with synchronous per-directory listings and file
  // reads: opening a 100k-file tree must stop at maxFiles/maxResults instead
  // of scheduling thousands of tiny async operations (PERF-03).
  final stack = <Directory>[rootDir];
  while (stack.isNotEmpty && !truncated) {
    final dir = stack.removeLast();
    List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } catch (_) {
      continue;
    }
    for (final entity in entries) {
      if (hits.length >= maxResults || scanned >= maxFiles) {
        truncated = true;
        break;
      }
      final relative = _relative(root, entity.path);
      if (relative.isEmpty) continue;
      if (_skipped(relative, ignore)) continue;
      if (entity is Directory) {
        stack.add(entity);
        continue;
      }
      if (entity is! File) continue;
      if (includeMatchers.isNotEmpty &&
          !includeMatchers.any((m) => m.hasMatch(_basename(relative)))) {
        continue;
      }
      scanned++;
      String text;
      try {
        final size = entity.lengthSync();
        if (size > maxFileBytes) continue;
        final bytes = entity.readAsBytesSync();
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
  }

  return WorkspaceSearchResult(
    hits: hits,
    filesScanned: scanned,
    filesMatched: matchedFiles,
    truncated: truncated,
  );
}

/// Searches one root or several roots of a multi-root workspace. [scopeId]
/// selects a root id (empty or `all` searches every root). Results are
/// qualified with the root name when [qualify] is true or when more than one
/// root is searched, and each hit keeps its root id plus root-relative path.
Future<WorkspaceSearchResult> searchWorkspaceRoots(
  List<SearchRoot> roots,
  String query, {
  String scopeId = '',
  bool qualify = false,
  bool caseSensitive = false,
  bool regex = false,
  String include = '',
  List<String> ignore = const [],
  int maxResults = 200,
}) async {
  if (roots.isEmpty) {
    return const WorkspaceSearchResult(error: 'No workspace roots configured.');
  }
  final scope = scopeId.trim();
  final selected = (scope.isEmpty || scope == 'all')
      ? roots
      : roots.where((root) => root.id == scope).toList();
  if (selected.isEmpty) {
    return WorkspaceSearchResult(error: 'Workspace root not found: $scopeId');
  }
  final multiple = selected.length > 1;
  final combine = qualify || multiple;
  final hits = <SearchHit>[];
  var scanned = 0;
  var matchedFiles = 0;
  var truncated = false;
  String? error;
  for (final root in selected) {
    final remaining = maxResults - hits.length;
    if (remaining <= 0) {
      truncated = true;
      break;
    }
    final result = await searchWorkspace(
      root.path,
      query,
      caseSensitive: caseSensitive,
      regex: regex,
      include: include,
      ignore: ignore,
      maxResults: remaining,
    );
    if (result.error != null) {
      error ??= result.error;
      continue;
    }
    scanned += result.filesScanned;
    matchedFiles += result.filesMatched;
    if (result.truncated) truncated = true;
    for (final hit in result.hits) {
      final label = root.name.trim().isEmpty ? root.id : root.name.trim();
      hits.add(
        SearchHit(
          path: combine && label.isNotEmpty ? '$label/${hit.path}' : hit.path,
          line: hit.line,
          column: hit.column,
          preview: hit.preview,
          length: hit.length,
          rootId: root.id,
          rootName: label,
          relativePath: hit.relative,
        ),
      );
    }
  }
  if (hits.isEmpty && error != null) {
    return WorkspaceSearchResult(
      filesScanned: scanned,
      filesMatched: matchedFiles,
      error: error,
    );
  }
  return WorkspaceSearchResult(
    hits: hits,
    filesScanned: scanned,
    filesMatched: matchedFiles,
    truncated: truncated,
    error: hits.isEmpty ? error : null,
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
  List<String> ignore = const [],
  List<String>? only,
  int maxFiles = 4000,
}) async {
  final needle = query.trim();
  if (root.trim().isEmpty) {
    return (files: 0, replacements: 0, error: 'No workspace configured.');
  }
  if (needle.isEmpty) return (files: 0, replacements: 0, error: null);
  RegExp pattern;
  try {
    pattern = RegExp(
      regex ? needle : RegExp.escape(needle),
      caseSensitive: caseSensitive,
    );
  } on FormatException catch (error) {
    return (
      files: 0,
      replacements: 0,
      error: 'Invalid pattern: ${error.message}',
    );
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
  await for (final entity in rootDir.list(
    recursive: true,
    followLinks: false,
  )) {
    if (scanned >= maxFiles) break;
    if (entity is! File) continue;
    final relative = _relative(root, entity.path);
    if (relative.isEmpty || _skipped(relative, ignore)) continue;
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

/// Computes the exact lines a replace would change, without touching disk.
///
/// [hits] narrows the preview to selected occurrences (path:line:column);
/// otherwise every match in [only] (or the whole workspace) is previewed.
Future<ReplacePreview> previewReplaceInWorkspace(
  String root,
  String query,
  String replacement, {
  bool caseSensitive = false,
  bool regex = false,
  String include = '',
  List<String> ignore = const [],
  List<String>? only,
  List<SearchHit>? hits,
  int maxEntries = 20,
  int maxFiles = 4000,
}) async {
  final needle = query.trim();
  if (root.trim().isEmpty) {
    return const ReplacePreview(error: 'No workspace configured.');
  }
  if (needle.isEmpty) return const ReplacePreview();
  final RegExp pattern;
  try {
    pattern = RegExp(
      regex ? needle : RegExp.escape(needle),
      caseSensitive: caseSensitive,
    );
  } on FormatException catch (error) {
    return ReplacePreview(error: 'Invalid pattern: ${error.message}');
  }
  final wanted = <String>{};
  final selected = <String>{};
  if (hits != null) {
    for (final hit in hits) {
      wanted.add(hit.path);
      selected.add('${hit.path}:${hit.line}:${hit.column}');
    }
  } else if (only != null) {
    wanted.addAll(only.map((path) => path.replaceAll('\\', '/')));
  }
  if (hits != null && wanted.isEmpty) return const ReplacePreview();

  final includeMatchers = _parseInclude(include);
  final entries = <ReplacePreviewEntry>[];
  var files = 0;
  var replacements = 0;
  var scanned = 0;

  Future<void> inspect(String relative, String text) async {
    final lines = text.split('\n');
    var fileReplacements = 0;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final matches = pattern.allMatches(line).toList();
      if (matches.isEmpty) continue;
      final apply = <RegExpMatch>[
        for (final match in matches)
          if (hits == null ||
              selected.contains('$relative:${i + 1}:${match.start + 1}'))
            match,
      ];
      if (apply.isEmpty) continue;
      fileReplacements += apply.length;
      if (entries.length < maxEntries) {
        var after = line;
        for (final match in apply.reversed) {
          after = after.replaceRange(
            match.start,
            match.end,
            regex ? _expand(match, replacement) : replacement,
          );
        }
        entries.add(
          ReplacePreviewEntry(
            path: relative,
            line: i + 1,
            before: line,
            after: after,
          ),
        );
      }
    }
    if (fileReplacements > 0) {
      files++;
      replacements += fileReplacements;
    }
  }

  if (wanted.isNotEmpty) {
    for (final relative in wanted) {
      if (!_safeRelative(relative)) continue;
      if (_skipped(relative, ignore)) continue;
      if (includeMatchers.isNotEmpty &&
          !includeMatchers.any((m) => m.hasMatch(_basename(relative)))) {
        continue;
      }
      try {
        final file = File('$root/$relative');
        if (!await file.exists()) continue;
        if (await file.length() > 4 * 1024 * 1024) continue;
        final bytes = await file.readAsBytes();
        if (_looksBinary(bytes)) continue;
        await inspect(relative, utf8.decode(bytes, allowMalformed: true));
      } catch (_) {
        continue;
      }
    }
  } else {
    final rootDir = Directory(root);
    if (!await rootDir.exists()) {
      return ReplacePreview(error: 'Workspace not found: $root');
    }
    await for (final entity in rootDir.list(
      recursive: true,
      followLinks: false,
    )) {
      if (scanned >= maxFiles) break;
      if (entity is! File) continue;
      final relative = _relative(root, entity.path);
      if (relative.isEmpty || _skipped(relative, ignore)) continue;
      if (includeMatchers.isNotEmpty &&
          !includeMatchers.any((m) => m.hasMatch(_basename(relative)))) {
        continue;
      }
      scanned++;
      try {
        final size = await entity.length();
        if (size > 4 * 1024 * 1024) continue;
        final bytes = await entity.readAsBytes();
        if (_looksBinary(bytes)) continue;
        await inspect(relative, utf8.decode(bytes, allowMalformed: true));
      } catch (_) {
        continue;
      }
    }
  }
  return ReplacePreview(
    entries: entries,
    files: files,
    replacements: replacements,
    truncated: replacements > entries.length,
  );
}

/// Replaces only the exact occurrences in [hits]. Stale hits (the file changed
/// after the search) are skipped instead of replacing the wrong text.
Future<({int files, int replacements, String? error})> replaceSelectedHits(
  String root,
  String query,
  String replacement,
  List<SearchHit> hits, {
  bool caseSensitive = false,
  bool regex = false,
}) async {
  final needle = query.trim();
  if (root.trim().isEmpty || needle.isEmpty) {
    return (files: 0, replacements: 0, error: null);
  }
  final RegExp pattern;
  try {
    pattern = RegExp(
      regex ? needle : RegExp.escape(needle),
      caseSensitive: caseSensitive,
    );
  } on FormatException catch (error) {
    return (files: 0, replacements: 0, error: 'Invalid pattern: $error');
  }
  final byPath = <String, Map<int, Set<int>>>{};
  for (final hit in hits) {
    byPath
        .putIfAbsent(hit.path, () => {})
        .putIfAbsent(hit.line, () => {})
        .add(hit.column);
  }
  var files = 0;
  var replacements = 0;
  for (final entry in byPath.entries) {
    final relative = entry.key.replaceAll('\\', '/');
    if (!_safeRelative(relative)) continue;
    final file = File('$root/$relative');
    if (!await file.exists()) continue;
    final bytes = await file.readAsBytes();
    if (_looksBinary(bytes)) continue;
    final text = utf8.decode(bytes, allowMalformed: true);
    final lines = text.split('\n');
    var changed = false;
    for (final lineEntry in entry.value.entries) {
      final index = lineEntry.key - 1;
      if (index < 0 || index >= lines.length) continue;
      final line = lines[index];
      final matches = pattern.allMatches(line).toList();
      final apply = <RegExpMatch>[
        for (final match in matches)
          if (lineEntry.value.contains(match.start + 1)) match,
      ];
      if (apply.isEmpty) continue;
      var updated = line;
      for (final match in apply.reversed) {
        updated = updated.replaceRange(
          match.start,
          match.end,
          regex ? _expand(match, replacement) : replacement,
        );
      }
      lines[index] = updated;
      changed = true;
      replacements += apply.length;
    }
    if (!changed) continue;
    await file.writeAsString(lines.join('\n'));
    files++;
  }
  return (files: files, replacements: replacements, error: null);
}

/// `$1` / `${name}` expansion for regex replacements. Dart's [RegExpMatch]
/// exposes groups but not a replaceExpanded helper, so do it explicitly.
String _expand(RegExpMatch match, String replacement) {
  return replacement.replaceAllMapped(
    RegExp(r'\$(?:\{([A-Za-z0-9_]+)\}|([0-9]+))'),
    (token) {
      final name = token.group(1);
      final index = name == null ? int.tryParse(token.group(2) ?? '') : null;
      final value = name != null ? match.namedGroup(name) : match.group(index!);
      return value ?? '';
    },
  );
}

String _relative(String root, String path) {
  final normalizedRoot = root
      .replaceAll('\\', '/')
      .replaceAll(RegExp(r'/+$'), '');
  final normalized = path.replaceAll('\\', '/');
  if (!normalized.startsWith('$normalizedRoot/')) return '';
  return normalized.substring(normalizedRoot.length + 1);
}

bool _skipped(String relative, [List<String> ignore = const []]) {
  final segments = relative.split('/');
  for (final segment in segments) {
    if (kWorkspaceSkipDirectories.contains(segment)) return true;
  }
  for (final rule in ignore) {
    final trimmed = rule.trim().replaceAll('\\', '/');
    if (trimmed.isEmpty) continue;
    // A bare name prunes that directory or file anywhere in the tree; a glob
    // matches the relative path or the file name.
    if (!trimmed.contains('*') &&
        !trimmed.contains('?') &&
        !trimmed.contains('/')) {
      if (segments.contains(trimmed)) return true;
      continue;
    }
    final pattern = _globToRegExp(trimmed);
    if (pattern.hasMatch(relative) || pattern.hasMatch(_basename(relative))) {
      return true;
    }
  }
  final name = _basename(relative);
  return name.endsWith('.lock') ||
      name == '.DS_Store' ||
      name.endsWith('.min.js') ||
      name.endsWith('.map');
}

bool _safeRelative(String relative) {
  final normalized = relative.replaceAll('\\', '/');
  if (normalized.isEmpty || normalized.startsWith('/')) return false;
  return !normalized.split('/').contains('..');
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

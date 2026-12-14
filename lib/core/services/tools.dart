import 'dart:async';
import 'dart:convert';
import 'dart:io';

class ToolResult {
  final String output;
  final int? exitCode;
  final String? diff;
  final bool failed;

  ToolResult(this.output, {this.exitCode, this.diff, this.failed = false});
}

/// Pre-image of a file recorded before a mutating tool touches it, used to
/// build conversation checkpoints.
class ChangeRecord {
  final String path;
  final bool existed;
  final String? content;
  final bool complete;

  const ChangeRecord({
    required this.path,
    required this.existed,
    this.content,
    this.complete = true,
  });
}

class ChangeJournal {
  final int maxFileBytes;
  final Map<String, ChangeRecord> records = {};

  ChangeJournal({this.maxFileBytes = 512 * 1024});

  Future<void> capture(String path) async {
    final file = File(path);
    final normalized = file.absolute.path;
    if (records.containsKey(normalized)) return;
    try {
      if (!await file.exists()) {
        records[normalized] = ChangeRecord(
          path: normalized,
          existed: false,
        );
        return;
      }
      final stat = await file.stat();
      if (stat.size > maxFileBytes) {
        records[normalized] = ChangeRecord(
          path: normalized,
          existed: true,
          complete: false,
        );
        return;
      }
      records[normalized] = ChangeRecord(
        path: normalized,
        existed: true,
        content: await file.readAsString(),
      );
    } catch (_) {
      records[normalized] = ChangeRecord(
        path: normalized,
        existed: true,
        complete: false,
      );
    }
  }
}

class ToolRunner {
  final String workspace;
  ChangeJournal? journal;

  ToolRunner(this.workspace, {this.journal});

  Future<ToolResult> run(String name, Map<String, dynamic> args) async {
    try {
      // Awaited so a throw inside a tool becomes a failed ToolResult rather
      // than escaping into the agent loop.
      switch (name) {
        case 'run_command':
          return await _runCommand(args);
        case 'read_file':
        case 'view_file':
          return await _readFile(args);
        case 'code_action':
          return await _codeAction(args);
        case 'write_file':
          return await _writeFile(args);
        case 'edit_file':
          return await _editFile(args);
        case 'list_dir':
          return await _listDir(args);
        case 'grep':
          return await _grep(args);
        case 'find':
          return await _find(args);
        case 'sed':
          return await _sed(args);
        case 'web_fetch':
          return await _webFetch(args);
        default:
          return ToolResult('Unknown tool "$name".', failed: true);
      }
    } catch (e) {
      return ToolResult('Tool "$name" failed: $e', failed: true);
    }
  }

  String _root() => workspace.isEmpty ? Directory.current.path : workspace;

  String _resolve(String? raw) {
    final path = (raw == null || raw.trim().isEmpty) ? '.' : raw.trim();
    final cleanPath = path.replaceAll('\\', '/');
    final isAbs = cleanPath.startsWith('/') ||
        RegExp(r'^[a-zA-Z]:').hasMatch(cleanPath);
    final absolute = isAbs
        ? _normalize(cleanPath)
        : _normalize('${_root()}/$cleanPath');
    final root = _normalize(_root());
    if (absolute == root || absolute.startsWith('$root/')) return absolute;
    throw StateError('Path escapes the workspace: $path');
  }

  static String _normalize(String path) {
    final clean = path.replaceAll('\\', '/');
    final isUnixAbs = clean.startsWith('/');
    final parts = <String>[];
    for (final segment in clean.split('/')) {
      if (segment.isEmpty || segment == '.') continue;
      if (segment == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else {
        parts.add(segment);
      }
    }
    final joined = parts.join('/');
    return isUnixAbs ? '/$joined' : joined;
  }

  String _clip(String text, [int limit = 30000]) =>
      text.length <= limit ? text : '${text.substring(0, limit)}\n… truncated';

  Future<ToolResult> _runCommand(Map<String, dynamic> args) async {
    final command = args['CommandLine']?.toString() ?? '';
    if (command.trim().isEmpty) {
      return ToolResult('No command provided.', failed: true);
    }
    final cwd =
        args['Cwd'] == null ? _root() : _resolve(args['Cwd']?.toString());
    final timeoutMs = (args['WaitMsBeforeAsync'] as num?)?.toInt() ?? 30000;
    final timeout = Duration(
      milliseconds: timeoutMs.clamp(1000, 600000).toInt(),
    );
    try {
      final executable = Platform.isWindows ? 'cmd.exe' : '/bin/sh';
      final arguments = Platform.isWindows ? ['/c', command] : ['-c', command];
      final result = await Process.run(
        executable,
        arguments,
        workingDirectory: cwd,
        runInShell: false,
      ).timeout(timeout);
      final buffer = StringBuffer();
      if ((result.stdout as String).isNotEmpty) buffer.write(result.stdout);
      if ((result.stderr as String).isNotEmpty) {
        buffer.write(result.stderr);
      }
      final output = buffer.isEmpty ? '(no output)' : _clip(buffer.toString());
      return ToolResult(output, exitCode: result.exitCode);
    } on TimeoutException {
      return ToolResult(
        'Command timed out after ${timeout.inSeconds}s.',
        failed: true,
      );
    }
  }

  Future<ToolResult> _readFile(Map<String, dynamic> args) async {
    final path = _resolve(args['path']?.toString());
    final file = File(path);
    if (!await file.exists()) {
      return ToolResult('File not found: ${args['path']}', failed: true);
    }
    var lines = await file.readAsLines();
    final start =
        ((args['start_line'] as num?)?.toInt() ?? 1).clamp(1, 1 << 30).toInt();
    final end = ((args['end_line'] as num?)?.toInt() ?? lines.length)
        .clamp(start, 1 << 30)
        .toInt();
    lines = lines.sublist(
      (start - 1).clamp(0, lines.length).toInt(),
      end.clamp(0, lines.length).toInt(),
    );
    final numbered = <String>[];
    for (var i = 0; i < lines.length; i++) {
      numbered.add('${start + i}: ${lines[i]}');
    }
    return ToolResult(_clip(numbered.join('\n')));
  }

  Future<ToolResult> _writeFile(Map<String, dynamic> args) async {
    final path = _resolve(args['path']?.toString());
    final content = args['content']?.toString() ?? '';
    final file = File(path);
    await journal?.capture(path);
    final existing = await file.exists() ? await file.readAsString() : '';
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
    final diff = existing.isEmpty
        ? _diff('', content, args['path']?.toString() ?? path)
        : _diff(existing, content, args['path']?.toString() ?? path);
    return ToolResult(
      'Wrote ${content.length} bytes to ${args['path']}.',
      diff: diff,
    );
  }

  Future<ToolResult> _editFile(Map<String, dynamic> args) async {
    final path = _resolve(args['path']?.toString());
    final file = File(path);
    if (!await file.exists()) {
      return ToolResult('File not found: ${args['path']}', failed: true);
    }
    final existing = await file.readAsString();
    final oldText = args['old_text']?.toString() ?? '';
    final newText = args['new_text']?.toString() ?? '';
    if (oldText.isEmpty || !existing.contains(oldText)) {
      return ToolResult(
        'old_text was not found in ${args['path']}.',
        failed: true,
      );
    }
    await journal?.capture(path);
    final updated = existing.replaceFirst(oldText, newText);
    await file.writeAsString(updated);
    return ToolResult(
      'Edited ${args['path']}.',
      diff: _diff(oldText, newText, args['path']?.toString() ?? path),
    );
  }

  Future<ToolResult> _listDir(Map<String, dynamic> args) async {
    final path = _resolve(args['path']?.toString());
    final dir = Directory(path);
    if (!await dir.exists()) {
      return ToolResult('Directory not found: ${args['path']}', failed: true);
    }
    final entries = await dir.list(followLinks: false).toList();
    entries.sort((a, b) {
      final aDir = a is Directory;
      final bDir = b is Directory;
      if (aDir != bDir) return aDir ? -1 : 1;
      return a.path.compareTo(b.path);
    });
    final buffer = StringBuffer();
    for (final entry in entries.take(400)) {
      final name = entry.path.split('/').last;
      if (name == '.git' || name == 'node_modules') continue;
      buffer.writeln(entry is Directory ? '$name/' : name);
    }
    return ToolResult(
      buffer.isEmpty ? '(empty directory)' : _clip(buffer.toString()),
    );
  }

  Future<ToolResult> _grep(Map<String, dynamic> args) async {
    final pattern = args['pattern']?.toString() ?? '';
    if (pattern.isEmpty) {
      return ToolResult('No pattern provided.', failed: true);
    }
    RegExp regex;
    try {
      regex = RegExp(pattern, caseSensitive: false);
    } catch (e) {
      return ToolResult('Invalid regular expression: $e', failed: true);
    }
    final root = Directory(_resolve(args['path']?.toString()));
    if (!await root.exists()) {
      return ToolResult('Path not found: ${args['path']}', failed: true);
    }
    final matches = <String>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (matches.length >= 60) break;
      if (entity is! File) continue;
      final path = entity.path;
      if (path.contains('/.git/') ||
          path.contains('/node_modules/') ||
          path.endsWith('.lock') ||
          path.endsWith('.png') ||
          path.endsWith('.jpg')) {
        continue;
      }
      final stat = await entity.stat();
      if (stat.size > 512 * 1024) continue;
      List<String> lines;
      try {
        lines = await entity.readAsLines();
      } catch (_) {
        continue;
      }
      for (var i = 0; i < lines.length; i++) {
        if (regex.hasMatch(lines[i])) {
          matches.add(
            '${path.replaceFirst(_root(), '.')}:${i + 1}: ${lines[i].trim()}',
          );
          if (matches.length >= 60) break;
        }
      }
    }
    return ToolResult(
      matches.isEmpty ? 'No matches.' : _clip(matches.join('\n')),
    );
  }

  /// Applies a mechanical code action with the language's own formatter, so the
  /// result is exactly what a developer would get from the toolchain.
  Future<ToolResult> _codeAction(Map<String, dynamic> args) async {
    final path = _resolve(args['path']?.toString());
    final action = args['action']?.toString().trim() ?? 'format';
    final file = File(path);
    if (!await file.exists()) {
      return ToolResult('File not found: ${args['path']}', failed: true);
    }
    final before = await file.readAsString();

    if (action == 'organize_imports') {
      if (!path.endsWith('.dart')) {
        return ToolResult(
          'organize_imports currently supports Dart files only.',
          failed: true,
        );
      }
      final after = organizeDartImports(before);
      if (after == before) return ToolResult('Imports are already organized.');
      await journal?.capture(path);
      await file.writeAsString(after);
      return ToolResult(
        'Organized imports in ${args['path']}.',
        diff: _diff(before, after, args['path']?.toString() ?? path),
      );
    }

    final command = _formatterFor(path);
    if (command == null) {
      return ToolResult(
        'No formatter known for ${args['path']}. Supported: .dart, .js, .ts, '
        '.jsx, .tsx, .json, .css, .md, .go, .rs, .py.',
        failed: true,
      );
    }
    await journal?.capture(path);
    final result = await Process.run(
      command.$1,
      [...command.$2, path],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    ).timeout(const Duration(seconds: 60), onTimeout: () {
      return ProcessResult(0, 124, '', 'Formatter timed out.');
    });
    final output = '${result.stdout}${result.stderr}'.trim();
    if (result.exitCode != 0) {
      return ToolResult(
        'Formatter failed (${command.$1} exit ${result.exitCode}): '
        '${output.isEmpty ? 'no output' : output}',
        failed: true,
        exitCode: result.exitCode,
      );
    }
    final after = await file.readAsString();
    if (after == before) {
      return ToolResult('${args['path']} is already formatted.');
    }
    return ToolResult(
      'Formatted ${args['path']} with ${command.$1}.',
      diff: _diff(before, after, args['path']?.toString() ?? path),
    );
  }

  (String, List<String>)? _formatterFor(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.dart')) return ('dart', ['format']);
    if (lower.endsWith('.go')) return ('gofmt', ['-w']);
    if (lower.endsWith('.rs')) return ('rustfmt', []);
    if (lower.endsWith('.py')) return ('black', ['--quiet']);
    if (lower.endsWith('.js') ||
        lower.endsWith('.ts') ||
        lower.endsWith('.jsx') ||
        lower.endsWith('.tsx') ||
        lower.endsWith('.json') ||
        lower.endsWith('.css') ||
        lower.endsWith('.md')) {
      return ('prettier', ['--write']);
    }
    return null;
  }

  Future<ToolResult> _webFetch(Map<String, dynamic> args) async {
    final raw = args['url']?.toString() ?? '';
    final uri = Uri.tryParse(raw);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return ToolResult('Invalid URL: $raw', failed: true);
    }
    final client = HttpClient();
    try {
      final request = await client.getUrl(uri);
      request.headers.set('user-agent', 'antigravity-flutter/0.1');
      final response = await request.close().timeout(
            const Duration(seconds: 30),
          );
      final body = await response.transform(utf8.decoder).join();
      final text = _htmlToText(body);
      return ToolResult(_clip(text, 20000));
    } finally {
      client.close(force: true);
    }
  }

  /// Filename search. Accepts a glob in `pattern` (`*.dart`, `test_*.py`) and
  /// optionally `path` to scope the walk.
  Future<ToolResult> _find(Map<String, dynamic> args) async {
    final pattern = args['pattern']?.toString().trim() ?? '';
    if (pattern.isEmpty) {
      return ToolResult('No filename pattern provided.', failed: true);
    }
    final glob = RegExp(
      '^${RegExp.escape(pattern).replaceAll(r'\*', '.*').replaceAll(r'\?', '.')}\$',
      caseSensitive: false,
    );
    final root = Directory(_resolve(args['path']?.toString()));
    if (!await root.exists()) {
      return ToolResult('Path not found: ${args['path']}', failed: true);
    }
    final matches = <String>[];
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (matches.length >= 200) break;
      if (entity is! File) continue;
      final path = entity.path;
      if (path.contains('/.git/') || path.contains('/node_modules/')) continue;
      final name = path.split(Platform.pathSeparator).last;
      if (!glob.hasMatch(name)) continue;
      matches.add(path.replaceFirst(_root(), '.'));
    }
    matches.sort();
    return ToolResult(
      matches.isEmpty ? 'No files matched "$pattern".' : matches.join('\n'),
    );
  }

  /// Line- or pattern-based edit used for surgical changes that do not need a
  /// whole-file rewrite. Exactly one of `pattern` (regex replace) or the line
  /// range form (`start_line`/`end_line` + `replacement`) is applied.
  Future<ToolResult> _sed(Map<String, dynamic> args) async {
    final path = args['path']?.toString() ?? args['file']?.toString() ?? '';
    if (path.trim().isEmpty) {
      return ToolResult('No path provided.', failed: true);
    }
    final file = File(_resolve(path));
    if (!await file.exists()) {
      return ToolResult('File not found: $path', failed: true);
    }
    final before = await file.readAsString();
    final pattern = args['pattern']?.toString() ?? '';
    final replacement = args['replacement']?.toString() ??
        args['new_text']?.toString() ??
        '';
    String after;
    if (pattern.isNotEmpty) {
      RegExp regex;
      try {
        regex = RegExp(pattern, multiLine: true);
      } catch (e) {
        return ToolResult('Invalid regular expression: $e', failed: true);
      }
      if (!regex.hasMatch(before)) {
        return ToolResult('Pattern did not match.', failed: true);
      }
      after = before.replaceAll(regex, replacement);
    } else {
      final start = (args['start_line'] as num?)?.toInt();
      final end = (args['end_line'] as num?)?.toInt();
      if (start == null) {
        return ToolResult(
          'Provide either a pattern or start_line/end_line.',
          failed: true,
        );
      }
      final lines = before.split('\n');
      final from = (start - 1).clamp(0, lines.length);
      final to = ((end ?? start) - 1).clamp(from, lines.length - 1);
      final inserted = replacement.isEmpty ? <String>[] : replacement.split('\n');
      final rewritten = [
        ...lines.sublist(0, from),
        ...inserted,
        ...lines.sublist(to + 1),
      ];
      after = rewritten.join('\n');
    }
    if (after == before) return ToolResult('No change was needed.');
    await file.writeAsString(after);
    return ToolResult(
      'Edited ${file.path.replaceFirst(_root(), '.')}',
      diff: _diff(before, after, path),
    );
  }

  String _htmlToText(String html) {
    var text = html
        .replaceAll(
        RegExp(r'<script.*?</script>', caseSensitive: false, dotAll: true), ' ')
        .replaceAll(
        RegExp(r'<style.*?</style>', caseSensitive: false, dotAll: true), ' ')
        .replaceAll(RegExp(r'<[^>]+>', dotAll: true), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('#39;', "'");
    text = text
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n\s*\n+'), '\n\n');
    return text.trim();
  }

  String _diff(String before, String after, String label) {
    final oldLines = before.split('\n');
    final newLines = after.split('\n');
    var prefix = 0;
    while (prefix < oldLines.length &&
        prefix < newLines.length &&
        oldLines[prefix] == newLines[prefix]) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < oldLines.length - prefix &&
        suffix < newLines.length - prefix &&
        oldLines[oldLines.length - 1 - suffix] ==
            newLines[newLines.length - 1 - suffix]) {
      suffix++;
    }
    final removed = oldLines.sublist(prefix, oldLines.length - suffix);
    final added = newLines.sublist(prefix, newLines.length - suffix);
    final buffer = StringBuffer('--- a/$label\n+++ b/$label\n');
    buffer.writeln('@@ line ${prefix + 1} @@');
    for (final line in removed) {
      buffer.writeln('- $line');
    }
    for (final line in added) {
      buffer.writeln('+ $line');
    }
    return buffer.toString();
  }
}

/// Sorts and de-duplicates the leading `import` block of a Dart file. Directives
/// stay after any `library` declaration and before `part`/code, so the file still
/// parses; anything unusual (conditional blocks outside imports, comments inside
/// the block) is left untouched.
String organizeDartImports(String source) {
  final lines = source.split('\n');
  var first = -1;
  var last = -1;
  for (var i = 0; i < lines.length; i++) {
    final trimmed = lines[i].trimLeft();
    if (trimmed.startsWith('import ')) {
      if (first < 0) first = i;
      last = i;
      continue;
    }
    if (first >= 0) {
      final isBlank = trimmed.isEmpty;
      final isContinuation = trimmed.startsWith('show ') ||
          trimmed.startsWith('hide ') ||
          trimmed.startsWith('as ') ||
          trimmed.startsWith("'") ||
          trimmed.startsWith('"');
      if (isBlank) continue;
      if (!isContinuation) break;
      last = i;
    }
  }
  if (first < 0 || last < 0) return source;

  final block = <String>[];
  for (var i = first; i <= last; i++) {
    final trimmed = lines[i].trim();
    if (trimmed.isEmpty) continue;
    if (trimmed.startsWith('//')) return source;
    block.add(trimmed);
  }
  if (block.any((line) => !line.startsWith('import '))) return source;
  final unique = block.toSet().toList()..sort();
  if (unique.length == block.length) {
    var same = true;
    for (var i = 0; i < unique.length; i++) {
      if (unique[i] != block[i]) {
        same = false;
        break;
      }
    }
    if (same) return source;
  }

  final out = <String>[
    ...lines.sublist(0, first),
    ...unique,
    ...lines.sublist(last + 1),
  ];
  return out.join('\n');
}

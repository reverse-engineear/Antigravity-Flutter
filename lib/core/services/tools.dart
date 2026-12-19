import 'egress.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/models.dart';
import 'command_policy.dart';
import 'diff.dart';
import 'permissions.dart';
import 'policy.dart';
import 'redact.dart';
import 'sandbox.dart';
import 'secret_scan.dart';
import 'untrusted.dart';
import 'workspace.dart';
import 'workspace_fs.dart';

/// Returns a repair instruction when a tool call omits required arguments or
/// carries the raw string left by a failed JSON parse. The check runs before
/// approval, so a malformed call can never hold the UI on a prompt.
String? validateToolArgs(
  Iterable<ToolSpec> specs,
  String name,
  Map<String, dynamic> args,
) {
  ToolSpec? spec;
  for (final candidate in specs) {
    if (candidate.name == name) {
      spec = candidate;
      break;
    }
  }
  if (spec == null) return null;
  final schema = spec.parameters;
  final required =
      (schema['required'] as List?)
          ?.map((entry) => entry.toString())
          .toList() ??
      const <String>[];
  if (required.isEmpty) return null;

  // Keys whose empty string is meaningless; `content` is intentionally not
  // listed because writing an empty file is a legitimate operation.
  const nonEmpty = {
    'CommandLine',
    'path',
    'pattern',
    'url',
    'question',
    'old_text',
    'new_text',
    'action',
  };
  final missing = <String>[];
  for (final key in required) {
    final value = args[key];
    if (value == null) {
      missing.add(key);
      continue;
    }
    if (nonEmpty.contains(key) && value.toString().trim().isEmpty) {
      missing.add(key);
    }
  }
  if (missing.isEmpty) return null;

  final needed = 'Required arguments: ${required.join(', ')}.';
  if (args['raw'] != null) {
    return 'The JSON arguments for $name could not be parsed. Re-issue the '
        'call with a complete JSON object. $needed';
  }
  return 'Missing required argument${missing.length == 1 ? '' : 's'} '
      '${missing.join(', ')} for $name. Re-issue the call with a complete JSON '
      'object. $needed';
}

/// Clips a long tool output for the transcript, keeping both ends. Returns the
/// original text when it fits, so callers never pay for a copy on the common
/// small-output path.
({String text, bool clipped, int omitted}) clipToolOutput(
  String output, {
  int budget = 24000,
}) {
  if (output.length <= budget) {
    return (text: output, clipped: false, omitted: 0);
  }
  const keep = 8000;
  final omitted = output.length - keep * 2;
  return (
    text:
        '${output.substring(0, keep)}\n\n… $omitted characters omitted …'
        '\n\n${output.substring(output.length - keep)}',
    clipped: true,
    omitted: omitted,
  );
}

class ToolResult {
  final String output;
  final int? exitCode;
  final String? diff;
  final bool failed;

  /// True when a policy layer refused the call (plan mode, dangerous command,
  /// egress, workspace escape) rather than the tool merely erroring.
  final bool denied;

  ToolResult(
    this.output, {
    this.exitCode,
    this.diff,
    this.failed = false,
    this.denied = false,
  });
}

/// One policy decision emitted by [ToolRunner] for the audit trail.
class ToolDecision {
  final String tool;
  final String scope;
  final bool allowed;
  final String reason;

  const ToolDecision({
    required this.tool,
    required this.scope,
    required this.allowed,
    this.reason = '',
  });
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

  /// Records a pre-image that was read through a workspace backend rather than
  /// the local filesystem. [path] is workspace-relative for remote targets.
  void record({
    required String path,
    required bool existed,
    String? content,
    bool complete = true,
  }) {
    final normalized = path.replaceAll('\\', '/');
    records.putIfAbsent(
      normalized,
      () => ChangeRecord(
        path: normalized,
        existed: existed,
        content: content,
        complete: complete,
      ),
    );
  }

  Future<void> capture(String path) async {
    final file = File(path);
    final normalized = file.absolute.path;
    if (records.containsKey(normalized)) return;
    try {
      if (!await file.exists()) {
        records[normalized] = ChangeRecord(path: normalized, existed: false);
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

class _ScopedRoot {
  final String id;
  final String name;
  final String path;
  final WorkspaceFs fs;
  final bool primary;

  const _ScopedRoot({
    required this.id,
    required this.name,
    required this.path,
    required this.fs,
    required this.primary,
  });
}

class ToolRunner {
  final String workspace;
  final WorkspaceFs fs;
  final List<WorkspaceRoot> extraRoots;
  ChangeJournal? journal;

  /// Execution policy. Defaults are conservative: commands run in the
  /// resource-limited sandbox, plan mode is enforced here as well as in the
  /// agent loop, and destructive commands are refused unless the caller says
  /// the user approved that specific call.
  SandboxMode sandboxMode;
  bool sandboxAllowNetwork;
  String mode;
  Redactor? redactor;
  bool redactOutput;

  /// Content-level credential scan for reads of ordinary files. Separate from
  /// [redactOutput] so a caller can keep log scrubbing while reading source
  /// byte-faithfully (or vice versa).
  bool scanSecrets;

  /// Network egress rules for tools that make requests themselves.
  EgressPolicy egress;

  /// Called before a command runs; the tool refuses when this returns false.
  /// The agent loop wires it to the user-facing approval prompt so the check
  /// also holds for callers that bypass the loop (subagents, pipelines).
  Future<bool> Function(CommandAssessment assessment, String command)?
  confirmDangerous;

  /// Called once per [run] with the resulting policy decision, so callers can
  /// append to the audit trail. Subagents and pipelines get this too because
  /// the hook lives on the runner.
  void Function(ToolDecision decision)? onDecision;

  ToolRunner(
    this.workspace, {
    this.journal,
    this.extraRoots = const [],
    WorkspaceFs? fs,
    this.sandboxMode = SandboxMode.rlimit,
    this.sandboxAllowNetwork = true,
    this.mode = 'Agent',
    this.redactor,
    this.redactOutput = true,
    this.scanSecrets = true,
    this.egress = EgressPolicy.open,
    this.confirmDangerous,
    this.onDecision,
  }) : fs = fs ?? LocalWorkspaceFs(workspace);

  Future<ToolResult> run(
    String name,
    Map<String, dynamic> args, {
    bool dangerousApproved = false,
  }) async {
    final result = await _runInner(
      name,
      args,
      dangerousApproved: dangerousApproved,
    );
    onDecision?.call(
      ToolDecision(
        tool: name,
        scope: scopeForTool(name, args),
        allowed: !result.denied,
        reason: result.denied ? result.output : '',
      ),
    );
    return result;
  }

  Future<ToolResult> _runInner(
    String name,
    Map<String, dynamic> args, {
    bool dangerousApproved = false,
  }) async {
    try {
      // Argument validation is part of the execution contract: a malformed
      // call is refused here too, so a subagent or pipeline cannot run a tool
      // with a half-parsed argument map.
      final invalid = validateToolArgs(kToolSpecs, name, args);
      if (invalid != null) return ToolResult(invalid, failed: true);
      // Execution-layer policy. The agent loop already filters, but a subagent
      // or a pipeline stage can call a runner directly, so the guard lives
      // here too.
      if (mode == 'Plan' && planModeBlocks(name)) {
        return ToolResult(
          'Plan mode is read-only; $name is a mutating tool.',
          failed: true,
          denied: true,
        );
      }
      // Awaited so a throw inside a tool becomes a failed ToolResult rather
      // than escaping into the agent loop.
      switch (name) {
        case 'run_command':
          return await _runCommand(args, dangerousApproved: dangerousApproved);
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
          return _markUntrusted('web', await _webFetch(args));
        default:
          return ToolResult('Unknown tool "$name".', failed: true);
      }
    } catch (e) {
      final message = 'Tool "$name" failed: $e';
      return ToolResult(
        message,
        failed: true,
        denied: message.contains('Path escapes the workspace'),
      );
    }
  }

  /// External tool output is wrapped before it enters the transcript. The
  /// failed flag, exit code and diff are preserved.
  ToolResult _markUntrusted(String source, ToolResult result) => ToolResult(
    wrapUntrusted(source, result.output),
    exitCode: result.exitCode,
    diff: result.diff,
    failed: result.failed,
    denied: result.denied,
  );

  String _root() => workspace.isEmpty ? Directory.current.path : workspace;

  String _rootLabel(String path) {
    final clean = path.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    final slash = clean.lastIndexOf('/');
    return slash >= 0 && slash < clean.length - 1
        ? clean.substring(slash + 1)
        : 'primary';
  }

  List<_ScopedRoot> _scopedRoots(String selector) {
    final primary = _ScopedRoot(
      id: 'primary',
      name: _rootLabel(_root()),
      path: _root(),
      fs: fs,
      primary: true,
    );
    final all = <_ScopedRoot>[
      primary,
      for (final root in extraRoots)
        if (root.path.trim().isNotEmpty)
          _ScopedRoot(
            id: root.id,
            name: root.name.trim().isEmpty
                ? _rootLabel(root.path)
                : root.name.trim(),
            path: root.path.trim(),
            fs: LocalWorkspaceFs(root.path.trim()),
            primary: false,
          ),
    ];
    final wanted = selector.trim().toLowerCase();
    if (wanted.isEmpty || wanted == 'all') return all;
    final matched = all
        .where(
          (root) =>
              root.id.toLowerCase() == wanted ||
              root.name.toLowerCase() == wanted ||
              (wanted == 'primary' && root.primary),
        )
        .toList();
    if (matched.isEmpty) {
      throw StateError('Unknown workspace root: $selector');
    }
    return matched;
  }

  String _rootRelative(String raw, _ScopedRoot root) {
    final value = raw.trim().isEmpty ? '.' : raw.trim();
    final normalizedRoot = _normalize(root.path);
    final clean = value.replaceAll('\\', '/');
    if (clean.startsWith('/') || RegExp(r'^[a-zA-Z]:').hasMatch(clean)) {
      final absolute = _normalize(clean);
      if (absolute == normalizedRoot) return '.';
      if (!absolute.startsWith('$normalizedRoot/')) {
        throw StateError('Path escapes workspace root ${root.name}: $raw');
      }
      return absolute.substring(normalizedRoot.length + 1);
    }
    final joined = joinInside(normalizedRoot, clean);
    if (joined == null) {
      throw StateError('Path escapes workspace root ${root.name}: $raw');
    }
    return joined == normalizedRoot
        ? '.'
        : joined.substring(normalizedRoot.length + 1);
  }

  String _resolve(String? raw) {
    final path = (raw == null || raw.trim().isEmpty) ? '.' : raw.trim();
    final cleanPath = path.replaceAll('\\', '/');
    final isAbs =
        cleanPath.startsWith('/') || RegExp(r'^[a-zA-Z]:').hasMatch(cleanPath);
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

  Future<ToolResult> _runCommand(
    Map<String, dynamic> args, {
    bool dangerousApproved = false,
  }) async {
    final command = args['CommandLine']?.toString() ?? '';
    if (command.trim().isEmpty) {
      return ToolResult('No command provided.', failed: true);
    }
    final assessment = CommandPolicy.assess(command, workspace: workspace);
    if (assessment.needsExplicitApproval && !dangerousApproved) {
      final approved =
          await confirmDangerous?.call(assessment, command) ?? false;
      if (!approved) {
        return ToolResult(
          'Refused: ${assessment.describe()}. This command needs explicit '
          'approval before it can run.',
          failed: true,
          denied: true,
        );
      }
    }
    final cwd = args['Cwd']?.toString();
    final timeoutMs = (args['WaitMsBeforeAsync'] as num?)?.toInt() ?? 30000;
    final timeout = Duration(
      milliseconds: timeoutMs.clamp(1000, 600000).toInt(),
    );
    final workingDirectory = cwd == null || cwd.trim().isEmpty
        ? null
        : _rel(cwd);

    FsCommandResult result;
    final local = fs;
    if (local is LocalWorkspaceFs && sandboxMode != SandboxMode.off) {
      final plan = CommandSandbox.buildPlan(
        command: command,
        workspace: workspace,
        cwd: workingDirectory == null
            ? workspace
            : resolveInsideWorkspace(workspace, workingDirectory) ?? workspace,
        mode: sandboxMode,
        allowNetwork: sandboxAllowNetwork,
        cpuSeconds: timeout.inSeconds + 5,
      );
      result = await local.runPlan(
        plan,
        cwd: workingDirectory,
        timeout: timeout,
      );
    } else {
      result = await fs.run(command, cwd: workingDirectory, timeout: timeout);
    }
    if (result.exitCode == -1 &&
        result.output.toLowerCase().contains('timed out')) {
      return ToolResult(_redact(result.output), failed: true);
    }
    final raw = result.output.trim().isEmpty
        ? '(no output)'
        : _clip(result.output);
    final output = _redact(raw);
    return ToolResult(output, exitCode: result.exitCode);
  }

  String _redact(String text) {
    if (!redactOutput) return text;
    final scrubber = redactor;
    return scrubber == null ? text : scrubber.redact(text);
  }

  /// Files whose contents should never enter the model context verbatim.
  static bool isSensitivePath(String path) {
    final name = path.replaceAll('\\', '/').split('/').last.toLowerCase();
    if (name == '.env' || name.startsWith('.env.')) return true;
    if (name == 'id_rsa' || name == 'id_ed25519' || name == 'id_ecdsa') {
      return true;
    }
    if (name == 'credentials' || name == 'credentials.json') return true;
    if (name == '.netrc' || name == '.npmrc' || name == '.pypirc') return true;
    return name.endsWith('.pem') ||
        name.endsWith('.key') ||
        name.endsWith('.p12') ||
        name.endsWith('.pfx');
  }

  Future<ToolResult> _readFile(Map<String, dynamic> args) async {
    final raw = args['path']?.toString() ?? '';
    final relative = _rel(raw);
    final read = await fs.read(relative);
    if (read.text == null) {
      return ToolResult(read.error ?? 'File not found: $raw', failed: true);
    }
    if (redactOutput && isSensitivePath(relative)) {
      final scrubber = redactor;
      final masked = scrubber == null
          ? read.text!
          : scrubber.redact(read.text!);
      final lines = _linesOf(masked);
      return ToolResult(
        _clip(
          'Sensitive file: credential values are masked in this view. '
          'Edit it with edit_file if a change is needed.\n\n'
          '${lines.join('\n')}',
        ),
      );
    }
    // A token pasted into a harmless file name still must not reach the
    // provider. Scan the content, mask every hit, and say what was found so
    // the model knows the view is partial and does not try to rewrite it.
    final scan = redactOutput && scanSecrets
        ? SecretScan.scan(read.text!)
        : SecretScan.empty;
    final text = scan.isEmpty ? read.text! : scan.masked;
    var lines = _linesOf(text);
    final start = ((args['start_line'] as num?)?.toInt() ?? 1)
        .clamp(1, 1 << 30)
        .toInt();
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
    final body = numbered.join('\n');
    if (scan.isEmpty) return ToolResult(_clip(body));
    final where = scan.hits
        .take(5)
        .map((hit) => 'line ${hit.line} (${hit.label})')
        .join(', ');
    final more = scan.hits.length > 5
        ? ' and ${scan.hits.length - 5} more'
        : '';
    return ToolResult(
      _clip(
        'Secret scan: ${scan.hits.length} credential-shaped value(s) were '
        'masked before this file reached the model — $where$more. The file on '
        'disk is unchanged; use edit_file around the surrounding lines to make '
        'a change, not the masked value.\n\n'
        '$body',
      ),
    );
  }

  static List<String> _linesOf(String text) {
    if (text.isEmpty) return const [];
    final lines = text.split('\n');
    if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
    return lines;
  }

  /// Normalizes a tool path to workspace-relative form. Absolute paths inside
  /// the workspace are accepted; anything that escapes it throws, which [run]
  /// turns into a failed result.
  String _rel(String raw) {
    final value = raw.trim().isEmpty ? '.' : raw.trim();
    final root = (workspace.trim().isEmpty ? Directory.current.path : workspace)
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'/+$'), '');
    // Absolute paths inside the workspace are legal here (the model often
    // echoes the workspace root it was given, e.g. as Cwd). joinInside only
    // handles relative paths, so resolve those first.
    if (value.startsWith('/') || RegExp(r'^[a-zA-Z]:').hasMatch(value)) {
      final absolute = _normalize(value);
      if (absolute == root) return '.';
      if (!absolute.startsWith('$root/')) {
        throw StateError('Path escapes the workspace: $raw');
      }
      return absolute.substring(root.length + 1);
    }
    final joined = joinInside(root, value);
    if (joined == null) {
      throw StateError('Path escapes the workspace: $raw');
    }
    return joined == root ? '.' : joined.substring(root.length + 1);
  }

  /// Records a local pre-image. Remote files are skipped because the journal
  /// restores through the local filesystem.
  Future<void> _capture(String relative) async {
    final journal = this.journal;
    if (journal == null) return;
    if (fs.isRemote) {
      final read = await fs.read(relative);
      final existed = read.text != null || await fs.exists(relative);
      journal.record(
        path: relative,
        existed: existed,
        content: read.text,
        complete: read.error == null,
      );
      return;
    }
    final absolute = resolveInsideWorkspace(workspace, relative);
    if (absolute != null) await journal.capture(absolute);
  }

  Future<ToolResult> _writeFile(Map<String, dynamic> args) async {
    final raw = args['path']?.toString() ?? '';
    final content = args['content']?.toString() ?? '';
    final relative = _rel(raw);
    final existing = (await fs.read(relative)).text ?? '';
    await _capture(relative);
    final error = await fs.write(relative, content);
    if (error != null) return ToolResult(error, failed: true);
    final diff = existing.isEmpty
        ? _diff('', content, raw)
        : _diff(existing, content, raw);
    return ToolResult('Wrote ${content.length} bytes to $raw.', diff: diff);
  }

  Future<ToolResult> _editFile(Map<String, dynamic> args) async {
    final raw = args['path']?.toString() ?? '';
    final relative = _rel(raw);
    final read = await fs.read(relative);
    if (read.text == null) {
      return ToolResult('File not found: $raw', failed: true);
    }
    final existing = read.text!;
    final oldText = args['old_text']?.toString() ?? '';
    final newText = args['new_text']?.toString() ?? '';
    if (oldText.isEmpty || !existing.contains(oldText)) {
      return ToolResult('old_text was not found in $raw.', failed: true);
    }
    await _capture(relative);
    final updated = existing.replaceFirst(oldText, newText);
    final error = await fs.write(relative, updated);
    if (error != null) return ToolResult(error, failed: true);
    return ToolResult('Edited $raw.', diff: _diff(oldText, newText, raw));
  }

  Future<ToolResult> _listDir(Map<String, dynamic> args) async {
    final raw = args['path']?.toString() ?? '';
    final selector = args['root']?.toString() ?? '';
    final roots = _scopedRoots(selector);
    final scoped = extraRoots.isNotEmpty || selector.trim().isNotEmpty;
    if (!scoped) {
      final relative = _rel(raw);
      if (!await fs.exists(relative)) {
        return ToolResult('Directory not found: $raw', failed: true);
      }
      final entries = await fs.list(relative);
      final buffer = StringBuffer();
      for (final entry in entries.take(400)) {
        if (entry.name == '.git' || entry.name == 'node_modules') continue;
        buffer.writeln(entry.isDirectory ? '${entry.name}/' : entry.name);
      }
      return ToolResult(
        buffer.isEmpty ? '(empty directory)' : _clip(buffer.toString()),
      );
    }
    final buffer = StringBuffer();
    var anyFound = false;
    for (final root in roots) {
      final relative = _rootRelative(raw, root);
      if (!await root.fs.exists(relative)) continue;
      anyFound = true;
      final entries = await root.fs.list(relative);
      if (roots.length > 1 || !root.primary) {
        buffer.writeln('## ${root.name} (${root.id})');
      }
      final body = StringBuffer();
      for (final entry in entries.take(400)) {
        if (entry.name == '.git' || entry.name == 'node_modules') continue;
        body.writeln(entry.isDirectory ? '${entry.name}/' : entry.name);
      }
      buffer.write(body.isEmpty ? '(empty directory)\n' : body.toString());
    }
    if (!anyFound) {
      return ToolResult('Directory not found: $raw', failed: true);
    }
    return ToolResult(_clip(buffer.toString().trimRight()));
  }

  Future<ToolResult> _grep(Map<String, dynamic> args) async {
    final pattern = args['pattern']?.toString() ?? '';
    if (pattern.isEmpty) {
      return ToolResult('No pattern provided.', failed: true);
    }
    try {
      RegExp(pattern, caseSensitive: false);
    } catch (e) {
      return ToolResult('Invalid regular expression: $e', failed: true);
    }
    final raw = args['path']?.toString() ?? '';
    final selector = args['root']?.toString() ?? '';
    final scoped = extraRoots.isNotEmpty || selector.trim().isNotEmpty;
    if (!scoped) {
      final relative = _rel(raw);
      if (!await fs.exists(relative)) {
        return ToolResult('Path not found: $raw', failed: true);
      }
      final hits = await fs.grep(pattern, relative, limit: 60);
      return ToolResult(hits.isEmpty ? 'No matches.' : _clip(_redact(hits)));
    }
    final roots = _scopedRoots(selector);
    final buffer = StringBuffer();
    var remaining = 60;
    var anyFound = false;
    var matched = false;
    for (final root in roots) {
      if (remaining <= 0) break;
      final relative = _rootRelative(raw, root);
      if (!await root.fs.exists(relative)) continue;
      anyFound = true;
      final hits = await root.fs.grep(pattern, relative, limit: remaining);
      if (hits.isEmpty) continue;
      matched = true;
      if (roots.length > 1 || !root.primary) {
        buffer.writeln('## ${root.name} (${root.id})');
      }
      buffer.writeln(hits);
      remaining -= hits.split('\n').length;
    }
    if (!anyFound) return ToolResult('Path not found: $raw', failed: true);
    return ToolResult(
      matched ? _clip(_redact(buffer.toString().trimRight())) : 'No matches.',
    );
  }

  /// Applies a mechanical code action with the language's own formatter, so the
  /// result is exactly what a developer would get from the toolchain.
  Future<ToolResult> _codeAction(Map<String, dynamic> args) async {
    if (fs.isRemote) {
      return ToolResult(
        'code_action runs local formatters and is unavailable for a remote '
        'workspace.',
        failed: true,
      );
    }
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
    final result =
        await Process.run(
          command.$1,
          [...command.$2, path],
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        ).timeout(
          const Duration(seconds: 60),
          onTimeout: () {
            return ProcessResult(0, 124, '', 'Formatter timed out.');
          },
        );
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
    final parsed = Uri.tryParse(raw);
    if (parsed == null ||
        !(parsed.scheme == 'http' || parsed.scheme == 'https')) {
      return ToolResult('Invalid URL: $raw', failed: true);
    }
    var uri = parsed;
    final decision = egress.check(uri, tool: 'web_fetch');
    if (!decision.allowed) {
      return ToolResult(decision.reason, failed: true, denied: true);
    }
    final client = HttpClient();
    client.findProxy = (target) => egress.findProxy(target) ?? 'DIRECT';
    try {
      for (var hop = 0; hop < 5; hop++) {
        final request = await client.getUrl(uri);
        request.followRedirects = false;
        request.headers.set('user-agent', 'antigravity-flutter/0.1');
        final response = await request.close().timeout(
          const Duration(seconds: 30),
        );
        if (response.isRedirect) {
          final location = response.headers.value('location');
          await response.drain<void>();
          final next = location == null ? null : uri.resolve(location);
          if (next == null) {
            return ToolResult(
              'Redirect without a location header.',
              failed: true,
            );
          }
          // Every hop is re-checked: an allowlisted host cannot bounce the
          // agent to a host the policy blocks.
          final hopDecision = egress.check(next, tool: 'web_fetch');
          if (!hopDecision.allowed) {
            return ToolResult(
              '${hopDecision.reason}\nRedirect target: ${next.host}',
              failed: true,
              denied: true,
            );
          }
          uri = next;
          continue;
        }
        final body = await response.transform(utf8.decoder).join();
        final text = _htmlToText(body);
        return ToolResult(_clip(_redact(text), 20000));
      }
      return ToolResult('Too many redirects.', failed: true);
    } finally {
      client.close(force: true);
    }
  }

  /// Filename search. Accepts a glob in `pattern` (`*.dart`, `test_*.py`) and
  /// optionally `path` / `root` to scope the walk across a multi-root
  /// workspace.
  Future<ToolResult> _find(Map<String, dynamic> args) async {
    final pattern = args['pattern']?.toString().trim() ?? '';
    if (pattern.isEmpty) {
      return ToolResult('No filename pattern provided.', failed: true);
    }
    final raw = args['path']?.toString() ?? '';
    final selector = args['root']?.toString() ?? '';
    final scoped = extraRoots.isNotEmpty || selector.trim().isNotEmpty;
    if (!scoped) {
      final relative = _rel(raw);
      if (!await fs.exists(relative)) {
        return ToolResult('Path not found: $raw', failed: true);
      }
      final matches = await fs.find(pattern, relative, limit: 200);
      return ToolResult(
        matches.isEmpty ? 'No files matched "$pattern".' : matches.join('\n'),
      );
    }
    final roots = _scopedRoots(selector);
    final buffer = StringBuffer();
    var remaining = 200;
    var anyFound = false;
    var matched = false;
    for (final root in roots) {
      if (remaining <= 0) break;
      final relative = _rootRelative(raw, root);
      if (!await root.fs.exists(relative)) continue;
      anyFound = true;
      final matches = await root.fs.find(pattern, relative, limit: remaining);
      if (matches.isEmpty) continue;
      matched = true;
      if (roots.length > 1 || !root.primary) {
        buffer.writeln('## ${root.name} (${root.id})');
      }
      for (final match in matches) {
        buffer.writeln(
          roots.length > 1 || !root.primary ? '${root.name}/$match' : match,
        );
      }
      remaining -= matches.length;
    }
    if (!anyFound) return ToolResult('Path not found: $raw', failed: true);
    return ToolResult(
      matched ? buffer.toString().trimRight() : 'No files matched "$pattern".',
    );
  }

  /// Line- or pattern-based edit used for surgical changes that do not need a
  /// whole-file rewrite. Exactly one of `pattern` (regex replace) or the line
  /// range form (`start_line`/`end_line` + `replacement`) is applied.
  Future<ToolResult> _sed(Map<String, dynamic> args) async {
    final raw = args['path']?.toString() ?? args['file']?.toString() ?? '';
    if (raw.trim().isEmpty) {
      return ToolResult('No path provided.', failed: true);
    }
    final relative = _rel(raw);
    final read = await fs.read(relative);
    if (read.text == null) {
      return ToolResult('File not found: $raw', failed: true);
    }
    final before = read.text!;
    final pattern = args['pattern']?.toString() ?? '';
    final replacement =
        args['replacement']?.toString() ?? args['new_text']?.toString() ?? '';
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
      final startLine = (args['start_line'] as num?)?.toInt();
      final endLine = (args['end_line'] as num?)?.toInt();
      if (startLine == null) {
        return ToolResult(
          'Provide either a pattern or start_line/end_line.',
          failed: true,
        );
      }
      final lines = before.split('\n');
      final from = (startLine - 1).clamp(0, lines.length);
      final to = ((endLine ?? startLine) - 1).clamp(from, lines.length - 1);
      final inserted = replacement.isEmpty
          ? <String>[]
          : replacement.split('\n');
      final rewritten = [
        ...lines.sublist(0, from),
        ...inserted,
        ...lines.sublist(to + 1),
      ];
      after = rewritten.join('\n');
    }
    if (after == before) return ToolResult('No change was needed.');
    await _capture(relative);
    final error = await fs.write(relative, after);
    if (error != null) return ToolResult(error, failed: true);
    return ToolResult('Edited $raw', diff: _diff(before, after, raw));
  }

  String _htmlToText(String html) {
    var text = html
        .replaceAll(
          RegExp(r'<script.*?</script>', caseSensitive: false, dotAll: true),
          ' ',
        )
        .replaceAll(
          RegExp(r'<style.*?</style>', caseSensitive: false, dotAll: true),
          ' ',
        )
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

  String _diff(String before, String after, String label) =>
      unifiedDiff(before, after, label: label);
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
      final isContinuation =
          trimmed.startsWith('show ') ||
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

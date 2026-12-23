import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'sandbox.dart';
import 'workspace.dart';

/// How the workspace is reached. `local` uses the filesystem directly; the
/// others run a shell on the far side (OpenSSH, WSL, docker exec) and speak
/// POSIX tools there, so the same file tools, editor and terminal work against
/// a remote checkout without a second copy.
enum WorkspaceKind { local, ssh, wsl, container }

class WorkspaceTarget {
  final WorkspaceKind kind;
  final String root;
  final String host;
  final String distro;
  final String container;

  const WorkspaceTarget({
    this.kind = WorkspaceKind.local,
    this.root = '',
    this.host = '',
    this.distro = '',
    this.container = '',
  });

  bool get isRemote => kind != WorkspaceKind.local;

  String get label => switch (kind) {
    WorkspaceKind.local => root,
    WorkspaceKind.ssh => 'ssh://${host.isEmpty ? '?' : host}$root',
    WorkspaceKind.wsl => 'wsl://${distro.isEmpty ? 'default' : distro}$root',
    WorkspaceKind.container =>
    'container://${container.isEmpty ? '?' : container}$root',
  };

  /// Missing pieces that make a remote target unusable.
  String? get problem => switch (kind) {
    WorkspaceKind.local => null,
    WorkspaceKind.ssh =>
    host
        .trim()
        .isEmpty ? 'Choose an SSH host.' : null,
    WorkspaceKind.wsl =>
    root
        .trim()
        .isEmpty ? 'Set the path inside the distribution.' : null,
    WorkspaceKind.container =>
    container
        .trim()
        .isEmpty ? 'Choose a running container.' : null,
  };

  WorkspaceTarget copyWith({
    WorkspaceKind? kind,
    String? root,
    String? host,
    String? distro,
    String? container,
  }) =>
      WorkspaceTarget(
        kind: kind ?? this.kind,
        root: root ?? this.root,
        host: host ?? this.host,
        distro: distro ?? this.distro,
        container: container ?? this.container,
      );

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'root': root,
    'host': host,
    'distro': distro,
    'container': container,
  };

  factory WorkspaceTarget.fromJson(Map<String, dynamic> json) {
    final kindName = json['kind']?.toString() ?? 'local';
    final kind = WorkspaceKind.values.firstWhere(
      (value) => value.name == kindName,
      orElse: () => WorkspaceKind.local,
    );
    return WorkspaceTarget(
      kind: kind,
      root: json['root']?.toString() ?? '',
      host: json['host']?.toString() ?? '',
      distro: json['distro']?.toString() ?? '',
      container: json['container']?.toString() ?? '',
    );
  }
}

class FsEntry {
  final String name;
  final String path;
  final bool isDirectory;
  final int size;

  const FsEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.size = 0,
  });
}

class FsText {
  final String? text;
  final String? error;

  const FsText(this.text, this.error);

  const FsText.missing([this.error = 'File not found.']) : text = null;
}

/// One command's outcome, already merged the way tool results show it.
class FsCommandResult {
  final String output;
  final int exitCode;

  const FsCommandResult(this.output, this.exitCode);

  bool get ok => exitCode == 0;
}

/// Quoting for POSIX shells: wrap in single quotes and escape embedded ones.
String shQuote(String value) => "'${value.replaceAll("'", "'\"'\"'")}'";

/// Quoting for one argument passed to `cmd.exe /c` on Windows. Arguments
/// without shell metacharacters are left bare so git output stays readable.
String cmdQuote(String value) {
  if (value.isEmpty) return '""';
  if (!RegExp(r'[\s"&|<>^()%!]').hasMatch(value)) return value;
  return '"${value.replaceAll('"', r'\"')}"';
}

/// Lexically joins [relative] onto [root] without leaving it. Returns `null`
/// for absolute paths and `..` escapes, matching the local sandbox rules.
String? joinInside(String root, String relative) {
  final cleanRoot = root.replaceAll('\\', '/');
  if (cleanRoot.trim().isEmpty) return null;
  final raw = relative.trim().replaceAll('\\', '/');
  if (raw.startsWith('/') || RegExp(r'^[a-zA-Z]:').hasMatch(raw)) return null;
  final base = cleanRoot.endsWith('/')
      ? cleanRoot.substring(0, cleanRoot.length - 1)
      : cleanRoot;
  final segments = <String>[];
  for (final part in raw.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (segments.isEmpty) return null;
      segments.removeLast();
      continue;
    }
    segments.add(part);
  }
  if (segments.isEmpty) return base;
  return '$base/${segments.join('/')}';
}

/// [joinInside] plus a symlink check: the existing portion of the result must
/// resolve inside [root].
String? joinInsideSecure(String root, String relative) {
  final joined = joinInside(root, relative);
  if (joined == null) return null;
  final base = root.trim().isEmpty ? Directory.current.path : root;
  return realPathInside(base, joined) ? joined : null;
}

/// The workspace the agent and editor see. Local is a thin pass-through to the
/// filesystem; remote runs POSIX tools through a launcher prefix.
abstract class WorkspaceFs {
  String get root;
  String get label;
  bool get isRemote;

  Future<FsText> read(String relative, {int maxBytes = 2 * 1024 * 1024});
  Future<String?> write(String relative, String content);
  Future<bool> exists(String relative);
  Future<String?> delete(String relative);
  Future<List<FsEntry>> list(String relative, {int limit = 400});
  Future<WorkspaceEntry> tree({int maxDepth = 6, int maxEntries = 1200});
  Future<List<String>> files({
    int maxDepth = 6,
    int maxEntries = 1200,
    int limit = 600,
  });
  Future<FsCommandResult> run(
    String command, {
    String? cwd,
    Duration timeout = const Duration(seconds: 120),
  });
  Future<String> grep(
    String pattern,
    String relative, {
    int limit = 60,
    bool caseSensitive = false,
  });
  Future<List<String>> find(String pattern, String relative, {int limit = 200});
  Future<void> dispose();
}

// ---------------------------------------------------------------------------
// Local
// ---------------------------------------------------------------------------

class LocalWorkspaceFs implements WorkspaceFs {
  @override
  final String root;

  LocalWorkspaceFs(this.root);

  @override
  String get label => root;

  @override
  bool get isRemote => false;

  String _rootPath() => root.trim().isEmpty ? Directory.current.path : root;

  @override
  Future<FsText> read(String relative, {int maxBytes = 2 * 1024 * 1024}) async {
    final result = await readWorkspaceText(
      _rootPath(),
      relative,
      maxBytes: maxBytes,
    );
    return FsText(result.text, result.error);
  }

  @override
  Future<String?> write(String relative, String content) =>
      writeWorkspaceText(_rootPath(), relative, content);

  @override
  Future<bool> exists(String relative) async {
    final path = _absolute(relative);
    if (path == null) return false;
    return await File(path).exists() || await Directory(path).exists();
  }

  @override
  Future<String?> delete(String relative) async {
    final path = _absolute(relative);
    if (path == null) return 'Path is outside the workspace.';
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
        return null;
      }
      final dir = Directory(path);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
        return null;
      }
      return 'Path not found.';
    } catch (error) {
      return '$error';
    }
  }

  String? _absolute(String relative) {
    final base = _rootPath();
    final joined = joinInsideSecure(base, relative);
    if (joined == null) return null;
    return joined;
  }

  @override
  Future<List<FsEntry>> list(String relative, {int limit = 400}) async {
    final path = _absolute(relative);
    if (path == null) return const [];
    final dir = Directory(path);
    if (!await dir.exists()) return const [];
    final entries = await dir.list(followLinks: false).toList();
    entries.sort((a, b) {
      final aDir = a is Directory;
      final bDir = b is Directory;
      if (aDir != bDir) return aDir ? -1 : 1;
      return a.path.compareTo(b.path);
    });
    final result = <FsEntry>[];
    for (final entry in entries.take(limit)) {
      final name = _basename(entry.path);
      var size = 0;
      if (entry is File) {
        try {
          size = (await entry.stat()).size;
        } catch (_) {}
      }
      result.add(
        FsEntry(
          name: name,
          path: relative.isEmpty ? name : '$relative/$name',
          isDirectory: entry is Directory,
          size: size,
        ),
      );
    }
    return result;
  }

  @override
  Future<WorkspaceEntry> tree({int maxDepth = 6, int maxEntries = 1200}) =>
      buildWorkspaceTree(
        _rootPath(),
        maxDepth: maxDepth,
        maxEntries: maxEntries,
      );

  @override
  Future<List<String>> files({
    int maxDepth = 6,
    int maxEntries = 1200,
    int limit = 600,
  }) =>
      listWorkspaceFiles(
        _rootPath(),
        maxDepth: maxDepth,
        maxEntries: maxEntries,
        limit: limit,
      );

  /// Runs a command in the workspace. The process gets its own session so a
  /// timeout kills the whole tree (npm → node, gradle → jvm), not just the
  /// shell; otherwise a timed-out build keeps writing files after the agent has
  /// already been told it failed.
  @override
  Future<FsCommandResult> run(
    String command, {
    String? cwd,
    Duration timeout = const Duration(seconds: 120),
  }) async {
    final directory = cwd == null || cwd.trim().isEmpty
        ? _rootPath()
        : _absolute(cwd) ?? _rootPath();
    final posix = !Platform.isWindows;
    final useSetsid = posix && _setsidAvailable;
    final executable = posix ? (useSetsid ? 'setsid' : '/bin/sh') : 'cmd.exe';
    final arguments = posix
        ? (useSetsid ? ['/bin/sh', '-c', command] : ['-c', command])
        : ['/c', command];
    return _spawn(
      executable,
      arguments,
      workingDirectory: directory,
      timeout: timeout,
      killProcessGroup: useSetsid,
    );
  }

  /// Runs a [SandboxPlan] produced by [CommandSandbox]. The plan already
  /// carries the executable, argument vector and scrubbed environment; this
  /// only supplies the timeout and the working directory used when the plan
  /// does not chdir itself.
  Future<FsCommandResult> runPlan(
    SandboxPlan plan, {
    String? cwd,
    Duration timeout = const Duration(seconds: 120),
  }) {
    final directory = cwd == null || cwd.trim().isEmpty
        ? _rootPath()
        : _absolute(cwd) ?? _rootPath();
    final useSetsid =
        !Platform.isWindows &&
        plan.mode != SandboxMode.bwrap &&
        _setsidAvailable;
    final executable = useSetsid ? 'setsid' : plan.executable;
    final arguments = useSetsid
        ? [plan.executable, ...plan.arguments]
        : plan.arguments;
    return _spawn(
      executable,
      arguments,
      workingDirectory: directory,
      timeout: timeout,
      killProcessGroup: useSetsid,
      environment: plan.environment,
    );
  }

  Future<FsCommandResult> _spawn(
    String executable,
    List<String> arguments, {
    required String workingDirectory,
    required Duration timeout,
    required bool killProcessGroup,
    Map<String, String>? environment,
  }) async {
    final buffer = StringBuffer();
    Directory? scriptDir;
    try {
      Process process;
      if (Platform.isWindows &&
          executable.toLowerCase() == 'cmd.exe' &&
          arguments.length >= 2 &&
          arguments.first.toLowerCase() == '/c') {
        // Passing a command with embedded quotes as a `cmd.exe /c` argument
        // breaks because Dart quotes arguments for the C runtime, not for cmd:
        // `python -c "import main"` arrives with a literal quote around
        // `import`. A temporary batch file keeps the command text intact and
        // still runs in cmd.exe with its normal syntax and exit code.
        scriptDir = await Directory.systemTemp.createTemp('agy-shell-');
        final script = File(
            '${scriptDir.path}${Platform.pathSeparator}run.cmd');
        final command = arguments.sublist(1).join(' ');
        await script.writeAsString(
          '@echo off\r\n$command\r\nexit /b %errorlevel%\r\n',
          flush: true,
        );
        process = await Process.start(
          'cmd.exe',
          ['/d', '/c', script.path],
          workingDirectory: workingDirectory,
          environment: environment,
        );
      } else {
        process = await Process.start(
          executable,
          arguments,
          workingDirectory: workingDirectory,
          environment: environment,
        );
      }
      final outFuture = process.stdout
          .transform(utf8.decoder)
          .forEach(buffer.write);
      final errFuture = process.stderr
          .transform(utf8.decoder)
          .forEach(buffer.write);

      var timedOut = false;
      int exitCode;
      try {
        exitCode = await process.exitCode.timeout(timeout);
      } on TimeoutException {
        timedOut = true;
        try {
          if (Platform.isWindows) {
            // `process.kill` only terminates cmd.exe on Windows and leaves
            // grandchildren (build tools, git hooks, servers) running. Kill
            // the whole tree so a timed-out command cannot keep writing.
            await Process.run('taskkill', [
              '/PID',
              '${process.pid}',
              '/T',
              '/F',
            ]);
          } else if (killProcessGroup) {
            Process.killPid(-process.pid, ProcessSignal.sigkill);
          } else {
            process.kill(ProcessSignal.sigkill);
          }
        } catch (_) {
          process.kill(ProcessSignal.sigkill);
        }
        try {
          exitCode = await process.exitCode.timeout(const Duration(seconds: 5));
        } catch (_) {
          exitCode = -1;
        }
      }
      await Future.wait([
        outFuture,
        errFuture,
      ]).timeout(const Duration(seconds: 5), onTimeout: () => const []);
      if (timedOut) {
        buffer.write('\nCommand timed out after ${timeout.inSeconds}s.');
        return FsCommandResult(buffer.toString(), -1);
      }
      return FsCommandResult(buffer.toString(), exitCode);
    } catch (error) {
      return FsCommandResult('$error', -1);
    } finally {
      if (scriptDir != null) {
        try {
          await scriptDir.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  static final bool _setsidAvailable = Platform.isWindows
      ? false
      : File('/usr/bin/setsid').existsSync() ||
      File('/bin/setsid').existsSync();

  @override
  Future<String> grep(
    String pattern,
    String relative, {
    int limit = 60,
    bool caseSensitive = false,
  }) async {
    final base = _absolute(relative);
    if (base == null) return '';
    final dir = Directory(base);
    if (!await dir.exists()) return '';
    RegExp regex;
    try {
      regex = RegExp(pattern, caseSensitive: caseSensitive);
    } catch (_) {
      return '';
    }
    final matches = <String>[];
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (matches.length >= limit) break;
      if (entity is! File) continue;
      final path = entity.path;
      final normalized = path.replaceAll('\\', '/');
      if (normalized.contains('/.git/') ||
          normalized.contains('/node_modules/') ||
          normalized.endsWith('.lock') ||
          normalized.endsWith('.png') ||
          normalized.endsWith('.jpg')) {
        continue;
      }
      try {
        final stat = await entity.stat();
        if (stat.size > 512 * 1024) continue;
        final lines = await entity.readAsLines();
        for (var i = 0; i < lines.length; i++) {
          if (regex.hasMatch(lines[i])) {
            final root = _rootPath()
                .replaceAll('\\', '/')
                .replaceAll(RegExp(r'/+$'), '');
            final relativePath = normalized.startsWith('$root/')
                ? normalized.substring(root.length + 1)
                : normalized;
            matches.add('$relativePath:${i + 1}: ${lines[i].trim()}');
            if (matches.length >= limit) break;
          }
        }
      } catch (_) {
        continue;
      }
    }
    return matches.join('\n');
  }

  @override
  Future<List<String>> find(
    String pattern,
    String relative, {
    int limit = 200,
  }) async {
    final base = _absolute(relative);
    if (base == null) return const [];
    final dir = Directory(base);
    if (!await dir.exists()) return const [];
    final glob = globRegExp(pattern);
    final matches = <String>[];
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (matches.length >= limit) break;
      if (entity is! File) continue;
      final path = entity.path;
      final normalized = path.replaceAll('\\', '/');
      if (normalized.contains('/.git/') ||
          normalized.contains('/node_modules/')) {
        continue;
      }
      final name = normalized
          .split('/')
          .last;
      if (!glob.hasMatch(name)) continue;
      final root = _rootPath()
          .replaceAll('\\', '/')
          .replaceAll(RegExp(r'/+$'), '');
      matches.add(
        normalized.startsWith('$root/')
            ? normalized.substring(root.length + 1)
            : normalized,
      );
    }
    matches.sort();
    return matches;
  }

  @override
  Future<void> dispose() async {}
}

/// The filename glob used by `find`: `*` and `?` only, anchored, ci.
RegExp globRegExp(String pattern) => RegExp(
  '^${RegExp.escape(pattern).replaceAll(r'\*', '.*').replaceAll(r'\?', '.')}\$',
  caseSensitive: false,
);

String _basename(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  return index < 0 ? normalized : normalized.substring(index + 1);
}

// ---------------------------------------------------------------------------
// Remote
// ---------------------------------------------------------------------------

/// Runs commands through a launcher prefix: `ssh host`, `wsl -d distro -- sh
/// -lc`, or `docker exec container sh -lc`. The script is appended as the last
/// argument, which is exactly what each launcher expects.
class RemoteWorkspaceFs implements WorkspaceFs {
  @override
  final String root;
  final WorkspaceTarget target;
  final List<String> prefix;
  final String? localDirectory;

  RemoteWorkspaceFs(this.target, {List<String>? prefix, this.localDirectory})
      : root = target.root,
        prefix = prefix ?? defaultPrefix(target);

  /// The launcher for a target. Kept separate so tests can substitute a local
  /// `sh -c` and exercise every remote code path.
  static List<String> defaultPrefix(WorkspaceTarget target) {
    switch (target.kind) {
      case WorkspaceKind.ssh:
        return [
          'ssh',
          '-o',
          'BatchMode=yes',
          '-o',
          'ConnectTimeout=10',
          target.host.trim(),
        ];
      case WorkspaceKind.wsl:
        return [
          'wsl',
          if (target.distro.trim().isNotEmpty) ...['-d', target.distro.trim()],
          '--',
          'sh',
          '-lc',
        ];
      case WorkspaceKind.container:
        return ['docker', 'exec', target.container.trim(), 'sh', '-lc'];
      case WorkspaceKind.local:
        return [Platform.isWindows ? 'cmd.exe' : '/bin/sh', '-c'];
    }
  }

  @override
  String get label => target.label;

  @override
  bool get isRemote => true;

  String? _remotePath(String relative) => joinInside(root, relative);

  Future<FsCommandResult> _exec(
    String script, {
    String? stdin,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    Process process;
    try {
      process = await Process.start(prefix.first, [
        ...prefix.sublist(1),
        script,
      ], workingDirectory: localDirectory);
    } catch (error) {
      return FsCommandResult('Could not launch ${prefix.first}: $error', -1);
    }
    final out = BytesBuilder(copy: false);
    final err = BytesBuilder(copy: false);
    final stdoutDone = process.stdout.listen(out.add).asFuture<void>();
    final stderrDone = process.stderr.listen(err.add).asFuture<void>();
    if (stdin != null && stdin.isNotEmpty) {
      try {
        process.stdin.add(utf8.encode(stdin));
      } catch (_) {}
    }
    try {
      await process.stdin.close();
    } catch (_) {}
    int code;
    try {
      code = await process.exitCode.timeout(timeout);
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      return FsCommandResult(
        'Remote command timed out after ${timeout.inSeconds}s.',
        -1,
      );
    }
    await Future.wait([stdoutDone, stderrDone]);
    final output = StringBuffer()
      ..write(utf8.decode(out.takeBytes(), allowMalformed: true));
    final errorText = utf8.decode(err.takeBytes(), allowMalformed: true);
    if (errorText.isNotEmpty) output.write(errorText);
    return FsCommandResult(output.toString(), code);
  }

  @override
  Future<FsText> read(String relative, {int maxBytes = 2 * 1024 * 1024}) async {
    final path = _remotePath(relative);
    if (path == null) {
      return const FsText.missing('Path is outside the workspace.');
    }
    final stat = await _exec('wc -c < ${shQuote(path)} 2>/dev/null');
    if (stat.exitCode == -1) {
      return FsText(null, stat.output.trim());
    }
    final size = int.tryParse(stat.output.trim());
    if (!stat.ok || size == null) {
      return const FsText.missing('File not found.');
    }
    if (size > maxBytes) {
      return FsText(
        null,
        'File is ${(size / 1024 / 1024).toStringAsFixed(1)} MB; too large to '
        'open.',
      );
    }
    // base64 keeps the pipe 7-bit clean regardless of the file's encoding.
    final encoded = await _exec('base64 < ${shQuote(path)}');
    if (!encoded.ok) {
      return FsText(
        null,
        encoded.output
            .trim()
            .isEmpty
            ? 'Could not read the file.'
            : encoded.output.trim(),
      );
    }
    try {
      final bytes = base64Decode(encoded.output.replaceAll(RegExp(r'\s'), ''));
      for (final byte in bytes.take(8192)) {
        if (byte == 0) return const FsText(null, 'Binary file.');
      }
      return FsText(utf8.decode(bytes, allowMalformed: true), null);
    } catch (error) {
      return FsText(null, 'Could not decode the file: $error');
    }
  }

  @override
  Future<String?> write(String relative, String content) async {
    final path = _remotePath(relative);
    if (path == null) return 'Path is outside the workspace.';
    final slash = path.lastIndexOf('/');
    final directory = slash <= 0 ? '/' : path.substring(0, slash);
    final result = await _exec(
      'mkdir -p -- ${shQuote(directory)} && cat > ${shQuote(path)}',
      stdin: content,
    );
    if (!result.ok) {
      return result.output.trim().isEmpty
          ? 'Write failed (exit ${result.exitCode}).'
          : result.output.trim();
    }
    return null;
  }

  @override
  Future<bool> exists(String relative) async {
    final path = _remotePath(relative);
    if (path == null) return false;
    final result = await _exec('test -e ${shQuote(path)}');
    return result.ok;
  }

  @override
  Future<String?> delete(String relative) async {
    final path = _remotePath(relative);
    if (path == null) return 'Path is outside the workspace.';
    final result = await _exec('rm -rf -- ${shQuote(path)}');
    return result.ok ? null : result.output.trim();
  }

  @override
  Future<List<FsEntry>> list(String relative, {int limit = 400}) async {
    final path = _remotePath(relative);
    if (path == null) return const [];
    final result = await _exec('ls -1pA -- ${shQuote(path)}');
    if (!result.ok) return const [];
    final entries = <FsEntry>[];
    for (final rawLine in result.output.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || line == './' || line == '../') continue;
      final isDirectory = line.endsWith('/');
      final name = isDirectory ? line.substring(0, line.length - 1) : line;
      if (name.isEmpty) continue;
      entries.add(
        FsEntry(
          name: name,
          path: relative.isEmpty ? name : '$relative/$name',
          isDirectory: isDirectory,
        ),
      );
      if (entries.length >= limit) break;
    }
    entries.sort((a, b) {
      if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return entries;
  }

  Future<({Set<String> dirs, List<String> files})> _walk(
    String relative,
    int maxDepth,
  ) async {
    final path = _remotePath(relative);
    if (path == null) return (dirs: <String>{}, files: <String>[]);
    final depth = maxDepth.clamp(1, 20).toInt();
    final result = await _exec(
      'find ${shQuote(path)} -maxdepth $depth -type d -print; '
      "printf '\\n--FILES--\\n'; "
      'find ${shQuote(path)} -maxdepth $depth -type f -print',
      timeout: const Duration(seconds: 90),
    );
    if (!result.ok) return (dirs: <String>{}, files: const <String>[]);
    final marker = result.output.indexOf('--FILES--');
    final dirText = marker < 0 ? '' : result.output.substring(0, marker);
    final fileText = marker < 0
        ? result.output
        : result.output.substring(marker + 9);
    String rel(String line) {
      final normalized = line.replaceAll('\\', '/');
      final base = path.endsWith('/')
          ? path.substring(0, path.length - 1)
          : path;
      if (normalized == base) return '';
      final prefix = '$base/';
      if (!normalized.startsWith(prefix)) return normalized;
      final tail = normalized.substring(prefix.length);
      return relative.isEmpty ? tail : '$relative/$tail';
    }

    final dirs = <String>{};
    for (final line in dirText.split('\n')) {
      final value = line.trim();
      if (value.isEmpty) continue;
      dirs.add(rel(value));
    }
    final files = <String>[];
    for (final line in fileText.split('\n')) {
      final value = line.trim();
      if (value.isEmpty) continue;
      files.add(rel(value));
    }
    return (dirs: dirs, files: files);
  }

  @override
  Future<WorkspaceEntry> tree({int maxDepth = 6, int maxEntries = 1200}) async {
    final walked = await _walk('', maxDepth);
    var count = 0;
    final rootNode = _MutableNode(
      name: _basename(root),
      path: '',
      isDirectory: true,
    );
    for (final dir in walked.dirs) {
      if (dir.isEmpty) continue;
      if (_skipPath(dir, isDirectory: true)) continue;
      if (count >= maxEntries) break;
      count++;
      _nodeFor(rootNode, dir).isDirectory = true;
    }
    for (final file in walked.files) {
      if (count >= maxEntries) break;
      if (_skipPath(file, isDirectory: false)) continue;
      count++;
      _nodeFor(rootNode, file, isDirectory: false);
    }
    return rootNode.freeze();
  }

  /// Skips the same directories the local tree skips, at any depth.
  bool _skipPath(String path, {required bool isDirectory}) {
    if (isDirectory && kWorkspaceSkipDirectories.contains(_basename(path))) {
      return true;
    }
    final segments = path.split('/');
    return segments.any(kWorkspaceSkipDirectories.contains);
  }

  _MutableNode _nodeFor(
    _MutableNode rootNode,
    String path, {
    bool isDirectory = true,
  }) {
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    var node = rootNode;
    for (var i = 0; i < parts.length; i++) {
      final last = i == parts.length - 1;
      final childPath = parts.sublist(0, i + 1).join('/');
      node = node.children.putIfAbsent(
        parts[i],
        () => _MutableNode(
          name: parts[i],
          path: childPath,
          isDirectory: last ? isDirectory : true,
        ),
      );
      if (last) {
        node.isDirectory = isDirectory;
      }
    }
    return node;
  }

  @override
  Future<List<String>> files({
    int maxDepth = 6,
    int maxEntries = 1200,
    int limit = 600,
  }) async {
    final walked = await _walk('', maxDepth);
    final files = <String>[];
    for (final file in walked.files) {
      if (files.length >= limit || files.length >= maxEntries) break;
      if (_skipPath(file, isDirectory: false)) continue;
      files.add(file);
    }
    files.sort();
    return files;
  }

  @override
  Future<FsCommandResult> run(
    String command, {
    String? cwd,
    Duration timeout = const Duration(seconds: 120),
  }) async {
    final directory = cwd == null || cwd.trim().isEmpty
        ? root
        : _remotePath(cwd) ?? root;
    return _exec('cd ${shQuote(directory)} && $command', timeout: timeout);
  }

  /// Rewrites an absolute remote path in tool output to a workspace path.
  String _relativeOutput(String line, String base, String relative) {
    final normalized = line.replaceAll('\\', '/');
    final trimmed = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    if (!normalized.startsWith('$trimmed/')) return normalized;
    final tail = normalized.substring(trimmed.length + 1);
    final prefix = relative == '.' ? '' : relative;
    return prefix.isEmpty ? tail : '$prefix/$tail';
  }

  @override
  Future<String> grep(
    String pattern,
    String relative, {
    int limit = 60,
    bool caseSensitive = false,
  }) async {
    final path = _remotePath(relative);
    if (path == null) return '';
    final flags = caseSensitive ? '-rInE' : '-rIniE';
    final result = await _exec(
      'grep $flags --exclude-dir=.git --exclude-dir=node_modules '
      '--binary-files=without-match -e ${shQuote(pattern)} ${shQuote(path)}',
      timeout: const Duration(seconds: 90),
    );
    if (!result.ok && result.output.trim().isEmpty) return '';
    final lines = <String>[];
    for (final raw in result.output.split('\n')) {
      final line = raw.trimRight();
      if (line.isEmpty) continue;
      final rewritten = _relativeOutput(line, path, relative);
      // grep prints `path:line:text`; add the space the local implementation
      // uses so both sides look identical to the model.
      lines.add(
        rewritten.replaceFirstMapped(
          RegExp(r'^([^:]+:\d+):(?! )'),
          (match) => '${match.group(1)}: ',
        ),
      );
      if (lines.length >= limit) break;
    }
    return lines.join('\n');
  }

  @override
  Future<List<String>> find(
    String pattern,
    String relative, {
    int limit = 200,
  }) async {
    final path = _remotePath(relative);
    if (path == null) return const [];
    final result = await _exec(
      'find ${shQuote(path)} -type f -iname ${shQuote(pattern)} '
      '! -path "*/.git/*" ! -path "*/node_modules/*"',
      timeout: const Duration(seconds: 90),
    );
    final matches = <String>[];
    for (final raw in result.output.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      matches.add(_relativeOutput(line, path, relative));
      if (matches.length >= limit) break;
    }
    matches.sort();
    return matches;
  }

  @override
  Future<void> dispose() async {}
}

class _MutableNode {
  final String name;
  final String path;
  bool isDirectory;
  final Map<String, _MutableNode> children = {};

  _MutableNode({
    required this.name,
    required this.path,
    required this.isDirectory,
  });

  WorkspaceEntry freeze() {
    final list = children.values.toList()
      ..sort((a, b) {
        if (a.isDirectory != b.isDirectory) return a.isDirectory ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return WorkspaceEntry(
      name: name,
      path: path,
      isDirectory: isDirectory,
      children: [for (final child in list) child.freeze()],
    );
  }
}

/// Builds the filesystem for a target. Falls back to local (and reports the
/// reason) when the remote pieces are incomplete, so the app stays usable.
WorkspaceFs createWorkspaceFs(
  WorkspaceTarget target, {
  String? fallbackRoot,
  List<String>? prefixOverride,
}) {
  if (target.kind == WorkspaceKind.local || target.problem != null) {
    return LocalWorkspaceFs(
      target.kind == WorkspaceKind.local ? target.root : (fallbackRoot ?? ''),
    );
  }
  return RemoteWorkspaceFs(target, prefix: prefixOverride);
}

/// Interactive shell for a remote workspace, with the workspace as the initial
/// directory. Local targets return an empty list (the panel starts the login
/// shell itself).
List<String> remoteShellCommand(WorkspaceTarget target) {
  if (!target.isRemote) return const [];
  final directory = target.root.trim().isEmpty ? '' : target.root.trim();
  final startup = directory.isEmpty
      ? 'exec sh -l'
      : 'cd ${shQuote(directory)} && exec sh -l';
  switch (target.kind) {
    case WorkspaceKind.ssh:
      return [
        'ssh',
        '-tt',
        '-o',
        'BatchMode=yes',
        '-o',
        'ConnectTimeout=10',
        target.host.trim(),
        'sh',
        '-lc',
        startup,
      ];
    case WorkspaceKind.wsl:
      return [
        'wsl',
        if (target.distro.trim().isNotEmpty) ...['-d', target.distro.trim()],
        '--',
        'sh',
        '-lc',
        startup,
      ];
    case WorkspaceKind.container:
      return [
        'docker',
        'exec',
        '-i',
        target.container.trim(),
        'sh',
        '-lc',
        startup,
      ];
    case WorkspaceKind.local:
      return const [];
  }
}

/// Distro names reported by the local `wsl.exe`, for the settings picker.
Future<List<String>> detectWslDistros() async {
  try {
    final result = await Process.run('wsl', ['-l', '-q']);
    if (result.exitCode != 0) return const [];
    return '${result.stdout}'
        .split('\n')
        .map((line) => line.replaceAll('\u0000', '').trim())
        .where((line) => line.isNotEmpty)
        .toList();
  } catch (_) {
    return const [];
  }
}

/// Running containers as `name — image`, for the settings picker.
Future<List<String>> detectContainers() async {
  try {
    final result = await Process.run('docker', [
      'ps',
      '--format',
      '{{.Names}}\t{{.Image}}',
    ]);
    if (result.exitCode != 0) return const [];
    return '${result.stdout}'
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
  } catch (_) {
    return const [];
  }
}

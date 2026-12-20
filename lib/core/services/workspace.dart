import 'dart:convert';
import 'dart:io';

import 'path_guard.dart';

/// A node in the editor's workspace tree. Paths are forward-slash relative to
/// the workspace root so they can be stored and sent across platforms.
class WorkspaceEntry {
  final String name;
  final String path;
  final bool isDirectory;
  final int size;
  final List<WorkspaceEntry> children;

  const WorkspaceEntry({
    required this.name,
    required this.path,
    required this.isDirectory,
    this.size = 0,
    this.children = const [],
  });
}

const Set<String> kWorkspaceSkipDirectories = {
  '.git',
  '.hg',
  '.svn',
  '.dart_tool',
  '.idea',
  '.gradle',
  '.antigravity',
  'node_modules',
  'build',
  'dist',
  '.next',
  'target',
  'vendor',
};

/// True when the existing portion of [path] resolves (following symbolic
/// links) inside [root]. A workspace may legitimately contain a symlink to a
/// sibling directory, but a link to `/etc` must not turn `write("link/passwd")`
/// into a write outside the project.
///
/// Returns true when nothing on the path exists yet *and* the nearest existing
/// ancestor is inside the root, so creating new nested files keeps working.
bool realPathInside(String root, String path) {
  try {
    if (!Directory(root).existsSync()) return true;
    final sep = Platform.pathSeparator;
    final realRoot = Directory(root).resolveSymbolicLinksSync();
    var probe = path;
    while (true) {
      final type = FileSystemEntity.typeSync(probe, followLinks: false);
      if (type != FileSystemEntityType.notFound) break;
      final parent = Directory(probe).parent.path;
      if (parent == probe) return false;
      probe = parent;
    }
    if (FileSystemEntity.typeSync(probe, followLinks: false) ==
        FileSystemEntityType.link) {
      // A link is resolved by the call below; a dangling link fails and is
      // refused by the catch.
    }
    final resolved = Directory(probe).resolveSymbolicLinksSync();
    final rootClean = realRoot.endsWith(sep)
        ? realRoot.substring(0, realRoot.length - 1)
        : realRoot;
    if (Platform.isWindows) {
      // Windows volumes and directories are case-insensitive; a user-typed
      // `g:\repo` must match the canonical `G:\Repo` from the filesystem.
      final left = resolved.toLowerCase();
      final base = rootClean.toLowerCase();
      return left == base || left.startsWith('$base$sep');
    }
    return resolved == rootClean ||
        resolved.startsWith('$rootClean$sep');
  } catch (_) {
    // A dangling link or a permission error: refuse rather than guess.
    return false;
  }
}

/// Joins [relative] onto [root], or returns null when the result escapes the
/// workspace (absolute paths, `..` segments, symlink escape).
String? resolveInsideWorkspace(String root, String relative) {
  if (root.trim().isEmpty) return null;
  final normalizedRoot = Directory(root).absolute.path;
  final raw = relative.trim();
  if (raw.isEmpty) return normalizedRoot;
  if (File(raw).isAbsolute ||
      raw.startsWith('/') ||
      raw.startsWith('\\') ||
      RegExp(r'^[a-zA-Z]:').hasMatch(raw)) {
    return null;
  }
  final segments = <String>[];
  for (final part in raw.replaceAll('\\', '/').split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (segments.isEmpty) return null;
      segments.removeLast();
      continue;
    }
    segments.add(part);
  }
  final sep = Platform.pathSeparator;
  final prefix = normalizedRoot.endsWith(sep)
      ? normalizedRoot
      : '$normalizedRoot$sep';
  return segments.isEmpty
      ? normalizedRoot
      : _secureCandidate(
          normalizedRoot,
    '$prefix${segments.join(sep)}',
        );
}

String? _secureCandidate(String root, String candidate) =>
    realPathInside(root, candidate) ? candidate : null;

/// Reads a text file, refusing huge or binary files. Returns a record rather
/// than throwing so the editor can show a message instead of crashing.
Future<({String? text, String? error})> readWorkspaceText(
  String root,
  String relative, {
  int maxBytes = 2 * 1024 * 1024,
}) async {
  // Linux opens the file atomically relative to the root fd (openat2 with
  // RESOLVE_BENEATH, or an O_NOFOLLOW component walk), so a symlink swapped
  // in after a path check cannot redirect the read outside the workspace.
  if (pathGuardSupported) {
    final guarded = pathGuardReadBytes(root, relative, maxBytes: maxBytes);
    if (guarded.error != null) return (text: null, error: guarded.error);
    final bytes = guarded.bytes!;
    if (_looksBinary(bytes)) return (text: null, error: 'Binary file.');
    return (text: utf8.decode(bytes, allowMalformed: true), error: null);
  }
  final path = resolveInsideWorkspace(root, relative);
  if (path == null) {
    return (text: null, error: 'Path is outside the workspace.');
  }
  final file = File(path);
  if (!await file.exists()) return (text: null, error: 'File not found.');
  final stat = await file.stat();
  if (stat.size > maxBytes) {
    return (
      text: null,
      error:
          'File is ${(stat.size / 1024 / 1024).toStringAsFixed(1)} MB; too '
          'large to open.',
    );
  }
  final bytes = await file.readAsBytes();
  if (_looksBinary(bytes)) {
    return (text: null, error: 'Binary file.');
  }
  return (text: utf8.decode(bytes, allowMalformed: true), error: null);
}

bool _looksBinary(List<int> bytes) {
  final limit = bytes.length < 8192 ? bytes.length : 8192;
  for (var i = 0; i < limit; i++) {
    if (bytes[i] == 0) return true;
  }
  return false;
}

/// Writes UTF-8 text to a workspace path. Returns null on success, or an error
/// message when the path escapes the workspace or the write fails.
Future<String?> writeWorkspaceText(
  String root,
  String relative,
  String content,
) async {
  if (pathGuardSupported) {
    return pathGuardWriteText(root, relative, content);
  }
  final path = resolveInsideWorkspace(root, relative);
  if (path == null) return 'Path is outside the workspace.';
  try {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
    return null;
  } catch (error) {
    return '$error';
  }
}

/// Builds a sorted tree for the editor sidebar. Directory reads are bounded by
/// depth, entry count and the skip list so a huge checkout cannot freeze the UI.
Future<WorkspaceEntry> buildWorkspaceTree(
  String root, {
  int maxDepth = 6,
  int maxEntries = 1200,
}) async {
  final normalizedRoot = Directory(root).absolute.path;
  var seen = 0;

  WorkspaceEntry walk(String absolute, String relative, int depth) {
    final directory = Directory(absolute);
    List<FileSystemEntity> entries;
    try {
      entries = directory.listSync(followLinks: false);
    } catch (_) {
      entries = const [];
    }
    final visible =
        entries.where((entry) {
          final name = _basename(entry.path);
          if (entry is Directory && kWorkspaceSkipDirectories.contains(name)) {
            return false;
          }
          return true;
        }).toList()..sort((a, b) {
          final aDir = a is Directory;
          final bDir = b is Directory;
          if (aDir != bDir) return aDir ? -1 : 1;
          return _basename(
            a.path,
          ).toLowerCase().compareTo(_basename(b.path).toLowerCase());
        });

    final children = <WorkspaceEntry>[];
    for (final entry in visible) {
      if (seen >= maxEntries) break;
      seen++;
      final name = _basename(entry.path);
      final childRelative = relative.isEmpty ? name : '$relative/$name';
      if (entry is Directory) {
        if (depth >= maxDepth) {
          children.add(
            WorkspaceEntry(name: name, path: childRelative, isDirectory: true),
          );
        } else {
          children.add(walk(entry.path, childRelative, depth + 1));
        }
      } else {
        var size = 0;
        try {
          size = entry.statSync().size;
        } catch (_) {}
        children.add(
          WorkspaceEntry(
            name: name,
            path: childRelative,
            isDirectory: false,
            size: size,
          ),
        );
      }
    }
    return WorkspaceEntry(
      name: relative.isEmpty ? _basename(normalizedRoot) : _basename(absolute),
      path: relative,
      isDirectory: true,
      children: children,
    );
  }

  return walk(normalizedRoot, '', 0);
}

Future<List<String>> listWorkspaceFiles(
  String root, {
  int maxDepth = 6,
  int maxEntries = 1200,
  int limit = 600,
}) async {
  if (root.trim().isEmpty) return const [];
  final tree = await buildWorkspaceTree(
    root,
    maxDepth: maxDepth,
    maxEntries: maxEntries,
  );
  final files = <String>[];
  void walk(WorkspaceEntry entry) {
    if (files.length >= limit) return;
    for (final child in entry.children) {
      if (files.length >= limit) return;
      if (child.isDirectory) {
        walk(child);
      } else if (child.path.isNotEmpty) {
        files.add(child.path);
      }
    }
  }

  walk(tree);
  return files;
}

String _basename(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  return index < 0 ? normalized : normalized.substring(index + 1);
}

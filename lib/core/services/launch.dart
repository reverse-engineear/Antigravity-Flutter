/// Command-line entry points, so a desktop launcher or another process can
/// open a folder or jump to a file the way an IDE's `--goto` does.
class LaunchRequest {
  final String? workspace;
  final String? file;
  final int line;
  final int column;
  final String? url;

  const LaunchRequest({
    this.workspace,
    this.file,
    this.line = 0,
    this.column = 0,
    this.url,
  });

  bool get isEmpty =>
      (workspace == null || workspace!.trim().isEmpty) &&
      (file == null || file!.trim().isEmpty) &&
      (url == null || url!.trim().isEmpty);

  static const String usage = '''
Antigravity

Usage: antigravity [options] [path]

  path                  Folder to open, file.dart[:line[:column]] to jump to,
                        or an http(s) URL to open in the browser
  -w, --workspace DIR   Open DIR as the workspace
  -g, --goto FILE       Open FILE and put the caret on its first line
      --goto FILE:LINE[:COL]
  -h, --help            Show this message

Paths are relative to the current directory. A bare file makes its folder the
workspace.''';
}

/// Splits `path:line:column` the way editors do, without mistaking a Windows
/// drive (`C:\src\a.dart`) for a position.
({String path, int line, int column}) splitGotoTarget(String value) {
  final match = RegExp(r'^(.*?):(\d+)(?::(\d+))?$').firstMatch(value);
  if (match == null) return (path: value, line: 0, column: 0);
  final path = match.group(1) ?? value;
  if (RegExp(r'^[a-zA-Z]$').hasMatch(path)) {
    return (path: value, line: 0, column: 0);
  }
  return (
    path: path,
    line: int.tryParse(match.group(2) ?? '') ?? 0,
    column: int.tryParse(match.group(3) ?? '') ?? 0,
  );
}

bool _looksLikeFile(String value) {
  final name = value.replaceAll('\\', '/').split('/').last;
  return name.contains('.') && !name.startsWith('.');
}

/// Parses the process arguments. Unknown flags are ignored so a wrapper can add
/// its own without breaking startup.
LaunchRequest parseLaunchArgs(List<String> args) {
  String? workspace;
  String? file;
  String? url;
  var line = 0;
  var column = 0;

  void takeTarget(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty) {
      url = value.trim();
      return;
    }
    if (_looksLikeFile(value) || RegExp(r':\d+').hasMatch(value)) {
      final target = splitGotoTarget(value);
      file = target.path;
      line = target.line;
      column = target.column;
    } else {
      workspace = value;
    }
  }

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    String? valueAfter(String flag) =>
        arg == flag && i + 1 < args.length ? args[++i] : null;
    if (arg.startsWith('--workspace=')) {
      workspace = arg.substring('--workspace='.length);
      continue;
    }
    final workspaceValue = valueAfter('--workspace') ?? valueAfter('-w');
    if (workspaceValue != null) {
      workspace = workspaceValue;
      continue;
    }
    if (arg.startsWith('--goto=')) {
      final target = splitGotoTarget(arg.substring('--goto='.length));
      file = target.path;
      line = target.line;
      column = target.column;
      continue;
    }
    final gotoValue = valueAfter('--goto') ?? valueAfter('-g');
    if (gotoValue != null) {
      final target = splitGotoTarget(gotoValue);
      file = target.path;
      line = target.line;
      column = target.column;
      continue;
    }
    if (arg == '--help' || arg == '-h' || arg.startsWith('--')) continue;
    takeTarget(arg);
  }

  return LaunchRequest(
    workspace: workspace,
    file: file,
    line: line,
    column: column,
    url: url,
  );
}

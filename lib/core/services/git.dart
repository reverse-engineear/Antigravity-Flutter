import 'dart:convert';
import 'dart:io';

import 'workspace_fs.dart';

/// One changed path as reported by `git status --porcelain`.
class GitChange {
  final String path;
  final String indexStatus;
  final String worktreeStatus;

  const GitChange({
    required this.path,
    required this.indexStatus,
    required this.worktreeStatus,
  });

  /// Staged changes have a non-space index column (and are not untracked).
  bool get staged => indexStatus != ' ' && indexStatus != '?';

  bool get untracked => indexStatus == '?' || worktreeStatus == '?';

  bool get conflicted =>
      indexStatus == 'U' ||
      worktreeStatus == 'U' ||
      (indexStatus == 'A' && worktreeStatus == 'A') ||
      (indexStatus == 'D' && worktreeStatus == 'D');

  String get label {
    if (untracked) return 'U';
    if (conflicted) return '!';
    final code =
        worktreeStatus.trim().isNotEmpty ? worktreeStatus : indexStatus;
    return code.isEmpty ? 'M' : code;
  }

  String get description => switch (label) {
        'A' => 'added',
        'D' => 'deleted',
        'R' => 'renamed',
        'C' => 'copied',
        '?' || 'U' => 'untracked',
        '!' => 'conflict',
        _ => 'modified',
      };
}

class GitStatus {
  final bool isRepo;
  final String branch;
  final bool ahead;
  final bool behind;
  final List<String> branches;
  final List<GitChange> changes;
  final String? error;

  const GitStatus({
    this.isRepo = false,
    this.branch = '',
    this.ahead = false,
    this.behind = false,
    this.branches = const [],
    this.changes = const [],
    this.error,
  });

  List<GitChange> get stagedChanges =>
      changes.where((change) => change.staged).toList();

  List<GitChange> get unstagedChanges =>
      changes.where((change) => !change.staged).toList();
}

class GitResult {
  final bool ok;
  final String output;

  const GitResult(this.ok, this.output);
}

Future<({int code, String out, String err})> _git(
  String workspace,
  List<String> args, {
  Duration timeout = const Duration(seconds: 20),
  WorkspaceFs? fs,
}) async {
  if (fs != null) {
    // Remote checkouts run git through the launcher shell; stdout and stderr
    // are merged by the transport, so the failing output lands in `err`.
    final command = 'git ${args.map(shQuote).join(' ')}';
    final result = await fs.run(command, timeout: timeout);
    final text = result.output.trimRight();
    return (
      code: result.exitCode,
      out: result.exitCode == 0 ? text : '',
      err: result.exitCode == 0 ? '' : text,
    );
  }
  final result = await Process.run(
    'git',
    args,
    workingDirectory: workspace,
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  ).timeout(timeout);
  return (
    code: result.exitCode,
    out: (result.stdout as String).trimRight(),
    err: (result.stderr as String).trimRight(),
  );
}

/// Reads branch, ahead/behind and the porcelain change list. Returns a
/// non-repo status (with an error) instead of throwing when git is missing or
/// the workspace is not a repository.
Future<GitStatus> readGitStatus(
  String workspace, {
  WorkspaceFs? fs,
}) async {
  final root = workspace.trim();
  if (root.isEmpty) {
    return const GitStatus(error: 'No workspace configured.');
  }
  if (fs == null && !await Directory(root).exists()) {
    return const GitStatus(error: 'Workspace directory does not exist.');
  }
  try {
    final top = await _git(
      root,
      ['rev-parse', '--show-toplevel'],
      fs: fs,
    );
    if (top.code != 0) {
      return const GitStatus(isRepo: false, error: 'Not a git repository.');
    }
    final status = await _git(
      root,
      ['status', '--porcelain=v1', '--branch', '--untracked-files=all'],
      fs: fs,
    );
    if (status.code != 0) {
      return GitStatus(
          error: status.err.isEmpty ? 'git status failed.' : status.err);
    }

    var branch = '';
    var ahead = false;
    var behind = false;
    final changes = <GitChange>[];
    for (final line in const LineSplitter().convert(status.out)) {
      if (line.startsWith('## ')) {
        final header = line.substring(3);
        final tracking = header.split('...').first.trim();
        branch = tracking.replaceFirst('No commits yet on ', '').trim();
        ahead = RegExp(r'ahead \d+').hasMatch(header);
        behind = RegExp(r'behind \d+').hasMatch(header);
        continue;
      }
      if (line.length < 4) continue;
      final index = line.substring(0, 1);
      final worktree = line.substring(1, 2);
      var path = line.substring(3);
      // Renames/copies render as "old -> new"; keep the new path.
      final arrow = path.indexOf(' -> ');
      if (arrow >= 0) path = path.substring(arrow + 4);
      changes.add(
        GitChange(
          path: path,
          indexStatus: index,
          worktreeStatus: worktree,
        ),
      );
    }

    final branchList =
        await _git(
          root,
          ['branch', '--format=%(refname:short)'],
          fs: fs,
        );
    final branches = branchList.code == 0
        ? const LineSplitter()
            .convert(branchList.out)
            .where((name) => name.trim().isNotEmpty)
            .map((name) => name.trim())
            .toList()
        : <String>[];

    return GitStatus(
      isRepo: true,
      branch: branch,
      ahead: ahead,
      behind: behind,
      branches: branches,
      changes: changes,
    );
  } on ProcessException {
    return const GitStatus(
      error: 'git is not installed or not on PATH.',
    );
  } catch (error) {
    return GitStatus(error: '$error');
  }
}

/// Unified diff for one path. `staged` shows the index diff; otherwise the
/// worktree diff (falling back to a synthetic diff for untracked files).
/// Added/removed line counts per path, for the review list. Combines the
/// staged and unstaged diffs so a file shows its full change size.
Future<Map<String, ({int added, int removed})>> readGitNumstat(
  String workspace, {
  WorkspaceFs? fs,
}) async {
  final counts = <String, ({int added, int removed})>{};
  void add(String path, int a, int r) {
    final previous = counts[path];
    counts[path] = previous == null
        ? (added: a, removed: r)
        : (added: previous.added + a, removed: previous.removed + r);
  }

  for (final args in [
    ['diff', '--numstat'],
    ['diff', '--cached', '--numstat'],
  ]) {
    try {
      final result = await _git(workspace, args, fs: fs);
      if (result.code != 0) continue;
      for (final line in const LineSplitter().convert(result.out)) {
        final parts = line.split('\t');
        if (parts.length < 3) continue;
        final added = int.tryParse(parts[0]);
        final removed = int.tryParse(parts[1]);
        if (added == null || removed == null) continue; // binary
        add(parts[2], added, removed);
      }
    } catch (_) {
      // No git, no counts; the list still works.
    }
  }
  return counts;
}

Future<GitResult> readGitDiff(
  String workspace,
  String path, {
  bool staged = false,
  WorkspaceFs? fs,
}) async {
  try {
    final args =
        staged ? ['diff', '--cached', '--', path] : ['diff', '--', path];
    final result = await _git(workspace, args, fs: fs);
    if (result.out.isNotEmpty) return GitResult(result.code == 0, result.out);
    if (!staged) {
      String? content;
      if (fs != null) {
        content = (await fs.read(path)).text;
      } else {
        final file = File('$workspace/$path');
        if (await file.exists()) content = await file.readAsString();
      }
      if (content != null) {
        if (content.length <= 512 * 1024) {
          final lines = const LineSplitter().convert(content);
          return GitResult(
            true,
            [
              'diff --git a/$path b/$path',
              'new file mode 100644',
              '--- /dev/null',
              '+++ b/$path',
              '@@ -0,0 +1,${lines.length} @@',
              for (final line in lines) '+$line',
            ].join('\n'),
          );
        }
      }
    }
    return const GitResult(true, '');
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> stagePath(
  String workspace,
  String path, {
  WorkspaceFs? fs,
}) async {
  try {
    final result = await _git(workspace, ['add', '--', path], fs: fs);
    return GitResult(
        result.code == 0, result.err.isEmpty ? result.out : result.err);
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> initRepository(
  String workspace, {
  WorkspaceFs? fs,
}) async {
  try {
    final result = await _git(workspace, ['init'], fs: fs);
    return GitResult(
        result.code == 0, result.err.isEmpty ? result.out : result.err);
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> stageAll(
  String workspace, {
  WorkspaceFs? fs,
}) async {
  try {
    final result = await _git(workspace, ['add', '-A'], fs: fs);
    return GitResult(
        result.code == 0, result.err.isEmpty ? result.out : result.err);
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> unstageAll(
  String workspace, {
  WorkspaceFs? fs,
}) async {
  try {
    final result = await _git(workspace, ['reset'], fs: fs);
    return GitResult(
        result.code == 0, result.err.isEmpty ? result.out : result.err);
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> unstagePath(
  String workspace,
  String path, {
  WorkspaceFs? fs,
}) async {
  try {
    final result =
        await _git(workspace, ['reset', 'HEAD', '--', path], fs: fs);
    // A repo with no commits cannot reset from HEAD; fall back to rm --cached.
    if (result.code != 0) {
      final fallback =
          await _git(workspace, ['rm', '--cached', '--', path], fs: fs);
      return GitResult(
        fallback.code == 0,
        fallback.err.isEmpty ? fallback.out : fallback.err,
      );
    }
    return GitResult(true, result.err.isEmpty ? result.out : result.err);
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> commitChanges(
  String workspace,
  String message, {
  WorkspaceFs? fs,
}) async {
  if (message.trim().isEmpty) {
    return const GitResult(false, 'Write a commit message first.');
  }
  try {
    final result =
        await _git(workspace, ['commit', '-m', message.trim()], fs: fs);
    final text = result.code == 0 ? result.out : result.err;
    return GitResult(result.code == 0, text);
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> switchBranch(
  String workspace,
  String branch, {
  WorkspaceFs? fs,
}) async {
  try {
    final result = await _git(workspace, ['checkout', branch], fs: fs);
    final text = result.code == 0 ? result.out : result.err;
    return GitResult(result.code == 0, text);
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> createBranch(
  String workspace,
  String branch, {
  WorkspaceFs? fs,
}) async {
  if (branch.trim().isEmpty) {
    return const GitResult(false, 'Enter a branch name.');
  }
  try {
    final result =
        await _git(workspace, ['checkout', '-b', branch.trim()], fs: fs);
    final text = result.code == 0 ? result.out : result.err;
    return GitResult(result.code == 0, text);
  } catch (error) {
    return GitResult(false, '$error');
  }
}

class GitCommit {
  final String hash;
  final String author;
  final String relativeDate;
  final String subject;

  const GitCommit(this.hash, this.author, this.relativeDate, this.subject);

  String get short => hash.length > 7 ? hash.substring(0, 7) : hash;
}

/// History for the History panel: newest first, one line per commit.
Future<List<GitCommit>> readGitLog(
  String workspace, {
  int limit = 60,
  String? path,
  WorkspaceFs? fs,
}) async {
  try {
    final result = await _git(workspace, [
      'log',
      '--max-count=$limit',
      '--pretty=format:%H%x1f%an%x1f%ar%x1f%s',
      if (path != null && path.isNotEmpty) '--',
      if (path != null && path.isNotEmpty) path,
    ], fs: fs);
    if (result.code != 0) return const [];
    return [
      for (final line in result.out.split('\n'))
        if (line.split('\x1f').length >= 4)
          GitCommit(
            line.split('\x1f')[0],
            line.split('\x1f')[1],
            line.split('\x1f')[2],
            line.split('\x1f')[3],
          ),
    ];
  } catch (_) {
    return const [];
  }
}

/// `git blame` for one file, one entry per source line.
Future<GitResult> readGitBlame(
  String workspace,
  String path, {
  WorkspaceFs? fs,
}) async {
  try {
    final result =
        await _git(workspace, ['blame', '--date=short', path], fs: fs);
    return GitResult(
      result.code == 0,
      result.code == 0 ? result.out : result.err,
    );
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<List<String>> readGitBranches(
  String workspace, {
  WorkspaceFs? fs,
}) async {
  try {
    final result = await _git(
      workspace,
      ['branch', '--format=%(refname:short)'],
      fs: fs,
    );
    if (result.code != 0) return const [];
    return result.out
        .split('\n')
        .map((line) => line.replaceAll('*', '').trim())
        .where((line) => line.isNotEmpty)
        .toList();
  } catch (_) {
    return const [];
  }
}

Future<GitResult> pushBranch(
  String workspace, {
  bool setUpstream = false,
  WorkspaceFs? fs,
}) async {
  try {
    final branch = await _git(
      workspace,
      ['rev-parse', '--abbrev-ref', 'HEAD'],
      fs: fs,
    );
    final name = branch.out.trim();
    final args = setUpstream && name.isNotEmpty
        ? ['push', '-u', 'origin', name]
        : ['push'];
    final result = await _git(
      workspace,
      args,
      timeout: const Duration(minutes: 2),
      fs: fs,
    );
    return GitResult(
      result.code == 0,
      result.code == 0 ? result.out : result.err,
    );
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> pullBranch(
  String workspace, {
  WorkspaceFs? fs,
}) async {
  try {
    final result = await _git(
      workspace,
      ['pull', '--ff-only'],
      timeout: const Duration(minutes: 2),
      fs: fs,
    );
    return GitResult(
      result.code == 0,
      result.code == 0 ? result.out : result.err,
    );
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> fetchRemote(
  String workspace, {
  WorkspaceFs? fs,
}) async {
  try {
    final result = await _git(
      workspace,
      ['fetch', '--prune'],
      timeout: const Duration(minutes: 2),
      fs: fs,
    );
    return GitResult(
      result.code == 0,
      result.code == 0 ? result.out : result.err,
    );
  } catch (error) {
    return GitResult(false, '$error');
  }
}

/// Patch and stat for one commit, shown when a history row is opened.
Future<GitResult> readCommitDetail(
  String workspace,
  String hash, {
  WorkspaceFs? fs,
}) async {
  try {
    final result = await _git(workspace, [
      'show',
      '--stat',
      '--patch',
      '--no-color',
      hash,
    ], fs: fs);
    return GitResult(
      result.code == 0,
      result.code == 0 ? result.out : result.err,
    );
  } catch (error) {
    return GitResult(false, '$error');
  }
}

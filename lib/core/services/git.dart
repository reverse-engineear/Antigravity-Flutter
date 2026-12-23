import 'dart:convert';
import 'dart:io';

import 'git_auth.dart';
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
    final code = worktreeStatus.trim().isNotEmpty
        ? worktreeStatus
        : indexStatus;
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
  Map<String, String>? environment,
}) async {
  final shellFs = fs != null && !(Platform.isWindows && fs is LocalWorkspaceFs)
      ? fs
      : null;
  if (shellFs != null) {
    // Remote checkouts run git through the launcher shell; stdout and stderr
    // are merged by the transport, so the failing output lands in `err`.
    // Local Windows workspaces spawn git directly below: cmd.exe expands `%`
    // in arguments (for example git's `--pretty=format:%H`), which corrupts
    // log formatting even inside double quotes.
    final prefix = environment == null || environment.isEmpty
        ? ''
        : '${environment.entries.map((entry) => '${entry.key}=${shQuote(entry.value)}').join(' ')} ';
    final command = '${prefix}git ${args.map(shQuote).join(' ')}';
    final result = await shellFs.run(command, timeout: timeout);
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
    environment: environment == null
        ? null
        : {...Platform.environment, ...environment},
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
Future<GitStatus> readGitStatus(String workspace, {WorkspaceFs? fs}) async {
  final root = workspace.trim();
  if (root.isEmpty) {
    return const GitStatus(error: 'No workspace configured.');
  }
  if (fs == null && !await Directory(root).exists()) {
    return const GitStatus(error: 'Workspace directory does not exist.');
  }
  try {
    final top = await _git(root, ['rev-parse', '--show-toplevel'], fs: fs);
    if (top.code != 0) {
      return const GitStatus(isRepo: false, error: 'Not a git repository.');
    }
    final status = await _git(root, [
      'status',
      '--porcelain=v1',
      '--branch',
      '--untracked-files=all',
    ], fs: fs);
    if (status.code != 0) {
      return GitStatus(
        error: status.err.isEmpty ? 'git status failed.' : status.err,
      );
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
        GitChange(path: path, indexStatus: index, worktreeStatus: worktree),
      );
    }

    final branchList = await _git(root, [
      'branch',
      '--format=%(refname:short)',
    ], fs: fs);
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
    return const GitStatus(error: 'git is not installed or not on PATH.');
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
    final args = staged
        ? ['diff', '--cached', '--', path]
        : ['diff', '--', path];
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
      result.code == 0,
      result.err.isEmpty ? result.out : result.err,
    );
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> initRepository(String workspace, {WorkspaceFs? fs}) async {
  try {
    final result = await _git(workspace, ['init'], fs: fs);
    return GitResult(
      result.code == 0,
      result.err.isEmpty ? result.out : result.err,
    );
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> stageAll(String workspace, {WorkspaceFs? fs}) async {
  try {
    final result = await _git(workspace, ['add', '-A'], fs: fs);
    return GitResult(
      result.code == 0,
      result.err.isEmpty ? result.out : result.err,
    );
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> unstageAll(String workspace, {WorkspaceFs? fs}) async {
  try {
    final result = await _git(workspace, ['reset'], fs: fs);
    return GitResult(
      result.code == 0,
      result.err.isEmpty ? result.out : result.err,
    );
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
    final result = await _git(workspace, ['reset', 'HEAD', '--', path], fs: fs);
    // A repo with no commits cannot reset from HEAD; fall back to rm --cached.
    if (result.code != 0) {
      final fallback = await _git(workspace, [
        'rm',
        '--cached',
        '--',
        path,
      ], fs: fs);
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
    final result = await _git(workspace, [
      'commit',
      '-m',
      message.trim(),
    ], fs: fs);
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
    final result = await _git(workspace, [
      'checkout',
      '-b',
      branch.trim(),
    ], fs: fs);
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
    final result = await _git(workspace, [
      'blame',
      '--date=short',
      path,
    ], fs: fs);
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
    final result = await _git(workspace, [
      'branch',
      '--format=%(refname:short)',
    ], fs: fs);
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
  GitAuth? auth,
}) async {
  try {
    final gitAuth = auth?.hasToken == true ? auth : null;
    if (gitAuth != null && fs != null) {
      return const GitResult(
        false,
        'Stored HTTPS tokens are injected into local git processes only. For '
        'a remote workspace, configure the credential helper on the host or '
        'use an SSH remote.',
      );
    }
    final branch = await _git(workspace, [
      'rev-parse',
      '--abbrev-ref',
      'HEAD',
    ], fs: fs);
    final name = branch.out.trim();
    final args = setUpstream && name.isNotEmpty
        ? ['push', '-u', 'origin', name]
        : ['push'];
    final result = await _git(
      workspace,
      gitAuth?.prependTo(args) ?? args,
      timeout: const Duration(minutes: 2),
      fs: fs,
      environment: gitAuth?.environment ?? const {'GIT_TERMINAL_PROMPT': '0'},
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
  GitAuth? auth,
}) async {
  try {
    final gitAuth = auth?.hasToken == true ? auth : null;
    if (gitAuth != null && fs != null) {
      return const GitResult(
        false,
        'Stored HTTPS tokens are injected into local git processes only. For '
        'a remote workspace, configure the credential helper on the host.',
      );
    }
    final result = await _git(
      workspace,
      gitAuth?.prependTo(['pull', '--ff-only']) ?? ['pull', '--ff-only'],
      timeout: const Duration(minutes: 2),
      fs: fs,
      environment: gitAuth?.environment ?? const {'GIT_TERMINAL_PROMPT': '0'},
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
  GitAuth? auth,
}) async {
  try {
    final gitAuth = auth?.hasToken == true ? auth : null;
    if (gitAuth != null && fs != null) {
      return const GitResult(
        false,
        'Stored HTTPS tokens are injected into local git processes only. For '
        'a remote workspace, configure the credential helper on the host.',
      );
    }
    final result = await _git(
      workspace,
      gitAuth?.prependTo(['fetch', '--prune']) ?? ['fetch', '--prune'],
      timeout: const Duration(minutes: 2),
      fs: fs,
      environment: gitAuth?.environment ?? const {'GIT_TERMINAL_PROMPT': '0'},
    );
    return GitResult(
      result.code == 0,
      result.code == 0 ? result.out : result.err,
    );
  } catch (error) {
    return GitResult(false, '$error');
  }
}

/// The `origin` URL, classified for authentication guidance.
Future<GitRemote?> readGitRemote(String workspace, {WorkspaceFs? fs}) async {
  if (workspace.trim().isEmpty) return null;
  try {
    final result = await _git(workspace, [
      'remote',
      'get-url',
      'origin',
    ], fs: fs);
    if (result.code != 0) return null;
    return parseGitRemote(result.out.trim());
  } catch (_) {
    return null;
  }
}

/// Patch and stat for one commit/// Patch and stat for one commit, shown when a history row is opened.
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

// ---------------------------------------------------------------------------
// Merge / rebase / conflict state
// ---------------------------------------------------------------------------

/// A paused multi-step git operation. While one is active, a conflict list and
/// *Continue*/*Abort* actions replace the ordinary commit box in the panel.
enum GitOperation { none, merge, rebase, cherryPick, revert }

String gitOperationLabel(GitOperation operation) => switch (operation) {
  GitOperation.merge => 'Merging',
  GitOperation.rebase => 'Rebasing',
  GitOperation.cherryPick => 'Cherry-picking',
  GitOperation.revert => 'Reverting',
  GitOperation.none => '',
};

/// Detects an in-progress merge/rebase/cherry-pick/revert by checking the ref
/// files git leaves in the repository. `rev-parse --verify -q` exits non-zero
/// when the marker is absent, so no filesystem probing is needed.
Future<GitOperation> readGitOperation(
  String workspace, {
  WorkspaceFs? fs,
}) async {
  if (workspace.trim().isEmpty) return GitOperation.none;
  // A rebase leaves REBASE_HEAD behind after it finishes (git only removes
  // the state directory), so the directory is the reliable marker there.
  for (final directory in const ['rebase-merge', 'rebase-apply']) {
    try {
      final result = await _git(workspace, [
        'rev-parse',
        '--git-path',
        directory,
      ], fs: fs);
      if (result.code != 0) continue;
      final path = result.out.trim();
      if (path.isNotEmpty && await _gitPathExists(workspace, path, fs: fs)) {
        return GitOperation.rebase;
      }
    } catch (_) {
      return GitOperation.none;
    }
  }
  const markers = [
    (GitOperation.merge, 'MERGE_HEAD'),
    (GitOperation.cherryPick, 'CHERRY_PICK_HEAD'),
    (GitOperation.revert, 'REVERT_HEAD'),
  ];
  for (final (operation, ref) in markers) {
    try {
      final result = await _git(workspace, [
        'rev-parse',
        '--verify',
        '-q',
        ref,
      ], fs: fs);
      if (result.code == 0 && result.out.trim().isNotEmpty) return operation;
    } catch (_) {
      // A missing git binary or a broken repository behaves like "no
      // operation"; the status read reports the real error.
      return GitOperation.none;
    }
  }
  return GitOperation.none;
}

/// `git rev-parse --git-path` returns a path relative to the workspace for a
/// normal checkout and an absolute one for a linked worktree.
Future<bool> _gitPathExists(
  String workspace,
  String path, {
  WorkspaceFs? fs,
}) async {
  if (path.startsWith('/')) {
    if (fs != null) return false;
    return File(path).existsSync() || Directory(path).existsSync();
  }
  if (fs != null) return fs.exists(path);
  return File('$workspace/$path').existsSync() ||
      Directory('$workspace/$path').existsSync();
}

Future<GitResult> _gitResult(
  String workspace,
  List<String> args, {
  WorkspaceFs? fs,
  Map<String, String>? environment,
  Duration timeout = const Duration(seconds: 60),
}) async {
  try {
    final result = await _git(
      workspace,
      args,
      fs: fs,
      environment: environment,
      timeout: timeout,
    );
    return GitResult(
      result.code == 0,
      result.code == 0 ? result.out : result.err,
    );
  } catch (error) {
    return GitResult(false, '$error');
  }
}

Future<GitResult> mergeBranch(
  String workspace,
  String branch, {
  WorkspaceFs? fs,
}) {
  if (branch.trim().isEmpty) {
    return Future.value(const GitResult(false, 'Choose a branch to merge.'));
  }
  return _gitResult(
    workspace,
    ['merge', '--no-edit', branch.trim()],
    fs: fs,
    environment: const {'GIT_EDITOR': 'true'},
    timeout: const Duration(minutes: 2),
  );
}

Future<GitResult> rebaseBranch(
  String workspace,
  String branch, {
  WorkspaceFs? fs,
}) {
  if (branch.trim().isEmpty) {
    return Future.value(
      const GitResult(false, 'Choose a branch to rebase onto.'),
    );
  }
  return _gitResult(
    workspace,
    ['rebase', branch.trim()],
    fs: fs,
    environment: const {'GIT_SEQUENCE_EDITOR': 'true'},
    timeout: const Duration(minutes: 2),
  );
}

Future<GitResult> abortMerge(String workspace, {WorkspaceFs? fs}) =>
    _gitResult(workspace, ['merge', '--abort'], fs: fs);

Future<GitResult> abortRebase(String workspace, {WorkspaceFs? fs}) =>
    _gitResult(workspace, ['rebase', '--abort'], fs: fs);

/// Continues a rebase after the conflicts are staged. `GIT_EDITOR=true` keeps
/// git from opening an editor inside a GUI process; the commit message is the
/// one git already prepared.
Future<GitResult> continueRebase(String workspace, {WorkspaceFs? fs}) =>
    _gitResult(
      workspace,
      ['rebase', '--continue'],
      fs: fs,
      environment: const {'GIT_EDITOR': 'true', 'GIT_SEQUENCE_EDITOR': 'true'},
      timeout: const Duration(minutes: 2),
    );

/// Why a checkout is conflicted, in words the user can act on.
String gitConflictDescription(String indexStatus, String worktreeStatus) {
  if (indexStatus == 'A' && worktreeStatus == 'A') {
    return 'both sides added this path';
  }
  if (indexStatus == 'D' && worktreeStatus == 'D') {
    return 'both sides deleted this path';
  }
  if (indexStatus == 'U' || worktreeStatus == 'U') {
    if (indexStatus == 'U' && worktreeStatus == 'D') {
      return 'deleted by them, modified by us';
    }
    if (indexStatus == 'D' && worktreeStatus == 'U') {
      return 'deleted by us, modified by them';
    }
    return 'both sides changed this path';
  }
  return 'conflict';
}

/// Resolves one conflicted path by taking a whole side. This is a deliberate,
/// explicit choice: it discards the other side of that file only.
Future<GitResult> resolveConflict(
  String workspace,
  String path, {
  required bool ours,
  WorkspaceFs? fs,
    }) => _gitResult(workspace, [
  'checkout',
  ours ? '--ours' : '--theirs',
  '--',
  path,
], fs: fs);

/// Marks a hand-edited conflict as resolved by staging it.
Future<GitResult> markConflictResolved(
  String workspace,
  String path, {
  WorkspaceFs? fs,
    }) => _gitResult(workspace, ['add', '--', path], fs: fs);

/// A conflicted file's text (markers included) for the resolution dialog.
Future<String?> readConflictText(
  String workspace,
  String path, {
  WorkspaceFs? fs,
  int maxBytes = 256 * 1024,
}) async {
  try {
    if (fs != null) {
      final text = await fs.read(path, maxBytes: maxBytes);
      return text.text;
    }
    final file = File('$workspace/$path');
    if (!await file.exists()) return null;
    final raw = await file.readAsString();
    return raw.length > maxBytes ? raw.substring(0, maxBytes) : raw;
  } catch (_) {
    return null;
  }
}

// ---------------------------------------------------------------------------
// Stash
// ---------------------------------------------------------------------------

class GitStash {
  final int index;
  final String ref;
  final String message;

  const GitStash({
    required this.index,
    required this.ref,
    required this.message,
  });

  /// The branch recorded in the default `WIP on <branch>: ...` message.
  String get branch {
    final match = RegExp(r'^(?:WIP on|On) ([^:]+):').firstMatch(message);
    return match?.group(1)?.trim() ?? '';
  }
}

/// Parses `git stash list --format=%gd%x09%gs` output.
List<GitStash> parseGitStashes(String raw) {
  final result = <GitStash>[];
  for (final line in const LineSplitter().convert(raw)) {
    if (line.trim().isEmpty) continue;
    final split = line.indexOf('\t');
    final ref = split < 0 ? line.trim() : line.substring(0, split).trim();
    final message = split < 0 ? '' : line.substring(split + 1).trim();
    final match = RegExp(r'stash@\{(\d+)\}').firstMatch(ref);
    final index = int.tryParse(match?.group(1) ?? '') ?? result.length;
    result.add(GitStash(index: index, ref: ref, message: message));
  }
  return result;
}

Future<List<GitStash>> readGitStashes(
  String workspace, {
  WorkspaceFs? fs,
}) async {
  try {
    final result = await _git(workspace, [
      'stash',
      'list',
      '--format=%gd%x09%gs',
    ], fs: fs);
    if (result.code != 0) return const [];
    return parseGitStashes(result.out);
  } catch (_) {
    return const [];
  }
}

Future<GitResult> stashSave(
  String workspace, {
  String message = '',
  WorkspaceFs? fs,
    }) => _gitResult(workspace, [
  'stash',
  'push',
  if (message.trim().isNotEmpty) ...['-m', message.trim()],
], fs: fs);

Future<GitResult> stashPop(String workspace, String ref, {WorkspaceFs? fs}) =>
    _gitResult(workspace, ['stash', 'pop', ref], fs: fs);

Future<GitResult> stashApply(String workspace, String ref, {WorkspaceFs? fs}) =>
    _gitResult(workspace, ['stash', 'apply', ref], fs: fs);

Future<GitResult> stashDrop(String workspace, String ref, {WorkspaceFs? fs}) =>
    _gitResult(workspace, ['stash', 'drop', ref], fs: fs);

// ---------------------------------------------------------------------------
// Tags
// ---------------------------------------------------------------------------

class GitTag {
  final String name;
  final String commit;
  final String date;

  const GitTag({required this.name, this.commit = '', this.date = ''});
}

List<GitTag> parseGitTags(String raw) {
  final tags = <GitTag>[];
  for (final line in const LineSplitter().convert(raw)) {
    final parts = line.split('\t');
    if (parts.isEmpty || parts.first.trim().isEmpty) continue;
    tags.add(
      GitTag(
        name: parts[0].trim(),
        commit: parts.length > 1 ? parts[1].trim() : '',
        date: parts.length > 2 ? parts[2].trim() : '',
      ),
    );
  }
  return tags;
}

Future<List<GitTag>> readGitTags(String workspace, {WorkspaceFs? fs}) async {
  try {
    final result = await _git(workspace, [
      'tag',
      '--sort=-creatordate',
      '--format=%(refname:short)%09%(objectname:short)%09%(creatordate:short)',
    ], fs: fs);
    if (result.code != 0) return const [];
    return parseGitTags(result.out);
  } catch (_) {
    return const [];
  }
}

Future<GitResult> createTag(
  String workspace,
  String name, {
  String commit = '',
  String message = '',
  WorkspaceFs? fs,
}) {
  final tag = name.trim();
  if (tag.isEmpty) {
    return Future.value(const GitResult(false, 'Enter a tag name.'));
  }
  if (tag.startsWith('-')) {
    return Future.value(
      const GitResult(false, 'A tag name cannot start with “-”.'),
    );
  }
  final target = commit.trim();
  return _gitResult(workspace, [
    'tag',
    if (message.trim().isNotEmpty) ...['-a', '-m', message.trim()],
    tag,
    if (target.isNotEmpty) target,
  ], fs: fs);
}

Future<GitResult> deleteTag(String workspace, String name, {WorkspaceFs? fs}) =>
    _gitResult(workspace, ['tag', '-d', name], fs: fs);

// ---------------------------------------------------------------------------
// Worktrees
// ---------------------------------------------------------------------------

class GitWorktree {
  final String path;
  final String head;
  final String branch;
  final bool bare;
  final bool detached;

  const GitWorktree({
    required this.path,
    this.head = '',
    this.branch = '',
    this.bare = false,
    this.detached = false,
  });

  String get branchLabel => branch.isNotEmpty
      ? branch.replaceFirst('refs/heads/', '')
      : detached
      ? '(detached)'
      : bare
      ? '(bare)'
      : '';
}

/// Parses `git worktree list --porcelain`; blocks are separated by a blank
/// line and values may contain spaces.
List<GitWorktree> parseGitWorktrees(String raw) {
  final worktrees = <GitWorktree>[];
  var path = '';
  var head = '';
  var branch = '';
  var bare = false;
  var detached = false;

  void flush() {
    if (path.isEmpty) return;
    worktrees.add(
      GitWorktree(
        path: path,
        head: head,
        branch: branch,
        bare: bare,
        detached: detached,
      ),
    );
    path = '';
    head = '';
    branch = '';
    bare = false;
    detached = false;
  }

  for (final line in const LineSplitter().convert(raw)) {
    if (line.trim().isEmpty) {
      flush();
      continue;
    }
    final space = line.indexOf(' ');
    final key = space < 0 ? line : line.substring(0, space);
    final value = space < 0 ? '' : line.substring(space + 1);
    switch (key) {
      case 'worktree':
        flush();
        path = value;
      case 'HEAD':
        head = value;
      case 'branch':
        branch = value;
      case 'bare':
        bare = true;
      case 'detached':
        detached = true;
    }
  }
  flush();
  return worktrees;
}

Future<List<GitWorktree>> readGitWorktrees(
  String workspace, {
  WorkspaceFs? fs,
}) async {
  try {
    final result = await _git(workspace, [
      'worktree',
      'list',
      '--porcelain',
    ], fs: fs);
    if (result.code != 0) return const [];
    return parseGitWorktrees(result.out);
  } catch (_) {
    return const [];
  }
}

Future<GitResult> addWorktree(
  String workspace,
  String path, {
  String branch = '',
  bool createBranch = false,
  WorkspaceFs? fs,
}) {
  final target = path.trim();
  if (target.isEmpty) {
    return Future.value(const GitResult(false, 'Choose a directory.'));
  }
  if (target.startsWith('-')) {
    return Future.value(
      const GitResult(false, 'A path cannot start with “-”.'),
    );
  }
  final name = branch.trim();
  return _gitResult(
    workspace,
    [
      'worktree',
      'add',
      if (createBranch && name.isNotEmpty) ...['-b', name],
      target,
      if (name.isNotEmpty && !createBranch) name,
    ],
    fs: fs,
    timeout: const Duration(minutes: 2),
  );
}

Future<GitResult> removeWorktree(
  String workspace,
  String path, {
  WorkspaceFs? fs,
    }) => _gitResult(
  workspace,
  ['worktree', 'remove', path],
  fs: fs,
  timeout: const Duration(minutes: 2),
);

Future<GitResult> pruneWorktrees(String workspace, {WorkspaceFs? fs}) =>
    _gitResult(workspace, ['worktree', 'prune'], fs: fs);

// ---------------------------------------------------------------------------
// Submodules
// ---------------------------------------------------------------------------

class GitSubmodule {
  final String path;
  final String commit;
  final String describe;

  /// `' '` in sync, `'-'` not initialized, `'+'` different commit, `'U'`
  /// conflicted.
  final String status;

  const GitSubmodule({
    required this.path,
    required this.commit,
    this.describe = '',
    this.status = ' ',
  });

  bool get initialized => status != '-';
  bool get outOfSync => status == '+' || status == 'U';

  String get stateLabel => switch (status) {
    '-' => 'not initialized',
    '+' => 'different commit',
    'U' => 'conflict',
    _ => 'in sync',
  };
}

/// Parses `git submodule status --recursive` output. The first character is
/// the state, followed by the pinned commit, the path and an optional
/// describe suffix.
List<GitSubmodule> parseGitSubmodules(String raw) {
  final modules = <GitSubmodule>[];
  for (final line in const LineSplitter().convert(raw)) {
    if (line.trim().isEmpty) continue;
    final status = line.substring(0, 1);
    final rest = line.substring(1).trimLeft();
    final space = rest.indexOf(' ');
    if (space < 0) continue;
    final commit = rest.substring(0, space);
    var remainder = rest.substring(space + 1).trim();
    var describe = '';
    final describeStart = remainder.lastIndexOf(' (');
    if (describeStart >= 0 && remainder.endsWith(')')) {
      describe = remainder.substring(describeStart + 2, remainder.length - 1);
      remainder = remainder.substring(0, describeStart);
    }
    modules.add(
      GitSubmodule(
        path: remainder,
        commit: commit,
        describe: describe,
        status: status,
      ),
    );
  }
  return modules;
}

Future<List<GitSubmodule>> readGitSubmodules(
  String workspace, {
  WorkspaceFs? fs,
}) async {
  try {
    final result = await _git(workspace, [
      'submodule',
      'status',
      '--recursive',
    ], fs: fs);
    if (result.code != 0) return const [];
    return parseGitSubmodules(result.out);
  } catch (_) {
    return const [];
  }
}

/// Initializes and checks out every submodule at the commit the parent
/// records. Never touches a submodule's own uncommitted work beyond git's
/// normal checkout rules; a dirty submodule makes git refuse.
Future<GitResult> updateSubmodules(String workspace, {WorkspaceFs? fs}) =>
    _gitResult(
      workspace,
      ['submodule', 'update', '--init', '--recursive'],
      fs: fs,
      timeout: const Duration(minutes: 5),
    );

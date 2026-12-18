import 'dart:io';

/// A git worktree created for one subagent run. The child edits files in
/// [path] on [branch]; the parent workspace stays untouched until the user
/// (or agent) reviews the diff and merges.
class SubagentWorktree {
  final String id;
  String runId;
  final String title;
  final String branch;
  final String path;
  final String baseHead;
  List<String> conflictFiles;

  SubagentWorktree({
    required this.id,
    required this.runId,
    required this.title,
    required this.branch,
    required this.path,
    required this.baseHead,
    List<String>? conflictFiles,
  }) : conflictFiles = conflictFiles ?? [];

  bool get hasConflicts => conflictFiles.isNotEmpty;

  Map<String, dynamic> toJson() => {
    'id': id,
    'runId': runId,
    'title': title,
    'branch': branch,
    'path': path,
    'baseHead': baseHead,
    'conflictFiles': conflictFiles,
  };

  factory SubagentWorktree.fromJson(Map<String, dynamic> json) =>
      SubagentWorktree(
        id: '${json['id'] ?? ''}',
        runId: '${json['runId'] ?? ''}',
        title: '${json['title'] ?? ''}',
        branch: '${json['branch'] ?? ''}',
        path: '${json['path'] ?? ''}',
        baseHead: '${json['baseHead'] ?? ''}',
        conflictFiles: [
          for (final entry in (json['conflictFiles'] as List? ?? const []))
            '${entry}',
        ],
      );
}

class WorktreeMergeResult {
  final bool ok;
  final bool conflict;
  final List<String> files;
  final String output;

  const WorktreeMergeResult({
    required this.ok,
    this.conflict = false,
    this.files = const [],
    this.output = '',
  });
}

Future<({int code, String out, String err})> _git(
  String cwd,
  List<String> args,
) async {
  try {
    final result = await Process.run(
      'git',
      [
        '-c',
        'user.name=Antigravity',
        '-c',
        'user.email=agent@antigravity.local',
        ...args,
      ],
      workingDirectory: cwd,
      stdoutEncoding: SystemEncoding(),
      stderrEncoding: SystemEncoding(),
    );
    return (
      code: result.exitCode,
      out: result.stdout.toString().trimRight(),
      err: result.stderr.toString().trim(),
    );
  } catch (error) {
    return (code: -1, out: '', err: '$error');
  }
}

Future<bool> isGitWorkspace(String workspace) async {
  if (workspace.trim().isEmpty) return false;
  final result = await _git(workspace, ['rev-parse', '--is-inside-work-tree']);
  return result.code == 0 && result.out.trim() == 'true';
}

String _safeId(String value) {
  final cleaned = value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
  return cleaned.isEmpty ? 'run' : cleaned;
}

/// Creates a worktree on a new branch at the workspace's current HEAD.
/// Returns null outside a git repo (or when the repo has no commits yet), so
/// callers can fall back to the shared workspace.
Future<SubagentWorktree?> createSubagentWorktree({
  required String workspace,
  required String runId,
  required String title,
}) async {
  if (!await isGitWorkspace(workspace)) return null;
  final head = await _git(workspace, ['rev-parse', 'HEAD']);
  if (head.code != 0 || head.out.isEmpty) return null;
  final id = _safeId(runId);
  var branch = 'antigravity/subagent/$id';
  final existing = await _git(workspace, [
    'rev-parse',
    '--verify',
    '--quiet',
    'refs/heads/$branch',
  ]);
  if (existing.code == 0) {
    branch = '$branch-${DateTime.now().millisecondsSinceEpoch}';
  }
  final parent = Directory.systemTemp.createTempSync('agy-wt-$id-');
  final path = '${parent.path}/tree';
  try {
    await parent.delete(recursive: true);
  } catch (_) {}
  final add = await _git(workspace, [
    'worktree',
    'add',
    '-b',
    branch,
    path,
    'HEAD',
  ]);
  if (add.code != 0) {
    return null;
  }
  return SubagentWorktree(
    id: id,
    runId: runId,
    title: title,
    branch: branch,
    path: path,
    baseHead: head.out,
  );
}

List<String> _statusLines(String raw) {
  final lines = <String>[];
  for (final line in raw.split('\n')) {
    if (line.length < 4) continue;
    var path = line.substring(3).trim();
    if (path.contains(' -> ')) path = path.split(' -> ').last;
    // App-internal state inside a workspace (.antigravity checkpoints,
    // artifacts, downloads, tool-output) is never a subagent change.
    if (path == '.antigravity' || path.startsWith('.antigravity/')) continue;
    if (path.isNotEmpty) lines.add(line);
  }
  return lines;
}

/// Files the child changed (tracked or untracked), one relative path per entry.
Future<List<String>> worktreeChangedFiles(SubagentWorktree worktree) async {
  final status = await _git(worktree.path, ['status', '--porcelain']);
  if (status.code != 0) return const [];
  final files = <String>[];
  for (final line in _statusLines(status.out)) {
    var path = line.substring(3).trim();
    if (path.contains(' -> ')) path = path.split(' -> ').last;
    if (path.isNotEmpty) files.add(path);
  }
  files.sort();
  return files;
}

Future<bool> worktreeHasChanges(SubagentWorktree worktree) async {
  return (await worktreeChangedFiles(worktree)).isNotEmpty;
}

/// Human-readable diff for review: tracked changes from `git diff HEAD` plus
/// a list of untracked files (which git diff does not show).
Future<String> worktreeDiff(SubagentWorktree worktree) async {
  final diff = await _git(worktree.path, ['diff', 'HEAD']);
  final status = await _git(worktree.path, ['status', '--porcelain']);
  final untracked = <String>[];
  for (final line in status.out.split('\n')) {
    if (!line.startsWith('?? ')) continue;
    final path = line.substring(3).trim();
    if (path == '.antigravity' || path.startsWith('.antigravity/')) continue;
    untracked.add(path);
  }
  final buffer = StringBuffer();
  if (diff.out.isNotEmpty) buffer.writeln(diff.out);
  if (untracked.isNotEmpty) {
    buffer.writeln('\nNew files (not in git diff):');
    for (final path in untracked) {
      buffer.writeln('  + $path');
    }
  }
  final text = buffer.toString().trim();
  return text.isEmpty ? 'No changes in this worktree.' : text;
}

Future<List<String>> _unmergedFiles(String workspace) async {
  final result = await _git(workspace, [
    'diff',
    '--name-only',
    '--diff-filter=U',
  ]);
  if (result.code != 0 || result.out.isEmpty) return const [];
  return result.out.split('\n').map((line) => line.trim()).toList()
    ..removeWhere((line) => line.isEmpty);
}

Future<void> _cleanupWorktree(
  String workspace,
  SubagentWorktree worktree, {
  required bool deleteBranch,
}) async {
  await _git(workspace, ['worktree', 'remove', '--force', worktree.path]);
  if (deleteBranch) {
    await _git(workspace, ['branch', '-D', worktree.branch]);
  }
}

/// Commits the child's changes on its branch and merges that branch into the
/// workspace's current branch. A merge conflict leaves the workspace in the
/// conflicted state, records [SubagentWorktree.conflictFiles], and returns
/// `conflict: true` so the UI can offer abort / continue.
Future<WorktreeMergeResult> mergeSubagentWorktree(
  String workspace,
  SubagentWorktree worktree,
) async {
  final mainStatus = await _git(workspace, ['status', '--porcelain']);
  if (mainStatus.code != 0) {
    return WorktreeMergeResult(
      ok: false,
      output: 'Workspace is not a usable git repository: ${mainStatus.err}',
    );
  }
  if (_statusLines(mainStatus.out).isNotEmpty) {
    return const WorktreeMergeResult(
      ok: false,
      output:
          'The workspace has uncommitted changes. Commit or stash them '
          'before merging a subagent worktree.',
    );
  }
  final changed = await worktreeChangedFiles(worktree);
  final branchAhead = await _git(workspace, [
    'rev-list',
    '--count',
    worktree.branch,
    '--not',
    'HEAD',
  ]);
  final hasBranchCommits =
      branchAhead.code == 0 && branchAhead.out.trim() != '0';
  if (changed.isEmpty && !hasBranchCommits) {
    await _cleanupWorktree(workspace, worktree, deleteBranch: true);
    return const WorktreeMergeResult(
      ok: true,
      output: 'The subagent made no changes; its worktree was removed.',
    );
  }
  if (changed.isNotEmpty) {
    await _git(worktree.path, ['add', '-A']);
    final commit = await _git(worktree.path, [
      'commit',
      '-m',
      'Subagent: ${worktree.title.isEmpty ? worktree.id : worktree.title}',
    ]);
    if (commit.code != 0 && !commit.out.contains('nothing to commit')) {
      return WorktreeMergeResult(
        ok: false,
        output: 'Could not commit the subagent changes: ${commit.err}',
      );
    }
  }
  final merge = await _git(workspace, [
    'merge',
    '--no-edit',
    '--no-ff',
    worktree.branch,
  ]);
  if (merge.code != 0) {
    final conflicts = await _unmergedFiles(workspace);
    if (conflicts.isNotEmpty) {
      worktree.conflictFiles = conflicts;
      return WorktreeMergeResult(
        ok: false,
        conflict: true,
        files: conflicts,
        output:
            'Merge conflict in ${conflicts.length} file(s): '
            '${conflicts.join(', ')}. Resolve them in the editor, then press '
            'Continue merge; or Abort merge to leave the workspace unchanged.',
      );
    }
    return WorktreeMergeResult(
      ok: false,
      output: 'Merge failed: ${merge.err.isEmpty ? merge.out : merge.err}',
    );
  }
  await _cleanupWorktree(workspace, worktree, deleteBranch: true);
  worktree.conflictFiles = [];
  return const WorktreeMergeResult(
    ok: true,
    output: 'Merged the subagent branch into the workspace.',
  );
}

/// Stages the files involved in an earlier conflict and commits the merge,
/// provided no unmerged paths remain.
Future<WorktreeMergeResult> continueSubagentMerge(
  String workspace,
  SubagentWorktree worktree,
) async {
  final withMarkers = <String>[];
  for (final file in worktree.conflictFiles) {
    try {
      final content = await File('$workspace/$file').readAsString();
      if (content.contains('<<<<<<<') || content.contains('>>>>>>>')) {
        withMarkers.add(file);
      }
    } catch (_) {
      withMarkers.add(file);
    }
  }
  if (withMarkers.isNotEmpty) {
    return WorktreeMergeResult(
      ok: false,
      conflict: true,
      files: worktree.conflictFiles,
      output:
          'Conflict markers are still present in ${withMarkers.join(', ')}.',
    );
  }
  for (final file in worktree.conflictFiles) {
    await _git(workspace, ['add', '--', file]);
  }
  final unmerged = await _unmergedFiles(workspace);
  if (unmerged.isNotEmpty) {
    worktree.conflictFiles = unmerged;
    return WorktreeMergeResult(
      ok: false,
      conflict: true,
      files: unmerged,
      output: 'Still unresolved: ${unmerged.join(', ')}.',
    );
  }
  final commit = await _git(workspace, ['commit', '--no-edit']);
  if (commit.code != 0) {
    return WorktreeMergeResult(
      ok: false,
      output:
          'Could not finish the merge: ${commit.err.isEmpty ? commit.out : commit.err}',
    );
  }
  await _cleanupWorktree(workspace, worktree, deleteBranch: true);
  worktree.conflictFiles = [];
  return const WorktreeMergeResult(
    ok: true,
    output: 'Conflict resolution committed.',
  );
}

Future<void> abortSubagentMerge(
  String workspace,
  SubagentWorktree worktree,
) async {
  await _git(workspace, ['merge', '--abort']);
  worktree.conflictFiles = [];
}

Future<bool> discardSubagentWorktree(
  String workspace,
  SubagentWorktree worktree,
) async {
  if (worktree.hasConflicts) {
    await _git(workspace, ['merge', '--abort']);
  }
  await _cleanupWorktree(workspace, worktree, deleteBranch: true);
  final exists = await Directory(worktree.path).exists();
  return !exists;
}

import 'package:flutter/material.dart';

import '../../core/services/git.dart';
import '../../core/services/git_auth.dart';
import '../../core/services/workspace_fs.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

class GitSection extends StatefulWidget {
  final AppState state;

  const GitSection({super.key, required this.state});

  @override
  State<GitSection> createState() => _GitSectionState();
}

class _GitSectionState extends State<GitSection> {
  final TextEditingController _message = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  void _snack(String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        duration: const Duration(seconds: 3),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _run(Future<String?> Function() action, String success) async {
    setState(() => _busy = true);
    final error = await action();
    if (!mounted) return;
    setState(() => _busy = false);
    _snack(error ?? success);
  }

  Future<void> _branchAction() async {
    final status = widget.state.gitStatus;
    if (status == null || !status.isRepo) return;
    final branch = await showDialog<String>(
      context: context,
      builder: (context) => _BranchDialog(status: status),
    );
    if (branch == null || branch.trim().isEmpty) return;
    if (status.branches.contains(branch)) {
      await _run(
        () => widget.state.switchGitBranch(branch),
        'Switched to $branch',
      );
    } else {
      await _run(
        () => widget.state.createGitBranch(branch),
        'Created $branch',
      );
    }
  }

  Future<void> _history() async {
    final commits = await widget.state.gitHistory();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => _HistoryDialog(
        commits: commits,
        state: widget.state,
      ),
    );
  }

  Future<void> _blame() async {
    final status = widget.state.gitStatus;
    if (status == null) return;
    final path = status.changes.isEmpty ? null : status.changes.first.path;
    if (path == null) {
      _snack('No changed file to blame.');
      return;
    }
    final text = await widget.state.gitBlame(path);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => _TextDialog(title: 'Blame · $path', text: text),
    );
  }

  Future<void> _pushPull({required bool push}) async {
    await _run(
      () => push ? widget.state.pushGit() : widget.state.pullGit(),
      push ? 'Pushed to origin' : 'Pulled from origin',
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final status = state.gitStatus;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 16, 8, 6),
          child: Row(
            children: [
              const Text(
                'Source control',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.7,
                  color: AgColors.textFaint,
                ),
              ),
              const Spacer(),
              if (status?.isRepo ?? false) ...[
                Text(
                  status!.branch,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    fontFamily: 'monospace',
                    color: AgColors.textDim,
                  ),
                ),
                const SizedBox(width: 4),
                IconSquareButton(
                  icon: Icons.alt_route,
                  tooltip: 'Switch or create branch',
                  onPressed: _busy ? null : _branchAction,
                ),
                IconSquareButton(
                  icon: Icons.history,
                  tooltip: 'Commit history',
                  onPressed: _busy ? null : _history,
                ),
                IconSquareButton(
                  icon: Icons.arrow_upward,
                  tooltip: 'Push to origin',
                  onPressed: _busy ? null : () => _pushPull(push: true),
                ),
                IconSquareButton(
                  icon: Icons.arrow_downward,
                  tooltip: 'Pull from origin',
                  onPressed: _busy ? null : () => _pushPull(push: false),
                ),
                IconSquareButton(
                  icon: Icons.person_search_outlined,
                  tooltip: 'Blame the first changed file',
                  onPressed: _busy ? null : _blame,
                ),
                PopupMenuButton<String>(
                  tooltip: 'More git actions',
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    Icons.more_horiz,
                    size: 15,
                    color: AgColors.textDim,
                  ),
                  color: AgColors.surface,
                  onSelected: (value) {
                    switch (value) {
                      case 'merge':
                        _mergeOrRebase(merge: true);
                      case 'rebase':
                        _mergeOrRebase(merge: false);
                      case 'stash':
                        _stashDialog();
                      case 'tags':
                        _tagsDialog();
                      case 'worktrees':
                        _worktreesDialog();
                      case 'submodules':
                        _submodulesDialog();
                      case 'credentials':
                        _credentialsDialog();
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'merge',
                      height: 32,
                      child: Text('Merge a branch…',
                          style: TextStyle(fontSize: 12)),
                    ),
                    PopupMenuItem(
                      value: 'rebase',
                      height: 32,
                      child: Text('Rebase onto a branch…',
                          style: TextStyle(fontSize: 12)),
                    ),
                    PopupMenuItem(
                      value: 'stash',
                      height: 32,
                      child: Text('Stashes…', style: TextStyle(fontSize: 12)),
                    ),
                    PopupMenuItem(
                      value: 'tags',
                      height: 32,
                      child: Text('Tags…', style: TextStyle(fontSize: 12)),
                    ),
                    PopupMenuItem(
                      value: 'worktrees',
                      height: 32,
                      child: Text('Worktrees…',
                          style: TextStyle(fontSize: 12)),
                    ),
                    PopupMenuItem(
                      value: 'submodules',
                      height: 32,
                      child: Text('Submodules…',
                          style: TextStyle(fontSize: 12)),
                    ),
                    PopupMenuItem(
                      value: 'credentials',
                      height: 32,
                      child: Text('Credentials…',
                          style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ],
              IconSquareButton(
                icon: Icons.refresh,
                tooltip: 'Refresh git status',
                onPressed: _busy || state.gitLoading ? null : state.refreshGit,
              ),
            ],
          ),
        ),
        if (status == null || state.gitLoading)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              'Reading repository…',
              style: TextStyle(fontSize: 11, color: AgColors.textFaint),
            ),
          )
        else if (!status.isRepo)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    status.error ?? 'Not a git repository.',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AgColors.textFaint,
                      height: 1.45,
                    ),
                  ),
                ),
                if (status.error == 'Not a git repository.')
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () =>
                            _run(state.initGitRepo, 'Initialized repository'),
                    style: TextButton.styleFrom(
                      foregroundColor: AgColors.accent,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                    ),
                    child: const Text(
                      'Init',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
              ],
            ),
          )
        else ...[
          if (state.gitOperation != GitOperation.none)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AgColors.amber.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: AgColors.amber),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${gitOperationLabel(state.gitOperation)} — '
                    '${status.changes.where((c) => c.conflicted).length} '
                    'conflicted file(s). Resolve each one, then '
                    '${state.gitOperation == GitOperation.rebase ? 'Continue' : 'commit the merge'}.',
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      color: AgColors.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (state.gitOperation == GitOperation.rebase)
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _run(
                                    state.continueGitOperation,
                                    'Rebase continued',
                                  ),
                          style: TextButton.styleFrom(
                            foregroundColor: AgColors.accent,
                            visualDensity: VisualDensity.compact,
                          ),
                          child: const Text('Continue',
                              style: TextStyle(fontSize: 11)),
                        ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => _run(
                                  state.abortGitOperation,
                                  'Aborted',
                                ),
                        style: TextButton.styleFrom(
                          foregroundColor: AgColors.amber,
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(
                          'Abort ${state.gitOperation == GitOperation.merge ? 'merge' : 'rebase'}',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (status.ahead || status.behind)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(
                [
                  if (status.ahead) 'ahead',
                  if (status.behind) 'behind',
                ].join(' · '),
                style: const TextStyle(fontSize: 10, color: AgColors.amber),
              ),
            ),
          if (status.changes.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14),
              child: Text(
                'Working tree clean.',
                style: TextStyle(fontSize: 11, color: AgColors.textFaint),
              ),
            ),
          if (status.changes.any((c) => c.conflicted)) ...[
            _GroupHeader(
              label: 'Conflicts',
              count: status.changes.where((c) => c.conflicted).length,
            ),
            for (final change in status.changes.where((c) => c.conflicted))
              _ChangeRow(
                change: change,
                staged: false,
                onTap: () => _resolveConflict(change),
                onAction: _busy
                    ? null
                    : () => _run(
                          () => state.markGitConflictResolved(change.path),
                          'Marked ${change.path} resolved',
                        ),
              ),
          ],
          if (status.stagedChanges.any((c) => !c.conflicted)) ...[
            _GroupHeader(
              label: 'Staged',
              count: status.stagedChanges.where((c) => !c.conflicted).length,
              actionLabel: 'Unstage all',
              onAction: _busy
                  ? null
                  : () => _run(state.unstageAllGit, 'Unstaged all'),
            ),
            for (final change in status.stagedChanges.where((c) => !c.conflicted))
              _ChangeRow(
                change: change,
                staged: true,
                onTap: () => _openDiff(change, staged: true),
                onAction: _busy
                    ? null
                    : () => _run(
                          () => state.unstageGit(change.path),
                          'Unstaged ${change.path}',
                        ),
              ),
          ],
          if (status.unstagedChanges.any((c) => !c.conflicted)) ...[
            _GroupHeader(
              label: 'Changes',
              count: status.unstagedChanges.where((c) => !c.conflicted).length,
              actionLabel: 'Stage all',
              onAction:
                  _busy ? null : () => _run(state.stageAllGit, 'Staged all'),
            ),
            for (final change in status.unstagedChanges.where((c) => !c.conflicted))
              _ChangeRow(
                change: change,
                staged: false,
                onTap: () => _openDiff(change, staged: false),
                onAction: _busy
                    ? null
                    : () => _run(
                          () => state.stageGit(change.path),
                          'Staged ${change.path}',
                        ),
              ),
          ],
          if (status.stagedChanges.any((c) => !c.conflicted))
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _message,
                    minLines: 1,
                    maxLines: 3,
                    style: const TextStyle(fontSize: 11.5),
                    decoration: const InputDecoration(
                      hintText: 'Commit message',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: _busy
                          ? null
                          : () async {
                              final message = _message.text;
                              await _run(
                                () => state.commitGit(message),
                                'Committed',
                              );
                              if (mounted && _message.text == message) {
                                _message.clear();
                              }
                            },
                      style: TextButton.styleFrom(
                        foregroundColor: AgColors.accent,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: const Icon(Icons.check, size: 13),
                      label: const Text(
                        'Commit',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Future<void> _mergeOrRebase({required bool merge}) async {
    final status = widget.state.gitStatus;
    if (status == null || !status.isRepo) return;
    final options = status.branches
        .where((branch) => branch != status.branch)
        .toList(growable: false);
    if (options.isEmpty) {
      _snack('There is no other branch to ${merge ? 'merge' : 'rebase onto'}.');
      return;
    }
    final branch = await showDialog<String>(
      context: context,
      builder: (context) => _ChoiceDialog(
        title: merge ? 'Merge into ${status.branch}' : 'Rebase ${status.branch} onto',
        subtitle: merge
            ? 'The other branch is merged into the current one. Conflicts pause '
                'the merge until each file is resolved.'
            : 'The current branch’s commits are replayed on top of the chosen '
                'branch. Conflicts pause the rebase.',
        options: options,
      ),
    );
    if (branch == null || branch.isEmpty) return;
    await _run(
      () => merge
          ? widget.state.mergeGit(branch)
          : widget.state.rebaseGit(branch),
      merge ? 'Merged $branch' : 'Rebased onto $branch',
    );
  }

  Future<void> _resolveConflict(GitChange change) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _ConflictDialog(
        state: widget.state,
        path: change.path,
        description: gitConflictDescription(
          change.indexStatus,
          change.worktreeStatus,
        ),
      ),
    );
  }

  Future<void> _stashDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => _StashDialog(state: widget.state),
    );
  }

  Future<void> _tagsDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => _TagsDialog(state: widget.state),
    );
  }

  Future<void> _worktreesDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => _WorktreesDialog(state: widget.state),
    );
  }

  Future<void> _submodulesDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => _SubmodulesDialog(state: widget.state),
    );
  }

  Future<void> _credentialsDialog() async {
    await showDialog<void>(
      context: context,
      builder: (context) => _CredentialsDialog(state: widget.state),
    );
  }

  Future<void> _openDiff(GitChange change, {required bool staged}) async {
    await showDialog<void>(
      context: context,
      builder: (context) => _DiffDialog(
        workspace: widget.state.settings.workspacePath,
        change: change,
        staged: staged,
        fs: widget.state.fs.isRemote ? widget.state.fs : null,
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  final String label;
  final int count;
  final String actionLabel;
  final VoidCallback? onAction;

  const _GroupHeader({
    required this.label,
    required this.count,
    this.actionLabel = '',
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 2),
      child: Row(
        children: [
          Text(
            '$label ($count)',
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: AgColors.textDim,
            ),
          ),
          const Spacer(),
          if (actionLabel.isNotEmpty)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: AgColors.textFaint,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(actionLabel, style: const TextStyle(fontSize: 10)),
            ),
        ],
      ),
    );
  }
}

class _ChangeRow extends StatelessWidget {
  final GitChange change;
  final bool staged;
  final VoidCallback onTap;
  final VoidCallback? onAction;

  const _ChangeRow({
    required this.change,
    required this.staged,
    required this.onTap,
    this.onAction,
  });

  Color get _color => switch (change.label) {
        'A' => AgColors.green,
        'D' => AgColors.red,
        '?' || 'U' => AgColors.textFaint,
        '!' => AgColors.amber,
        _ => AgColors.amber,
      };

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 3, 6, 3),
        child: Row(
          children: [
            Container(
              width: 14,
              alignment: Alignment.center,
              child: Text(
                change.label,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10,
                  color: _color,
                ),
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                change.path,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  color: AgColors.textDim,
                ),
              ),
            ),
            IconButton(
              onPressed: onAction,
              tooltip: staged ? 'Unstage' : 'Stage',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 22, height: 22),
              icon: Icon(
                staged ? Icons.remove : Icons.add,
                size: 13,
                color: AgColors.textFaint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BranchDialog extends StatefulWidget {
  final GitStatus status;

  const _BranchDialog({required this.status});

  @override
  State<_BranchDialog> createState() => _BranchDialogState();
}

class _BranchDialogState extends State<_BranchDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.status.branch);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AgColors.border),
      ),
      child: SizedBox(
        width: 420,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Branch',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              const Text(
                'Pick an existing branch or type a new name to create one.',
                style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _controller,
                autofocus: true,
                style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration(hintText: 'branch-name'),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final branch in widget.status.branches)
                      InkWell(
                        onTap: () => Navigator.of(context).pop(branch),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Icon(
                                branch == widget.status.branch
                                    ? Icons.check
                                    : Icons.alt_route,
                                size: 13,
                                color: branch == widget.status.branch
                                    ? AgColors.accent
                                    : AgColors.textFaint,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                branch,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AgColors.textDim,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: AgColors.accent,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text(
                      'Checkout',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DiffDialog extends StatelessWidget {
  final String workspace;
  final GitChange change;
  final bool staged;
  final WorkspaceFs? fs;

  const _DiffDialog({
    required this.workspace,
    required this.change,
    required this.staged,
    this.fs,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AgColors.border),
      ),
      child: SizedBox(
        width: 820,
        height: 620,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
              child: Row(
                children: [
                  Icon(
                    staged ? Icons.inventory_2_outlined : Icons.edit_outlined,
                    size: 15,
                    color: AgColors.textDim,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          change.path,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${staged ? 'staged' : 'working tree'} · ${change.description}',
                          style: const TextStyle(
                            fontSize: 10,
                            color: AgColors.textFaint,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 1, color: AgColors.border),
            Expanded(
              child: FutureBuilder<GitResult>(
                future: readGitDiff(
                  workspace,
                  change.path,
                  staged: staged,
                  fs: fs,
                ),
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    );
                  }
                  final result = snapshot.data;
                  final text = result?.output ?? '${snapshot.error}';
                  if (text.isEmpty) {
                    return const Center(
                      child: Text(
                        'No textual diff (binary or unchanged file).',
                        style:
                            TextStyle(fontSize: 12, color: AgColors.textFaint),
                      ),
                    );
                  }
                  return Container(
                    color: AgColors.canvas,
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      itemCount: text.split('\n').length,
                      itemBuilder: (context, index) {
                        final line = text.split('\n')[index];
                        final color =
                            line.startsWith('+++') || line.startsWith('---')
                                ? AgColors.textDim
                                : line.startsWith('@@')
                                    ? AgColors.accent
                                    : line.startsWith('+')
                                        ? AgColors.green
                                        : line.startsWith('-')
                                            ? AgColors.red
                                            : AgColors.textDim;
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: SelectableText(
                            line.isEmpty ? ' ' : line,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              height: 1.45,
                              color: color,
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryDialog extends StatelessWidget {
  final List<GitCommit> commits;
  final AppState state;

  const _HistoryDialog({required this.commits, required this.state});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        width: 720,
        height: 540,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 8, 10),
              child: Row(
                children: [
                  const Text(
                    'Commit history',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AgColors.border),
            Expanded(
              child: commits.isEmpty
                  ? const Center(
                      child: Text(
                        'No commits yet.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AgColors.textFaint,
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: commits.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, color: AgColors.border),
                      itemBuilder: (context, index) {
                        final commit = commits[index];
                        return ListTile(
                          dense: true,
                          leading: Text(
                            commit.short,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: AgColors.accent,
                            ),
                          ),
                          title: Text(
                            commit.subject,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                          subtitle: Text(
                            '${commit.author} · ${commit.relativeDate}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AgColors.textFaint,
                            ),
                          ),
                          onTap: () async {
                            final detail = await readCommitDetail(
                              state.settings.workspacePath,
                              commit.hash,
                              fs: state.fs.isRemote ? state.fs : null,
                            );
                            if (!context.mounted) return;
                            await showDialog<void>(
                              context: context,
                              builder: (context) => _TextDialog(
                                title: '${commit.short} · ${commit.subject}',
                                text: detail.output,
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TextDialog extends StatelessWidget {
  final String title;
  final String text;

  const _TextDialog({required this.title, required this.text});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        width: 760,
        height: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AgColors.border),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: SelectableText(
                  text.isEmpty ? '(no output)' : text,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    height: 1.45,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// A small single-choice dialog used for branch pickers.
class _ChoiceDialog extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<String> options;

  const _ChoiceDialog({
    required this.title,
    required this.subtitle,
    required this.options,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AgColors.surface,
      title: Text(title, style: const TextStyle(fontSize: 14)),
      content: SizedBox(
        width: 380,
        height: 320,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: AgColors.textDim,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                itemCount: options.length,
                itemBuilder: (context, index) => ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  title: Text(
                    options[index],
                    style: const TextStyle(
                      fontSize: 12,
                      fontFamily: 'monospace',
                    ),
                  ),
                  onTap: () => Navigator.pop(context, options[index]),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// Shows the conflict markers and resolves the whole file by an explicit
/// choice. Resolving stages the file, so a merge can be committed or a rebase
/// continued.
class _ConflictDialog extends StatefulWidget {
  final AppState state;
  final String path;
  final String description;

  const _ConflictDialog({
    required this.state,
    required this.path,
    required this.description,
  });

  @override
  State<_ConflictDialog> createState() => _ConflictDialogState();
}

class _ConflictDialogState extends State<_ConflictDialog> {
  String? _text;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final text = await widget.state.gitConflictText(widget.path);
    if (!mounted) return;
    setState(() => _text = text);
  }

  Future<void> _resolve(String action) async {
    setState(() => _busy = true);
    String? error;
    switch (action) {
      case 'ours':
        error =
            await widget.state.resolveGitConflict(widget.path, ours: true);
      case 'theirs':
        error =
            await widget.state.resolveGitConflict(widget.path, ours: false);
      default:
        error = await widget.state.markGitConflictResolved(widget.path);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(error, style: const TextStyle(fontSize: 12))),
      );
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AgColors.surface,
      title: Text(
        widget.path,
        style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
      ),
      content: SizedBox(
        width: 640,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Conflict: ${widget.description}. Choosing a side keeps that '
              'whole file and discards the other side’s version of this one '
              'path. Edit the markers yourself, then *Mark resolved*.',
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: AgColors.textDim,
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AgColors.canvas,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AgColors.border),
                ),
                child: SingleChildScrollView(
                  child: SelectableText(
                    _text ?? 'Reading…',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                      height: 1.4,
                      color: AgColors.textDim,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => _resolve('ours'),
          child: const Text('Keep ours'),
        ),
        TextButton(
          onPressed: _busy ? null : () => _resolve('theirs'),
          child: const Text('Keep theirs'),
        ),
        TextButton(
          onPressed: _busy ? null : () => _resolve('resolved'),
          child: const Text('Mark resolved'),
        ),
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// Stash list plus save/apply/pop/drop. Dropping a stash is the only action
/// that removes it; apply keeps it, pop removes it after a clean apply.
class _StashDialog extends StatefulWidget {
  final AppState state;

  const _StashDialog({required this.state});

  @override
  State<_StashDialog> createState() => _StashDialogState();
}

class _StashDialogState extends State<_StashDialog> {
  final TextEditingController _message = TextEditingController();
  List<GitStash> _stashes = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final stashes = await widget.state.gitStashes();
    if (!mounted) return;
    setState(() => _stashes = stashes);
  }

  Future<void> _run(
    Future<String?> Function() action,
    String success, {
    bool reload = true,
  }) async {
    setState(() => _busy = true);
    final error = await action();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(error ?? success,
            style: const TextStyle(fontSize: 12)),
        duration: const Duration(seconds: 3),
      ),
    );
    if (reload) await _reload();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AgColors.surface,
      title: const Text('Stashes', style: TextStyle(fontSize: 14)),
      content: SizedBox(
        width: 560,
        height: 400,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _message,
                    style: const TextStyle(fontSize: 12),
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'Optional stash message',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _run(
                            () => widget.state
                                .stashGit(message: _message.text.trim()),
                            'Stashed changes',
                          ),
                  child: const Text('Stash changes',
                      style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _stashes.isEmpty
                  ? const Text(
                      'No stashes. Stashing puts the working tree aside and '
                      'restores it later.',
                      style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
                    )
                  : ListView.builder(
                      itemCount: _stashes.length,
                      itemBuilder: (context, index) {
                        final stash = _stashes[index];
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            stash.message.isEmpty ? stash.ref : stash.message,
                            style: const TextStyle(fontSize: 12),
                          ),
                          subtitle: Text(
                            [
                              stash.ref,
                              if (stash.branch.isNotEmpty) 'on ${stash.branch}',
                            ].join(' · '),
                            style: const TextStyle(
                              fontSize: 10,
                              fontFamily: 'monospace',
                              color: AgColors.textFaint,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Apply (keep the stash)',
                                iconSize: 15,
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                          () => widget.state.applyStash(
                                              stash.ref),
                                          'Applied ${stash.ref}',
                                        ),
                                icon: const Icon(Icons.call_merge),
                              ),
                              IconButton(
                                tooltip: 'Pop (apply and drop)',
                                iconSize: 15,
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                          () => widget.state
                                              .popStash(stash.ref),
                                          'Popped ${stash.ref}',
                                        ),
                                icon: const Icon(Icons.unarchive_outlined),
                              ),
                              IconButton(
                                tooltip: 'Drop',
                                iconSize: 15,
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                          () => widget.state
                                              .dropStash(stash.ref),
                                          'Dropped ${stash.ref}',
                                        ),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

/// Tags list with create and delete. Tags are local unless the user pushes
/// them with git; the dialog never pushes.
class _TagsDialog extends StatefulWidget {
  final AppState state;

  const _TagsDialog({required this.state});

  @override
  State<_TagsDialog> createState() => _TagsDialogState();
}

class _TagsDialogState extends State<_TagsDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _message = TextEditingController();
  List<GitTag> _tags = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _name.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final tags = await widget.state.gitTags();
    if (!mounted) return;
    setState(() => _tags = tags);
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() => _busy = true);
    final error = await action();
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(error, style: const TextStyle(fontSize: 12))),
      );
    }
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AgColors.surface,
      title: const Text('Tags', style: TextStyle(fontSize: 14)),
      content: SizedBox(
        width: 560,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _name,
              style: const TextStyle(fontSize: 12),
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Tag name, e.g. v1.2.0',
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _message,
              style: const TextStyle(fontSize: 12),
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Annotated tag message (optional)',
              ),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _busy
                    ? null
                    : () async {
                        final name = _name.text.trim();
                        if (name.isEmpty) return;
                        await _run(() => widget.state.createGitTag(
                              name,
                              message: _message.text.trim(),
                            ));
                        if (mounted) {
                          _name.clear();
                          _message.clear();
                        }
                      },
                child: const Text('Create tag', style: TextStyle(fontSize: 12)),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _tags.isEmpty
                  ? const Text(
                      'No tags yet.',
                      style:
                          TextStyle(fontSize: 11.5, color: AgColors.textFaint),
                    )
                  : ListView.builder(
                      itemCount: _tags.length,
                      itemBuilder: (context, index) {
                        final tag = _tags[index];
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            tag.name,
                            style: const TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                            ),
                          ),
                          subtitle: Text(
                            [
                              if (tag.commit.isNotEmpty) tag.commit,
                              if (tag.date.isNotEmpty) tag.date,
                            ].join(' · '),
                            style: const TextStyle(
                              fontSize: 10,
                              color: AgColors.textFaint,
                            ),
                          ),
                          trailing: IconButton(
                            tooltip: 'Delete tag (local only)',
                            iconSize: 15,
                            onPressed: _busy
                                ? null
                                : () => _run(() =>
                                    widget.state.deleteGitTag(tag.name)),
                            icon: const Icon(Icons.delete_outline),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

/// Lists linked worktrees and can add or remove one. Removing never forces:
/// git refuses when the worktree has changes.
class _WorktreesDialog extends StatefulWidget {
  final AppState state;

  const _WorktreesDialog({required this.state});

  @override
  State<_WorktreesDialog> createState() => _WorktreesDialogState();
}

class _WorktreesDialogState extends State<_WorktreesDialog> {
  final TextEditingController _path = TextEditingController();
  final TextEditingController _branch = TextEditingController();
  List<GitWorktree> _worktrees = const [];
  bool _busy = false;
  bool _createBranch = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _path.dispose();
    _branch.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final worktrees = await widget.state.gitWorktrees();
    if (!mounted) return;
    setState(() => _worktrees = worktrees);
  }

  Future<void> _run(Future<String?> Function() action, String success) async {
    setState(() => _busy = true);
    final error = await action();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(error ?? success,
            style: const TextStyle(fontSize: 12)),
        duration: const Duration(seconds: 3),
      ),
    );
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final mainPath = _worktrees.isEmpty ? '' : _worktrees.first.path;
    return AlertDialog(
      backgroundColor: AgColors.surface,
      title: const Text('Worktrees', style: TextStyle(fontSize: 14)),
      content: SizedBox(
        width: 600,
        height: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _worktrees.isEmpty
                  ? const Text(
                      'No linked worktrees.',
                      style:
                          TextStyle(fontSize: 11.5, color: AgColors.textFaint),
                    )
                  : ListView.builder(
                      itemCount: _worktrees.length,
                      itemBuilder: (context, index) {
                        final worktree = _worktrees[index];
                        final isMain = worktree.path == mainPath;
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            worktree.path,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontFamily: 'monospace',
                            ),
                          ),
                          subtitle: Text(
                            [
                              if (worktree.branchLabel.isNotEmpty)
                                worktree.branchLabel,
                              if (worktree.head.isNotEmpty)
                                worktree.head.substring(0,
                                    worktree.head.length.clamp(0, 8)),
                            ].join(' · '),
                            style: const TextStyle(
                              fontSize: 10,
                              color: AgColors.textFaint,
                            ),
                          ),
                          trailing: isMain
                              ? const Text(
                                  'main',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: AgColors.textFaint,
                                  ),
                                )
                              : IconButton(
                                  tooltip: 'Remove worktree',
                                  iconSize: 15,
                                  onPressed: _busy
                                      ? null
                                      : () => _run(
                                            () => widget.state
                                                .removeGitWorktree(
                                                    worktree.path),
                                            'Removed worktree',
                                          ),
                                  icon: const Icon(Icons.delete_outline),
                                ),
                        );
                      },
                    ),
            ),
            const Divider(height: 18, color: AgColors.border),
            TextField(
              controller: _path,
              style: const TextStyle(fontSize: 12),
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'New worktree directory (absolute path)',
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _branch,
              style: const TextStyle(fontSize: 12),
              decoration: InputDecoration(
                isDense: true,
                hintText: _createBranch
                    ? 'New branch name'
                    : 'Existing branch (optional)',
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Checkbox(
                  value: _createBranch,
                  onChanged: (value) =>
                      setState(() => _createBranch = value ?? false),
                  visualDensity: VisualDensity.compact,
                ),
                const Text(
                  'Create the branch',
                  style: TextStyle(fontSize: 11.5),
                ),
                const Spacer(),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run(
                            widget.state.pruneGitWorktrees,
                            'Pruned stale worktrees',
                          ),
                  child: const Text('Prune', style: TextStyle(fontSize: 11)),
                ),
                FilledButton(
                  onPressed: _busy || _path.text.trim().isEmpty
                      ? null
                      : () async {
                          await _run(
                            () => widget.state.addGitWorktree(
                              _path.text.trim(),
                              branch: _branch.text.trim(),
                              createBranch: _createBranch,
                            ),
                            'Added worktree',
                          );
                          if (mounted) {
                            _path.clear();
                            _branch.clear();
                          }
                        },
                  child:
                      const Text('Add worktree', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

/// Submodule list with explicit update. The app never initializes submodules
/// silently; this button is the only path.
class _SubmodulesDialog extends StatefulWidget {
  final AppState state;

  const _SubmodulesDialog({required this.state});

  @override
  State<_SubmodulesDialog> createState() => _SubmodulesDialogState();
}

class _SubmodulesDialogState extends State<_SubmodulesDialog> {
  List<GitSubmodule> _modules = const [];
  bool _busy = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final modules = await widget.state.gitSubmodules();
    if (!mounted) return;
    setState(() {
      _modules = modules;
      _loading = false;
    });
  }

  Future<void> _update() async {
    setState(() => _busy = true);
    final error = await widget.state.updateGitSubmodules();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          error ?? 'Submodules updated',
          style: const TextStyle(fontSize: 12),
        ),
        duration: const Duration(seconds: 3),
      ),
    );
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AgColors.surface,
      title: const Text('Submodules', style: TextStyle(fontSize: 14)),
      content: SizedBox(
        width: 560,
        height: 360,
        child: _loading
            ? const Text(
                'Reading submodules…',
                style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
              )
            : _modules.isEmpty
                ? const Text(
                    'This repository has no submodules.',
                    style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
                  )
                : ListView.builder(
                    itemCount: _modules.length,
                    itemBuilder: (context, index) {
                      final module = _modules[index];
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          module.path,
                          style: const TextStyle(
                            fontSize: 12,
                            fontFamily: 'monospace',
                          ),
                        ),
                        subtitle: Text(
                          [
                            module.stateLabel,
                            if (module.commit.isNotEmpty)
                              module.commit.substring(
                                  0, module.commit.length.clamp(0, 8)),
                            if (module.describe.isNotEmpty) module.describe,
                          ].join(' · '),
                          style: const TextStyle(
                            fontSize: 10,
                            color: AgColors.textFaint,
                          ),
                        ),
                      );
                    },
                  ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: _busy || _modules.isEmpty ? null : _update,
          child: const Text(
            'Update all (init + checkout)',
            style: TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }
}


/// HTTPS token management. Tokens live in the vault; the dialog says exactly
/// where and never writes the value into the repository or settings.
class _CredentialsDialog extends StatefulWidget {
  final AppState state;

  const _CredentialsDialog({required this.state});

  @override
  State<_CredentialsDialog> createState() => _CredentialsDialogState();
}

class _CredentialsDialogState extends State<_CredentialsDialog> {
  final TextEditingController _token = TextEditingController();
  GitRemote? _remote;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final remote = await widget.state.currentGitRemote();
    if (!mounted) return;
    setState(() {
      _remote = remote;
      _loading = false;
    });
  }

  void _snack(String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        duration: const Duration(seconds: 4),
      ),
    );
  }

  Future<void> _save() async {
    final remote = _remote;
    if (remote == null) return;
    setState(() => _busy = true);
    final error = await widget.state.storeGitToken(remote, _token.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (error != null) {
      _snack(error);
      return;
    }
    _token.clear();
    _snack('Token stored for ${remote.host} in '
        '${widget.state.gitTokenBackend}.');
    await _load();
  }

  Future<void> _clear() async {
    final remote = _remote;
    if (remote == null) return;
    setState(() => _busy = true);
    await widget.state.clearGitToken(remote);
    if (!mounted) return;
    setState(() => _busy = false);
    _snack('Removed the stored token for ${remote.host}.');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final remote = _remote;
    final stored = widget.state.gitTokenStored(remote);
    final method = remote == null
        ? GitAuthMethod.unknown
        : stored
            ? GitAuthMethod.httpsToken
            : remote.method;
    return AlertDialog(
      backgroundColor: AgColors.surface,
      title: const Text('Git credentials', style: TextStyle(fontSize: 14)),
      content: SizedBox(
        width: 560,
        child: _loading
            ? const Text(
                'Reading the origin remote…',
                style: TextStyle(fontSize: 11.5, color: AgColors.textFaint),
              )
            : remote == null
                ? const Text(
                    'This repository has no origin remote. Add one with git '
                    'before storing credentials.',
                    style: TextStyle(fontSize: 11.5, color: AgColors.textDim),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        remote.displayUrl,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          color: AgColors.textDim,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Auth method: ${gitAuthMethodLabel(method)}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        remote.isHttps
                            ? 'A token saved here is used for push, pull and '
                                'fetch. It lives in the credential vault '
                                '(${widget.state.gitTokenBackend}), never in the '
                                'repository or settings.json, and it is passed '
                                'to one git process through the environment. '
                                '${widget.state.fs.isRemote ? 'Remote workspaces are not supported: configure the helper on the host instead.' : ''}'
                            : 'This remote uses '
                                '${gitAuthMethodLabel(remote.method)}. The app '
                                'does not need or store a token for it: make '
                                'sure the key is loaded (ssh-add) or the key '
                                'file is available to git.',
                        style: const TextStyle(
                          fontSize: 11.5,
                          height: 1.45,
                          color: AgColors.textFaint,
                        ),
                      ),
                      if (remote.embeddedCredentials) ...[
                        const SizedBox(height: 8),
                        const Text(
                          'The remote URL contains a username and password. '
                          'That secret is stored in .git/config (the '
                          'repository). Remove it with `git remote set-url` and '
                          'store the token here instead.',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.45,
                            color: AgColors.amber,
                          ),
                        ),
                      ],
                      if (remote.isHttps && !widget.state.fs.isRemote) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _token,
                          obscureText: true,
                          style: const TextStyle(fontSize: 12),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: stored
                                ? 'Replace the stored token'
                                : 'Personal access token',
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: _busy || !remote.isHttps
                                  ? null
                                  : _save,
                              child: Text(
                                stored ? 'Replace token' : 'Save token',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            if (stored) ...[
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: _busy ? null : _clear,
                                child: Text(
                                  'Clear stored token',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AgColors.amber,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

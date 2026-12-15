import 'package:flutter/material.dart';

import '../../core/services/git.dart';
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
          if (status.stagedChanges.isNotEmpty) ...[
            _GroupHeader(
              label: 'Staged',
              count: status.stagedChanges.length,
              actionLabel: 'Unstage all',
              onAction: _busy
                  ? null
                  : () => _run(state.unstageAllGit, 'Unstaged all'),
            ),
            for (final change in status.stagedChanges)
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
          if (status.unstagedChanges.isNotEmpty) ...[
            _GroupHeader(
              label: 'Changes',
              count: status.unstagedChanges.length,
              actionLabel: 'Stage all',
              onAction:
                  _busy ? null : () => _run(state.stageAllGit, 'Staged all'),
            ),
            for (final change in status.unstagedChanges)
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
          if (status.stagedChanges.isNotEmpty)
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
    required this.actionLabel,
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

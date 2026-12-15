import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/services/search.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

/// Workspace-wide search, opened from the palette, the rail or Ctrl/Cmd+Shift+F.
Future<void> showSearchPanel(BuildContext context, AppState state) {
  return showDialog<void>(
    context: context,
    builder: (context) => SearchPanel(state: state),
  );
}

class SearchPanel extends StatefulWidget {
  final AppState state;
  const SearchPanel({super.key, required this.state});

  @override
  State<SearchPanel> createState() => _SearchPanelState();
}

class _SearchPanelState extends State<SearchPanel> {
  final TextEditingController _query = TextEditingController();
  final TextEditingController _replace = TextEditingController();
  final TextEditingController _include = TextEditingController();
  final FocusNode _focus = FocusNode();
  WorkspaceSearchResult? _result;
  String? _error;
  bool _searching = false;
  bool _caseSensitive = false;
  bool _regex = false;
  bool _showReplace = false;

  String get _workspace => widget.state.settings.workspacePath;

  @override
  void dispose() {
    _query.dispose();
    _replace.dispose();
    _include.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final query = _query.text.trim();
    if (query.isEmpty) return;
    setState(() {
      _searching = true;
      _error = null;
    });
    final result = widget.state.fs.isRemote
        ? await searchWorkspaceFs(
            widget.state.fs,
            query,
            caseSensitive: _caseSensitive,
            regex: _regex,
          )
        : await searchWorkspace(
            _workspace,
            query,
            caseSensitive: _caseSensitive,
            regex: _regex,
            include: _include.text,
          );
    if (!mounted) return;
    setState(() {
      _searching = false;
      _result = result;
      _error = result.error;
    });
  }

  Future<void> _replaceAll() async {
    final result = _result;
    if (result == null || result.hits.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AgColors.surface,
        title: const Text('Replace in workspace'),
        content: SizedBox(
          width: 420,
          child: Text(
            'Replace "${_query.text.trim()}" with "${_replace.text}" in '
            '${result.filesMatched} file${result.filesMatched == 1 ? '' : 's'}?\n\n'
            'This rewrites files on disk and cannot be undone from this dialog.',
            style: const TextStyle(fontSize: 12, height: 1.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AgColors.red),
            child: const Text('Replace all'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final summary = widget.state.fs.isRemote
        ? await replaceInWorkspaceFs(
            widget.state.fs,
            _query.text.trim(),
            _replace.text,
            caseSensitive: _caseSensitive,
            regex: _regex,
            only: result.hits.map((hit) => hit.path).toSet().toList(),
          )
        : await replaceInWorkspace(
            _workspace,
            _query.text.trim(),
            _replace.text,
            caseSensitive: _caseSensitive,
            regex: _regex,
            include: _include.text,
            only: result.hits.map((hit) => hit.path).toSet().toList(),
          );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          summary.error ??
              'Replaced ${summary.replacements} occurrence'
                  '${summary.replacements == 1 ? '' : 's'} in '
                  '${summary.files} file${summary.files == 1 ? '' : 's'}.',
        ),
      ),
    );
    await _run();
  }

  void _open(SearchHit hit) {
    Navigator.of(context).pop();
    widget.state.openInEditor(hit.path, line: hit.line);
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Dialog(
      alignment: Alignment.topCenter,
      backgroundColor: AgColors.surface,
      insetPadding: const EdgeInsets.only(top: 90, left: 60, right: 60),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AgColors.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    Navigator.of(context).pop(),
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
                child: Row(
                  children: [
                    const Icon(Icons.search, size: 16, color: AgColors.textDim),
                    const SizedBox(width: 9),
                    Expanded(
                      child: TextField(
                        controller: _query,
                        focusNode: _focus,
                        autofocus: true,
                        style: const TextStyle(fontSize: 13),
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          isDense: true,
                          hintText: 'Search the workspace…',
                        ),
                        onSubmitted: (_) => _run(),
                      ),
                    ),
                    _Toggle(
                      label: 'Aa',
                      active: _caseSensitive,
                      tooltip: 'Match case',
                      onPressed: () => setState(
                        () => _caseSensitive = !_caseSensitive,
                      ),
                    ),
                    _Toggle(
                      label: '.*',
                      active: _regex,
                      tooltip: 'Use a regular expression',
                      onPressed: () => setState(() => _regex = !_regex),
                    ),
                    _Toggle(
                      label: 'R',
                      active: _showReplace,
                      tooltip: 'Show replace',
                      onPressed: () => setState(
                        () => _showReplace = !_showReplace,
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
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _include,
                      style: const TextStyle(fontSize: 11.5),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: 'files to include, e.g. *.dart, *.ts',
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                      ),
                      onSubmitted: (_) => _run(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _searching ? null : _run,
                    style: FilledButton.styleFrom(
                      backgroundColor: AgColors.accent,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: Text(
                      _searching ? 'Searching…' : 'Search',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
            if (_showReplace)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _replace,
                        style: const TextStyle(fontSize: 12),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'Replace with…',
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: (result?.hits.isEmpty ?? true)
                          ? null
                          : _replaceAll,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: AgColors.red,
                      ),
                      child: const Text(
                        'Replace all',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            const Divider(height: 1, color: AgColors.border),
            if (_error != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                color: AgColors.red.withValues(alpha: 0.12),
                child: Text(
                  _error!,
                  style: const TextStyle(fontSize: 11.5, color: AgColors.red),
                ),
              ),
            Flexible(child: _results(result)),
            if (result != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: Row(
                  children: [
                    Text(
                      result.isEmpty
                          ? 'No results.'
                          : '${result.hits.length} match'
                              '${result.hits.length == 1 ? '' : 'es'} in '
                              '${result.filesMatched} file'
                              '${result.filesMatched == 1 ? '' : 's'}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AgColors.textFaint,
                      ),
                    ),
                    if (result.truncated) ...[
                      const SizedBox(width: 8),
                      const Text(
                        '· truncated',
                        style: TextStyle(
                          fontSize: 11,
                          color: AgColors.amber,
                        ),
                      ),
                    ],
                    const Spacer(),
                    Text(
                      '${result.filesScanned} files scanned',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AgColors.textFaint,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _results(WorkspaceSearchResult? result) {
    if (result == null) {
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Text(
          'Type a query and press Enter. Directories such as .git, build and '
          'node_modules are skipped.',
          style: TextStyle(fontSize: 12, color: AgColors.textFaint),
        ),
      );
    }
    if (result.error != null) return const SizedBox(height: 8);
    final hits = result.hits;
    if (hits.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'No matches.',
          style: TextStyle(fontSize: 12, color: AgColors.textFaint),
        ),
      );
    }
    return ListView.builder(
      shrinkWrap: true,
      itemCount: hits.length,
      itemBuilder: (context, index) {
        final hit = hits[index];
        final showPath = index == 0 || hits[index - 1].path != hit.path;
        return InkWell(
          onTap: () => _open(hit),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (showPath)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 2),
                    child: Text(
                      hit.path,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AgColors.accent,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 42,
                      child: Text(
                        '${hit.line}',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AgColors.textFaint,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        hit.preview.trimLeft(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontFamily: 'monospace',
                          color: AgColors.textDim,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Toggle extends StatelessWidget {
  final String label;
  final bool active;
  final String tooltip;
  final VoidCallback onPressed;

  const _Toggle({
    required this.label,
    required this.active,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          margin: const EdgeInsets.only(right: 4),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          decoration: BoxDecoration(
            color: active ? AgColors.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: active ? AgColors.accent : AgColors.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontFamily: 'monospace',
              color: active ? AgColors.accent : AgColors.textDim,
            ),
          ),
        ),
      ),
    );
  }
}

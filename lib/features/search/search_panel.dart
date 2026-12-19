import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/services/diagnostics.dart';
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

  /// Multi-root search scope: `all`, `primary`, or an extra root id. Empty
  /// means "all roots" (or the only root when there is just one).
  String _scope = '';

  /// Locations (`path:line:column`) the next replace should touch. Reset to
  /// every hit after each search, so the default is still "replace all".
  Set<String> _selected = {};

  String get _workspace => widget.state.settings.workspacePath;

  List<String> get _ignore => widget.state.searchIgnoreList;

  List<SearchRoot> get _roots => widget.state.workspaceSearchRoots;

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
    final roots = _roots;
    final result = widget.state.fs.isRemote
        ? await searchWorkspaceFs(
            widget.state.fs,
            query,
            caseSensitive: _caseSensitive,
            regex: _regex,
          )
        : roots.length <= 1
        ? await searchWorkspace(
            _workspace,
            query,
            caseSensitive: _caseSensitive,
            regex: _regex,
            include: _include.text,
            ignore: _ignore,
          )
        : await searchWorkspaceRoots(
            roots,
            query,
            scopeId: _scope,
            qualify: true,
            caseSensitive: _caseSensitive,
            regex: _regex,
            include: _include.text,
            ignore: _ignore,
          );
    if (!mounted) return;
    setState(() {
      _searching = false;
      _result = result;
      _error = result.error;
      _selected = result.hits.map((hit) => hit.location).toSet();
    });
  }

  List<SearchHit> get _selectedHits => (_result?.hits ?? const <SearchHit>[])
      .where((hit) => _selected.contains(hit.location))
      .toList();

  Future<void> _editIgnore() async {
    final controller = TextEditingController(
      text: widget.state.settings.searchIgnoreRules,
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AgColors.surface,
        title: const Text('Ignore rules'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'One name or glob per line (comma also works). A bare name '
                'skips that folder anywhere; globs match the path or file '
                'name. Built-in skips (.git, build, node_modules, binaries, '
                'oversized files) always apply.',
                style: TextStyle(fontSize: 11.5, height: 1.45),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                autofocus: true,
                minLines: 4,
                maxLines: 8,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                decoration: const InputDecoration(
                  hintText: 'generated\ndocs/archive/*\n*.g.dart',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save rules'),
          ),
        ],
      ),
    );
    final value = controller.text;
    controller.dispose();
    if (saved != true || !mounted) return;
    widget.state.setSearchIgnoreRules(value);
    await _run();
  }

  SearchHit _relativeHit(SearchHit hit) => SearchHit(
    path: hit.relative,
    line: hit.line,
    column: hit.column,
    preview: hit.preview,
    length: hit.length,
  );

  SearchRoot? _rootFor(String id) {
    for (final root in _roots) {
      if (root.id == id) return root;
    }
    return null;
  }

  /// Groups selected hits by workspace root for preview and replacement.
  Map<String, List<SearchHit>> _hitsByRoot(List<SearchHit> hits) {
    final grouped = <String, List<SearchHit>>{};
    for (final hit in hits) {
      final rootId = hit.rootId.isEmpty ? 'primary' : hit.rootId;
      grouped.putIfAbsent(rootId, () => []).add(_relativeHit(hit));
    }
    return grouped;
  }

  Future<ReplacePreview?> _previewSelected(
    List<SearchHit> hits,
    String query,
    String replacement,
  ) async {
    final roots = _roots;
    if (roots.length <= 1) {
      final preview = await previewReplaceInWorkspace(
        _workspace,
        query,
        replacement,
        caseSensitive: _caseSensitive,
        regex: _regex,
        include: _include.text,
        ignore: _ignore,
        hits: hits,
      );
      return preview;
    }
    final grouped = _hitsByRoot(hits);
    final entries = <ReplacePreviewEntry>[];
    var files = 0;
    var replacements = 0;
    var truncated = false;
    for (final entry in grouped.entries) {
      final root = _rootFor(entry.key) ?? _rootFor('primary');
      if (root == null) continue;
      final preview = await previewReplaceInWorkspace(
        root.path,
        query,
        replacement,
        caseSensitive: _caseSensitive,
        regex: _regex,
        include: _include.text,
        ignore: _ignore,
        hits: entry.value,
      );
      if (preview.error != null) return preview;
      files += preview.files;
      replacements += preview.replacements;
      truncated = truncated || preview.truncated;
      final prefix = root.id == 'primary' ? '' : '${root.name}/';
      for (final item in preview.entries) {
        entries.add(
          ReplacePreviewEntry(
            path: '$prefix${item.path}',
            line: item.line,
            before: item.before,
            after: item.after,
          ),
        );
      }
    }
    return ReplacePreview(
      entries: entries,
      files: files,
      replacements: replacements,
      truncated: truncated,
    );
  }

  Future<({int files, int replacements, String? error})> _replaceHits(
    List<SearchHit> hits,
    String query,
    String replacement,
  ) async {
    final roots = _roots;
    if (roots.length <= 1) {
      return replaceSelectedHits(
        _workspace,
        query,
        replacement,
        hits,
        caseSensitive: _caseSensitive,
        regex: _regex,
      );
    }
    final grouped = _hitsByRoot(hits);
    var files = 0;
    var replacements = 0;
    for (final entry in grouped.entries) {
      final root = _rootFor(entry.key) ?? _rootFor('primary');
      if (root == null) continue;
      final summary = await replaceSelectedHits(
        root.path,
        query,
        replacement,
        entry.value,
        caseSensitive: _caseSensitive,
        regex: _regex,
      );
      if (summary.error != null) {
        return (files: files, replacements: replacements, error: summary.error);
      }
      files += summary.files;
      replacements += summary.replacements;
    }
    return (files: files, replacements: replacements, error: null);
  }

  Future<void> _replaceSelected() async {
    final hits = _selectedHits;
    if (hits.isEmpty) return;
    final query = _query.text.trim();
    final replacement = _replace.text;
    ReplacePreview? preview;
    if (!widget.state.fs.isRemote) {
      preview = await _previewSelected(hits, query, replacement);
      if (!mounted) return;
      final error = preview?.error;
      if (error != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error)));
        return;
      }
    }
    final files = preview?.files ?? hits.map((hit) => hit.path).toSet().length;
    final replacements = preview?.replacements ?? hits.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AgColors.surface,
        title: Text('Replace in $files file${files == 1 ? '' : 's'}'),
        content: SizedBox(
          width: 620,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Replace "${_query.text.trim()}" with "$replacement" — '
                '$replacements occurrence${replacements == 1 ? '' : 's'}. '
                'This rewrites files on disk.',
                style: const TextStyle(fontSize: 12, height: 1.5),
              ),
              const SizedBox(height: 10),
              if (preview == null)
                Text(
                  'Remote workspace: the host performs the replacement; a '
                  'line preview is not available here.',
                  style: TextStyle(fontSize: 11.5, color: AgColors.textDim),
                )
              else ...[
                if (preview.entries.isEmpty)
                  Text(
                    'No selected occurrence still matches; nothing will be '
                    'written.',
                    style: TextStyle(fontSize: 11.5, color: AgColors.textDim),
                  )
                else
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final entry in preview.entries) ...[
                          Text(
                            '${entry.path}:${entry.line}',
                            style: TextStyle(
                              fontSize: 11,
                              color: AgColors.accent,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          _previewLine('- ${entry.before}', AgColors.red),
                          _previewLine('+ ${entry.after}', AgColors.green),
                          const SizedBox(height: 6),
                        ],
                      ],
                    ),
                  ),
                if (preview.truncated)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Preview capped at ${preview.entries.length} lines; '
                      'the counts above cover every selected occurrence.',
                      style: TextStyle(fontSize: 11, color: AgColors.amber),
                    ),
                  ),
              ],
            ],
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
            child: Text('Replace $replacements'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final summary = widget.state.fs.isRemote
        ? await replaceInWorkspaceFs(
            widget.state.fs,
            query,
            replacement,
            caseSensitive: _caseSensitive,
            regex: _regex,
            only: hits.map((hit) => hit.path).toSet().toList(),
          )
        : await _replaceHits(hits, query, replacement);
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

  Widget _previewLine(String text, Color color) => Padding(
    padding: const EdgeInsets.only(top: 2),
    child: Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 11.5, fontFamily: 'monospace', color: color),
    ),
  );

  Future<void> _open(SearchHit hit) async {
    final rootId = hit.rootId.isEmpty ? 'primary' : hit.rootId;
    final root = _rootFor(rootId);
    if (root != null && root.id != 'primary' && !widget.state.fs.isRemote) {
      String text;
      try {
        text = await File('${root.path}/${hit.relative}').readAsString();
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Cannot open ${hit.path}: $error')),
        );
        return;
      }
      if (!mounted) return;
      final lines = text.split('\n');
      final start = (hit.line - 4).clamp(1, lines.length).toInt();
      final end = (hit.line + 20).clamp(1, lines.length).toInt();
      final snippet = [
        for (var i = start; i <= end && i <= lines.length; i++)
          '$i: ${lines[i - 1]}',
      ].join('\n');
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          backgroundColor: AgColors.surface,
          title: Text(
            hit.path,
            style: TextStyle(fontSize: 13, color: AgColors.text),
          ),
          content: SizedBox(
            width: 720,
            height: 360,
            child: SingleChildScrollView(
              child: SelectableText(
                snippet,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.4,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }
    Navigator.of(context).pop();
    widget.state.openInEditor(hit.relative, line: hit.line);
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
        side: BorderSide(color: AgColors.border),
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
                    Icon(Icons.search, size: 16, color: AgColors.textDim),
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
                      onPressed: () =>
                          setState(() => _caseSensitive = !_caseSensitive),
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
                      onPressed: () =>
                          setState(() => _showReplace = !_showReplace),
                    ),
                    _Toggle(
                      label: 'I',
                      active: _ignore.isNotEmpty,
                      tooltip: 'Ignore rules',
                      onPressed: _editIgnore,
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
                  if (_roots.length > 1) ...[
                    SizedBox(
                      width: 128,
                      child: DropdownButton<String>(
                        value: _scope.isEmpty ? 'all' : _scope,
                        isExpanded: true,
                        isDense: true,
                        dropdownColor: AgColors.surface,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AgColors.textDim,
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: 'all',
                            child: Text('All roots'),
                          ),
                          for (final root in _roots)
                            DropdownMenuItem(
                              value: root.id,
                              child: Text(
                                root.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) => setState(
                          () => _scope = value == 'all' ? '' : (value ?? ''),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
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
                      onPressed: _selected.isEmpty ? null : _replaceSelected,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: AgColors.red,
                      ),
                      child: Text(
                        'Replace ${_selected.length}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            Divider(height: 1, color: AgColors.border),
            if (_error != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                color: AgColors.red.withValues(alpha: 0.12),
                child: Text(
                  () {
                    final issue = ActionableError.fromMessage(
                      _error!,
                      context: 'workspace search',
                    );
                    return '${issue.cause}\nNext: ${issue.nextStep}';
                  }(),
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.5,
                    color: AgColors.red,
                  ),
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
                      style: TextStyle(fontSize: 11, color: AgColors.textFaint),
                    ),
                    if (result.truncated) ...[
                      const SizedBox(width: 8),
                      Text(
                        '· truncated',
                        style: TextStyle(fontSize: 11, color: AgColors.amber),
                      ),
                    ],
                    const Spacer(),
                    TextButton(
                      onPressed: () => setState(() {
                        _selected = _selected.length == result.hits.length
                            ? <String>{}
                            : result.hits.map((hit) => hit.location).toSet();
                      }),
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: AgColors.textDim,
                      ),
                      child: Text(
                        _selected.length == result.hits.length
                            ? 'Select none'
                            : 'Select all',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                    Text(
                      '${result.filesScanned} files scanned',
                      style: TextStyle(fontSize: 11, color: AgColors.textFaint),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Empty, loading and failed search states. A search that finds nothing is
  /// normal and gets a concrete hint, not a bare "No results".
  Widget _stateView({
    required IconData icon,
    required String title,
    required String message,
    Widget? trailer,
  }) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 24, color: AgColors.textFaint),
              const SizedBox(height: 10),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: AgColors.textDim),
              ),
              const SizedBox(height: 4),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.5,
                  color: AgColors.textFaint,
                ),
              ),
              if (trailer != null) ...[const SizedBox(height: 10), trailer],
            ],
          ),
        ),
      ),
    );
  }

  Widget _results(WorkspaceSearchResult? result) {
    if (_searching) {
      return const Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    if (result == null) {
      return _stateView(
        icon: Icons.search,
        title: 'Search this workspace',
        message:
            'Type a query and press Enter. Directories such as .git, '
            'build and node_modules are skipped.',
      );
    }
    if (result.error != null) return const SizedBox(height: 8);
    final hits = result.hits;
    if (hits.isEmpty) {
      return _stateView(
        icon: Icons.search_off,
        title: 'No matches',
        message:
            'Nothing here matches “${_query.text.trim()}”. '
            '${_caseSensitive ? 'Case-sensitive search is on; ' : ''}'
            'widen the include filter or edit the ignore rules.',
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
                      style: TextStyle(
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
                      width: 26,
                      height: 22,
                      child: Checkbox(
                        value: _selected.contains(hit.location),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        side: BorderSide(color: AgColors.border, width: 1),
                        onChanged: (selected) => setState(() {
                          if (selected == true) {
                            _selected.add(hit.location);
                          } else {
                            _selected.remove(hit.location);
                          }
                        }),
                      ),
                    ),
                    const SizedBox(width: 4),
                    SizedBox(
                      width: 42,
                      child: Text(
                        '${hit.line}',
                        textAlign: TextAlign.right,
                        style: TextStyle(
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
                        style: TextStyle(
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

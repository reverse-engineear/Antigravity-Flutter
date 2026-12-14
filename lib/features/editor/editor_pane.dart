import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../core/services/workspace.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

class _EditorTab {
  final String path;
  final TextEditingController controller;
  final FocusNode focusNode;
  String saved;
  bool preview;

  _EditorTab(this.path, String content)
      : controller = TextEditingController(text: content),
        focusNode = FocusNode(),
        saved = content,
        preview = false;

  bool completing = false;

  String get title {
    final normalized = path.replaceAll('\\', '/');
    final slash = normalized.lastIndexOf('/');
    return slash < 0 ? normalized : normalized.substring(slash + 1);
  }

  bool get dirty => controller.text != saved;

  void dispose() {
    controller.dispose();
    focusNode.dispose();
  }

  /// Offset of the first character of 1-based [line].
  int offsetOfLine(int line) {
    if (line <= 1) return 0;
    final text = controller.text;
    var seen = 1;
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) != 0x0A) continue;
      seen++;
      if (seen == line) return i + 1;
    }
    return text.length;
  }
}

/// A lightweight workspace editor: file tree, tabs, save, and a Markdown
/// preview. It is deliberately not a full IDE — the agent produces the code,
/// this pane is where the user inspects and nudges it.
class EditorPane extends StatefulWidget {
  final AppState state;

  const EditorPane({super.key, required this.state});

  @override
  State<EditorPane> createState() => _EditorPaneState();
}

class _EditorPaneState extends State<EditorPane> {
  final List<_EditorTab> _tabs = [];
  final Set<String> _expanded = {'.'};
  WorkspaceEntry? _tree;
  bool _loading = false;
  String? _treeError;
  int _active = 0;
  int _handledSerial = 0;

  String get _workspace => widget.state.settings.workspacePath;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
    _handledSerial = widget.state.editorRequestSerial;
    _reloadTree();
    final request = widget.state.editorRequestPath;
    if (request != null && request.isNotEmpty) {
      final line = widget.state.editorRequestLine;
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(request, line: line));
    }
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    for (final tab in _tabs) {
      tab.dispose();
    }
    super.dispose();
  }

  void _onState() {
    if (!mounted) return;
    setState(() {});
    final serial = widget.state.editorRequestSerial;
    if (serial == _handledSerial) return;
    _handledSerial = serial;
    final path = widget.state.editorRequestPath;
    if (path != null && path.isNotEmpty) {
      final line = widget.state.editorRequestLine;
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(path, line: line));
    }
  }

  Future<void> _reloadTree() async {
    if (_workspace.trim().isEmpty) {
      setState(() {
        _tree = null;
        _treeError = 'No workspace configured. Set one in Settings.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _treeError = null;
    });
    try {
      final tree = await buildWorkspaceTree(_workspace);
      if (!mounted) return;
      setState(() {
        _tree = tree;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _treeError = '$error';
      });
    }
  }

  Future<void> _open(String path, {int line = 0}) async {
    final existing = _tabs.indexWhere((tab) => tab.path == path);
    if (existing >= 0) {
      setState(() => _active = existing);
      if (line > 0) _jumpTo(_tabs[existing], line);
      return;
    }
    final result = await readWorkspaceText(_workspace, path);
    if (!mounted) return;
    if (result.error != null) {
      _snack(result.error!);
      return;
    }
    final tab = _EditorTab(path, result.text ?? '');
    tab.controller.addListener(_onTextChanged);
    setState(() {
      _tabs.add(tab);
      _active = _tabs.length - 1;
    });
    _revealInTree(path);
    if (line > 0) _jumpTo(tab, line);
  }

  /// Moves the caret to [line] and focuses the field so it scrolls into view.
  void _jumpTo(_EditorTab tab, int line) {
    final offset = tab.offsetOfLine(line).clamp(0, tab.controller.text.length);
    tab.controller.selection = TextSelection.collapsed(offset: offset);
    tab.focusNode.requestFocus();
  }

  void _revealInTree(String path) {
    final parts = path.split('/');
    var prefix = '';
    for (final part in parts.take(parts.length - 1)) {
      prefix = prefix.isEmpty ? part : '$prefix/$part';
      _expanded.add(prefix);
    }
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  void _close(int index) {
    setState(() {
      _tabs[index].dispose();
      _tabs.removeAt(index);
      if (_active >= _tabs.length) _active = _tabs.length - 1;
      if (_active < 0) _active = 0;
    });
  }

  Future<void> _save() async {
    if (_tabs.isEmpty) return;
    final tab = _tabs[_active];
    final error =
        await widget.state.saveWorkspaceFile(tab.path, tab.controller.text);
    if (!mounted) return;
    if (error != null) {
      _snack(error);
      return;
    }
    setState(() => tab.saved = tab.controller.text);
    _snack('Saved ${tab.path}');
    _reloadTree();
  }

  /// Asks the selected model what to insert at the cursor and splices the
  /// result in. This is the editor's Supercomplete-style assist.
  Future<void> _complete() async {
    if (_tabs.isEmpty || widget.state.completing) return;
    final tab = _tabs[_active];
    final selection = tab.controller.selection;
    if (!selection.isValid) return;
    final text = tab.controller.text;
    final before = text.substring(0, selection.start);
    final after = text.substring(selection.end);
    setState(() => tab.completing = true);
    final insertion = await widget.state.completeInline(
      path: tab.path,
      before: before,
      after: after,
    );
    if (!mounted) return;
    setState(() => tab.completing = false);
    if (insertion.isEmpty) {
      _snack('No completion returned. Check the model and completion setting.');
      return;
    }
    tab.controller.value = TextEditingValue(
      text: before + insertion + after,
      selection:
          TextSelection.collapsed(offset: before.length + insertion.length),
    );
  }

  void _snack(String message) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tab = _tabs.isEmpty ? null : _tabs[_active];
    return Container(
      width: 540,
      color: AgColors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 50,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  const Icon(
                    Icons.code,
                    size: 15,
                    color: AgColors.textDim,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Editor',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  IconSquareButton(
                    icon: Icons.refresh,
                    tooltip: 'Reload file tree',
                    onPressed: _loading ? null : _reloadTree,
                  ),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Hide editor',
                    onPressed: widget.state.closeEditor,
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1, thickness: 1, color: AgColors.border),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 190,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _workspace.trim().isEmpty
                              ? 'No workspace'
                              : _basename(_workspace),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.5,
                            color: AgColors.textFaint,
                          ),
                        ),
                      ),
                      Expanded(child: _treeView()),
                    ],
                  ),
                ),
                const VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: AgColors.border,
                ),
                Expanded(
                  child: tab == null
                      ? const _EmptyEditor()
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _tabBar(),
                            const Divider(
                              height: 1,
                              thickness: 1,
                              color: AgColors.border,
                            ),
                            _toolbar(tab),
                            Expanded(child: _body(tab)),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _treeView() {
    if (_treeError != null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          _treeError!,
          style: const TextStyle(fontSize: 11, color: AgColors.textFaint),
        ),
      );
    }
    final tree = _tree;
    if (tree == null || _loading) {
      return const Center(
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: _treeRows(tree, 0),
    );
  }

  List<Widget> _treeRows(WorkspaceEntry entry, int depth) {
    final rows = <Widget>[];
    for (final child in entry.children) {
      final expanded = _expanded.contains(child.path);
      final active = _tabs.isNotEmpty && _tabs[_active].path == child.path;
      rows.add(
        InkWell(
          onTap: () {
            if (child.isDirectory) {
              setState(() {
                if (expanded) {
                  _expanded.remove(child.path);
                } else {
                  _expanded.add(child.path);
                }
              });
            } else {
              _open(child.path);
            }
          },
          child: Container(
            color: active ? AgColors.surfaceHi : Colors.transparent,
            padding: EdgeInsets.fromLTRB(8.0 + depth * 11, 4, 6, 4),
            child: Row(
              children: [
                Icon(
                  child.isDirectory
                      ? (expanded
                          ? Icons.keyboard_arrow_down
                          : Icons.keyboard_arrow_right)
                      : Icons.insert_drive_file_outlined,
                  size: 12,
                  color:
                      child.isDirectory ? AgColors.textDim : AgColors.textFaint,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    child.name,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: active ? AgColors.text : AgColors.textDim,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (child.isDirectory && expanded) {
        rows.addAll(_treeRows(child, depth + 1));
      }
    }
    return rows;
  }

  Widget _tabBar() {
    return Container(
      height: 32,
      color: AgColors.canvas,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (var i = 0; i < _tabs.length; i++)
            InkWell(
              onTap: () => setState(() => _active = i),
              child: Container(
                padding: const EdgeInsets.only(left: 12, right: 4),
                decoration: BoxDecoration(
                  color: i == _active ? AgColors.surface : Colors.transparent,
                  border: const Border(
                    right: BorderSide(color: AgColors.border, width: 1),
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      _tabs[i].title,
                      style: TextStyle(
                        fontSize: 11,
                        color: i == _active ? AgColors.text : AgColors.textDim,
                      ),
                    ),
                    if (_tabs[i].dirty)
                      const Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Icon(
                          Icons.circle,
                          size: 6,
                          color: AgColors.amber,
                        ),
                      ),
                    IconButton(
                      onPressed: () => _close(i),
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 22,
                        height: 22,
                      ),
                      icon: const Icon(
                        Icons.close,
                        size: 12,
                        color: AgColors.textFaint,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _toolbar(_EditorTab tab) {
    final previewable = tab.path.endsWith('.md') ||
        tab.path.endsWith('.markdown') ||
        tab.path.endsWith('.mdx');
    return Container(
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      color: AgColors.canvas,
      child: Row(
        children: [
          Expanded(
            child: Text(
              tab.path,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 10,
                color: AgColors.textFaint,
              ),
            ),
          ),
          if (previewable)
            IconSquareButton(
              icon: Icons.preview_outlined,
              tooltip: tab.preview ? 'Show source' : 'Preview Markdown',
              active: tab.preview,
              onPressed: () => setState(() => tab.preview = !tab.preview),
            ),
          IconSquareButton(
            icon: tab.completing ? Icons.hourglass_top : Icons.auto_awesome,
            tooltip: 'Complete at cursor (Ctrl/Cmd+Space)',
            active: tab.completing,
            onPressed: tab.completing ? null : _complete,
          ),
          IconSquareButton(
            icon: Icons.save_outlined,
            tooltip: 'Save (Ctrl/Cmd+S)',
            active: tab.dirty,
            onPressed: tab.dirty ? _save : null,
          ),
        ],
      ),
    );
  }

  Widget _body(_EditorTab tab) {
    if (tab.preview) {
      return Markdown(
        data: tab.controller.text,
        padding: const EdgeInsets.all(18),
        styleSheet: MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
          p: const TextStyle(fontSize: 12.5, height: 1.6),
          code: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
        ),
      );
    }
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
        const SingleActivator(LogicalKeyboardKey.space, control: true):
            _complete,
        const SingleActivator(LogicalKeyboardKey.space, meta: true): _complete,
      },
      child: Container(
        color: AgColors.canvas,
        child: TextField(
          controller: tab.controller,
          focusNode: tab.focusNode,
          maxLines: null,
          expands: true,
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 12,
            height: 1.5,
          ),
          decoration: const InputDecoration(
            border: InputBorder.none,
            contentPadding: EdgeInsets.all(14),
            hintText: 'Empty file',
          ),
        ),
      ),
    );
  }
}

class _EmptyEditor extends StatelessWidget {
  const _EmptyEditor();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.edit_note,
            size: 26,
            color: AgColors.textFaint,
          ),
          const SizedBox(height: 8),
          const Text(
            'Open a file from the tree',
            style: TextStyle(fontSize: 12, color: AgColors.textDim),
          ),
          const SizedBox(height: 3),
          Text(
            'or ask the agent to write one',
            style: TextStyle(
              fontSize: 11,
              color: AgColors.textFaint.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }
}

String _basename(String path) {
  final normalized = path.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
  final slash = normalized.lastIndexOf('/');
  return slash < 0 ? normalized : normalized.substring(slash + 1);
}

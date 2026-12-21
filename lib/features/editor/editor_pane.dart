import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../core/services/diff.dart';
import '../../core/services/editor_save.dart';
import '../../core/services/large_file.dart';
import '../../core/services/lsp.dart';
import '../../core/services/workspace.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

Duration _editorMotion(BuildContext context, [int ms = 160]) {
  final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
  return reduce ? Duration.zero : Duration(milliseconds: ms);
}

/// Text controller that underlines language-server diagnostics. Ranges are
/// LSP positions, so they are converted to offsets against the current text and
/// clipped against each other to keep the span tree valid.
class _DiagnosticsController extends TextEditingController {
  _DiagnosticsController({super.text});

  List<LspDiagnostic> diagnostics = const [];

  void setDiagnostics(List<LspDiagnostic> next) {
    if (_same(next, diagnostics)) return;
    diagnostics = next;
    notifyListeners();
  }

  static bool _same(List<LspDiagnostic> a, List<LspDiagnostic> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].message != b[i].message ||
          a[i].severity != b[i].severity ||
          a[i].range.start.line != b[i].range.start.line ||
          a[i].range.start.character != b[i].range.start.character ||
          a[i].range.end.line != b[i].range.end.line ||
          a[i].range.end.character != b[i].range.end.character) {
        return false;
      }
    }
    return true;
  }

  Color _color(LspSeverity severity) => switch (severity) {
    LspSeverity.error => AgColors.red,
    LspSeverity.warning => AgColors.amber,
    LspSeverity.information => AgColors.accent,
    LspSeverity.hint => AgColors.textFaint,
  };

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (diagnostics.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final ranges = <({int start, int end, Color color})>[];
    for (final diagnostic in diagnostics) {
      var start = offsetOfPosition(text, diagnostic.range.start);
      var end = offsetOfPosition(text, diagnostic.range.end);
      if (end <= start) end = (start + 1).clamp(0, text.length);
      if (start >= text.length) continue;
      ranges.add((start: start, end: end, color: _color(diagnostic.severity)));
    }
    if (ranges.isEmpty) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    ranges.sort((a, b) => a.start.compareTo(b.start));

    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final range in ranges) {
      final start = range.start.clamp(cursor, text.length);
      final end = range.end.clamp(start, text.length);
      if (start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, start), style: style));
      }
      if (end > start) {
        spans.add(
          TextSpan(
            text: text.substring(start, end),
            style: (style ?? const TextStyle()).copyWith(
              decoration: TextDecoration.underline,
              decorationStyle: TextDecorationStyle.wavy,
              decorationColor: range.color,
            ),
          ),
        );
        cursor = end;
      } else {
        cursor = start;
      }
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: style));
    }
    return TextSpan(style: style, children: spans);
  }
}

class _EditorTab {
  final String path;
  final _DiagnosticsController controller;
  final FocusNode focusNode;
  final UndoHistoryController undo = UndoHistoryController();
  String saved;
  bool preview;

  _EditorTab(this.path, String content)
    : controller = _DiagnosticsController(text: content),
      focusNode = FocusNode(),
      saved = content,
      preview = false;

  /// The language server's name for this file, when one claimed it.
  String server = '';

  /// Whether the initial didOpen has been sent.
  bool synced = false;

  /// Disk text that no longer matches [saved] because the file changed outside
  /// the editor. Non-null until the user reloads or dismisses it.
  String? externalChange;

  /// True for a large-file preview: the text is a truncated prefix, so writing
  /// it back would corrupt the file. The field is read-only and save refuses.
  bool readOnly = false;

  /// Why the tab is read-only, shown in the banner.
  String readOnlyReason = '';

  /// Watches the file's parent for writes made by another process.
  StreamSubscription<FileSystemEvent>? watch;

  bool completing = false;

  String get title {
    final normalized = path.replaceAll('\\', '/');
    final slash = normalized.lastIndexOf('/');
    return slash < 0 ? normalized : normalized.substring(slash + 1);
  }

  bool get dirty => controller.text != saved;

  void dispose() {
    unawaited(watch?.cancel());
    controller.dispose();
    focusNode.dispose();
    undo.dispose();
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
    unawaited(_restoreBuffers());
    final request = widget.state.editorRequestPath;
    if (request != null && request.isNotEmpty) {
      final line = widget.state.editorRequestLine;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _open(request, line: line),
      );
    }
  }

  /// Reopens buffers that were dirty when the last session ended. The disk
  /// text stays as `saved`, so the restored tab is visibly unsaved and the
  /// user can diff it by saving or closing.
  Future<void> _restoreBuffers() async {
    final entries = widget.state.editorRecovery.entries;
    if (entries.isEmpty) return;
    var restored = 0;
    for (final entry in entries) {
      if (!mounted) return;
      if (_tabs.any((tab) => tab.path == entry.path)) continue;
      final result = await widget.state.fs.read(entry.path);
      if (!mounted) return;
      if (result.error != null) {
        // The file was deleted or the workspace changed; the buffer has no
        // useful base to save onto.
        await widget.state.clearEditorBuffer(entry.path);
        continue;
      }
      final disk = result.text ?? '';
      if (disk == entry.text) {
        // It was saved by another path; nothing to restore.
        await widget.state.clearEditorBuffer(entry.path);
        continue;
      }
      final tab = _EditorTab(entry.path, disk);
      tab.controller.text = entry.text;
      tab.controller.addListener(_onTextChanged);
      setState(() {
        _tabs.add(tab);
      });
      _revealInTree(entry.path);
      _startLsp(tab);
      _startWatch(tab);
      restored++;
    }
    if (!mounted || restored == 0) return;
    setState(() => _active = _tabs.length - 1);
    _snack(
      'Restored $restored unsaved buffer${restored == 1 ? '' : 's'} from the '
      'last session.',
    );
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    _lspTimer?.cancel();
    _recoveryTimer?.cancel();
    for (final tab in _tabs) {
      unawaited(widget.state.lspClose(tab.path));
      tab.dispose();
    }
    super.dispose();
  }

  void _onState() {
    if (!mounted) return;
    for (final tab in _tabs) {
      tab.controller.setDiagnostics(widget.state.lspDiagnostics(tab.path));
      if (tab.server.isEmpty) {
        tab.server = widget.state.lsp.configFor(tab.path)?.name ?? '';
      }
    }
    setState(() {});
    final serial = widget.state.editorRequestSerial;
    if (serial == _handledSerial) return;
    _handledSerial = serial;
    final path = widget.state.editorRequestPath;
    if (path != null && path.isNotEmpty) {
      final line = widget.state.editorRequestLine;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _open(path, line: line),
      );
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
      final tree = await widget.state.fs.tree();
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
    final result = await widget.state.fs.read(path);
    if (!mounted) return;
    if (result.error != null) {
      // A large text file still gets a bounded, read-only preview: the user
      // can inspect it and the agent can read it in slices, but the editor
      // never writes a truncated buffer back over the original.
      final preview = result.error!.contains('too large')
          ? await _previewLargeFile(path, result.error!)
          : null;
      if (!mounted) return;
      if (preview == null) {
        _snack(result.error!);
        return;
      }
      setState(() {
        _tabs.add(preview);
        _active = _tabs.length - 1;
      });
      _revealInTree(path);
      _snack('Opened a read-only preview of $path');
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
    _startLsp(tab);
    _startWatch(tab);
  }

  /// Reads the head of a file that is over the normal open cap. The preview is
  /// capped at 2 MiB of text and marked read-only; anything past the hard cap
  /// yields null and the caller keeps the original error.
  Future<_EditorTab?> _previewLargeFile(String path, String reason) async {
    final result = await widget.state.fs.read(path, maxBytes: kEditorHardCap);
    if (result.text == null) return null;
    final preview = previewPrefix(result.text!);
    final tab = _EditorTab(path, preview.text);
    tab.readOnly = true;
    tab.readOnlyReason = largeFileNotice(reason, truncated: preview.truncated);
    return tab;
  }

  /// Moves the caret to [line] and focuses the field so it scrolls into view.
  void _jumpTo(_EditorTab tab, int line) {
    final offset = tab.offsetOfLine(line).clamp(0, tab.controller.text.length);
    tab.controller.selection = TextSelection.collapsed(offset: offset);
    tab.focusNode.requestFocus();
  }

  /// Watches one open file (not the whole tree) for external writes. The
  /// watcher only raises a notice; it never replaces the buffer, because
  /// silently reloading would throw away the user's unsaved typing.
  void _startWatch(_EditorTab tab) {
    final fs = widget.state.fs;
    if (fs.isRemote) return;
    final absolute = resolveInsideWorkspace(fs.root, tab.path);
    if (absolute == null) return;
    try {
      tab.watch = File(absolute).watch().listen((event) async {
        if (event.type != FileSystemEvent.modify &&
            event.type != FileSystemEvent.create) {
          return;
        }
        final result = await widget.state.fs.read(tab.path);
        if (!mounted || result.error != null) return;
        final text = result.text;
        if (text == null) return;
        if (text == tab.saved || text == tab.controller.text) return;
        setState(() => tab.externalChange = text);
      });
    } catch (_) {
      // Watching is best-effort (network mounts, inotify limits).
    }
  }

  void _reloadFromDisk(_EditorTab tab) {
    final text = tab.externalChange;
    if (text == null) return;
    setState(() {
      tab.controller.text = text;
      tab.saved = text;
      tab.externalChange = null;
    });
    unawaited(widget.state.clearEditorBuffer(tab.path));
    unawaited(widget.state.lspClose(tab.path));
    tab.synced = false;
    _startLsp(tab);
    _snack('Reloaded ${tab.path} from disk');
  }

  void _revealInTree(String path) {
    final parts = path.split('/');
    var prefix = '';
    for (final part in parts.take(parts.length - 1)) {
      prefix = prefix.isEmpty ? part : '$prefix/$part';
      _expanded.add(prefix);
    }
  }

  Timer? _lspTimer;

  Timer? _recoveryTimer;

  void _onTextChanged() {
    if (!mounted) return;
    setState(() {});
    if (_tabs.isEmpty) return;
    final tab = _tabs[_active];
    _lspTimer?.cancel();
    _lspTimer = Timer(const Duration(milliseconds: 350), () {
      if (!tab.synced) return;
      unawaited(widget.state.lspChange(tab.path, tab.controller.text));
    });
    _recoveryTimer?.cancel();
    _recoveryTimer = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      unawaited(
        tab.dirty
            ? widget.state.stashEditorBuffer(tab.path, tab.controller.text)
            : widget.state.clearEditorBuffer(tab.path),
      );
    });
  }

  /// Starts the language server for [tab] (lazily, on first open) and sends the
  /// initial didOpen once it is running.
  Future<void> _startLsp(_EditorTab tab) async {
    // A truncated preview must never be sent to the language server as if it
    // were the whole document; the server would report bogus diagnostics.
    if (tab.readOnly) return;
    await widget.state.lspOpen(tab.path, tab.controller.text);
    if (!mounted) return;
    tab.synced = true;
    final server = widget.state.lsp.runningServers;
    if (server.isNotEmpty && mounted) {
      setState(() {
        tab.server = widget.state.lsp.configFor(tab.path)?.name ?? '';
      });
    }
  }

  Future<void> _close(int index) async {
    if (index < 0 || index >= _tabs.length) return;
    final closing = _tabs[index];
    if (closing.dirty) {
      setState(() => _active = index);
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AgColors.surface,
          title: Text('Close ${closing.title}?'),
          content: const Text('This buffer has unsaved changes.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop('cancel'),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop('discard'),
              child: const Text('Discard'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop('save'),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (!mounted || choice == null || choice == 'cancel') return;
      if (choice == 'save') {
        await _save();
        if (!mounted || closing.dirty) return;
      } else {
        await widget.state.clearEditorBuffer(closing.path);
      }
    }
    unawaited(widget.state.lspClose(closing.path));
    setState(() {
      closing.dispose();
      _tabs.removeAt(index);
      if (_active >= _tabs.length) _active = _tabs.length - 1;
      if (_active < 0) _active = 0;
    });
  }

  Future<void> _save() async {
    if (_tabs.isEmpty) return;
    final tab = _tabs[_active];
    if (tab.readOnly) {
      _snack('This is a read-only preview; the file was not modified.');
      return;
    }
    if (widget.state.settings.formatOnSave) {
      final formatted = await widget.state.lspFormat(
        tab.path,
        tab.controller.text,
      );
      if (!mounted) return;
      if (formatted != null && formatted != tab.controller.text) {
        final caret = tab.controller.selection.baseOffset.clamp(
          0,
          formatted.length,
        );
        tab.controller.value = TextEditingValue(
          text: formatted,
          selection: TextSelection.collapsed(offset: caret),
        );
      }
    }
    var result = await writeEditorBuffer(
      fs: widget.state.fs,
      path: tab.path,
      buffer: tab.controller.text,
      saved: tab.saved,
    );
    if (!mounted) return;
    if (result.conflicted) {
      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AgColors.surface,
          title: Text('${tab.title} changed on disk'),
          content: const Text(
            'The file was modified outside the editor after you opened it. '
            'Overwriting discards those changes.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop('cancel'),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop('reload'),
              child: const Text('Reload from disk'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop('overwrite'),
              child: const Text('Overwrite'),
            ),
          ],
        ),
      );
      if (!mounted || choice == null || choice == 'cancel') return;
      if (choice == 'reload') {
        tab.externalChange = result.conflictText;
        _reloadFromDisk(tab);
        return;
      }
      result = await writeEditorBuffer(
        fs: widget.state.fs,
        path: tab.path,
        buffer: tab.controller.text,
        saved: tab.saved,
        force: true,
      );
      if (!mounted) return;
    }
    if (result.error != null) {
      _snack(result.error!);
      return;
    }
    setState(() {
      tab.saved = tab.controller.text;
      tab.externalChange = null;
    });
    unawaited(widget.state.clearEditorBuffer(tab.path));
    _snack('Saved ${tab.path}');
    unawaited(widget.state.lspSave(tab.path, tab.controller.text));
    _reloadTree();
  }

  /// Asks the language server for completions at the caret and inserts the
  /// chosen item. Falls back to a hint when no server handles the file.
  Future<void> _lspComplete() async {
    if (_tabs.isEmpty) return;
    final tab = _tabs[_active];
    final selection = tab.controller.selection;
    if (!selection.isValid) return;
    final text = tab.controller.text;
    final result = await widget.state.lspCompletions(
      tab.path,
      selection.start,
      text,
    );
    if (!mounted) return;
    if (result.error.isNotEmpty) {
      _snack(result.error);
      return;
    }
    if (result.isEmpty) {
      _snack(
        result.server.isEmpty
            ? 'No language server handles ${tab.title}.'
            : '${result.server} returned no completions here.',
      );
      return;
    }
    final chosen = await showDialog<LspCompletion>(
      context: context,
      builder: (context) => _CompletionDialog(
        items: result.items,
        server: result.server,
        path: tab.path,
      ),
    );
    if (chosen == null || !mounted) return;
    final start = selection.start;
    final end = selection.end;
    final insertion = chosen.text;
    tab.controller.value = TextEditingValue(
      text: text.replaceRange(start, end, insertion),
      selection: TextSelection.collapsed(offset: start + insertion.length),
    );
    tab.focusNode.requestFocus();
  }

  /// Applies the language server's formatting to the whole document.
  Future<void> _formatDocument() async {
    if (_tabs.isEmpty) return;
    final tab = _tabs[_active];
    final before = tab.controller.text;
    final formatted = await widget.state.lspFormat(tab.path, before);
    if (!mounted) return;
    if (formatted == null) {
      _snack('No formatter is available for ${tab.title}.');
      return;
    }
    if (formatted == before) {
      _snack('Already formatted.');
      return;
    }
    final caret = tab.controller.selection.baseOffset.clamp(
      0,
      formatted.length,
    );
    tab.controller.value = TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: caret),
    );
    _snack('Formatted ${tab.title}');
  }

  /// Jumps to the definition of the symbol under the caret.
  Future<void> _goToDefinition() async {
    if (_tabs.isEmpty) return;
    final tab = _tabs[_active];
    final selection = tab.controller.selection;
    if (!selection.isValid) return;
    final text = tab.controller.text;
    final locations = await widget.state.lspDefinition(
      tab.path,
      selection.start,
      text,
    );
    if (!mounted) return;
    if (locations.isEmpty) {
      _snack('No definition found.');
      return;
    }
    final location = locations.first;
    final target = uriToPath(_workspace, location.uri);
    if (target == null) {
      _snack('The definition is outside the workspace: ${location.uri}');
      return;
    }
    await _open(target, line: location.range.start.line + 1);
    if (!mounted) return;
    _snack('Definition: $target:${location.range.start.line + 1}');
  }

  /// Shows the current file's diagnostics; picking one moves the caret there.
  Future<void> _showDiagnostics() async {
    if (_tabs.isEmpty) return;
    final tab = _tabs[_active];
    final diagnostics = widget.state.lspDiagnostics(tab.path);
    final picked = await showDialog<LspDiagnostic>(
      context: context,
      builder: (context) => _DiagnosticsDialog(
        diagnostics: diagnostics,
        path: tab.path,
        server: tab.server,
      ),
    );
    if (picked == null || !mounted) return;
    _jumpTo(tab, picked.line);
    final offset = tab.offsetOfLine(picked.line) + picked.column - 1;
    tab.controller.selection = TextSelection.collapsed(
      offset: offset.clamp(0, tab.controller.text.length),
    );
  }

  /// Shows the buffer against the last saved version, with an option to drop
  /// the unsaved edits.
  Future<void> _showChanges() async {
    if (_tabs.isEmpty) return;
    final tab = _tabs[_active];
    final before = tab.saved;
    final after = tab.controller.text;
    if (before == after) {
      _snack('No unsaved changes in ${tab.title}.');
      return;
    }
    final revert = await showDialog<bool>(
      context: context,
      builder: (context) =>
          _DiffDialog(path: tab.path, before: before, after: after),
    );
    if (revert != true || !mounted) return;
    setState(() {
      tab.controller.value = TextEditingValue(
        text: before,
        selection: TextSelection.collapsed(offset: before.length),
      );
    });
    _snack('Reverted ${tab.title} to the saved version.');
  }

  /// Lists every reference to the symbol under the caret; picking one opens it.
  Future<void> _findReferences() async {
    if (_tabs.isEmpty) return;
    final tab = _tabs[_active];
    final selection = tab.controller.selection;
    if (!selection.isValid) return;
    final locations = await widget.state.lspReferences(
      tab.path,
      selection.start,
      tab.controller.text,
    );
    if (!mounted) return;
    if (locations.isEmpty) {
      _snack('No references found.');
      return;
    }
    final picked = await showDialog<LspLocation>(
      context: context,
      builder: (context) => _LocationsDialog(
        title: 'References (${locations.length})',
        locations: locations,
        workspace: _workspace,
      ),
    );
    if (picked == null || !mounted) return;
    await _openLocation(picked);
  }

  /// Renames the symbol under the caret; the server decides which files and
  /// ranges to touch.
  Future<void> _renameSymbol() async {
    if (_tabs.isEmpty) return;
    final tab = _tabs[_active];
    final selection = tab.controller.selection;
    if (!selection.isValid) return;
    final current = _identifierAt(tab.controller.text, selection.start);
    if (current.isEmpty) {
      _snack('Put the caret on a symbol to rename it.');
      return;
    }
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _RenameDialog(current: current, path: tab.path),
    );
    if (name == null || !mounted || name == current) return;
    final result = await widget.state.lspRename(
      tab.path,
      selection.start,
      tab.controller.text,
      name,
    );
    if (!mounted) return;
    if (result.error.isNotEmpty) {
      _snack(result.error);
      return;
    }
    if (result.edit.isEmpty) {
      _snack(
        tab.server.isEmpty
            ? 'No language server handles ${tab.title}.'
            : 'Renaming $current produced no edits.',
      );
      return;
    }
    if (result.edit.paths.length > 1) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => _WorkspaceEditDialog(
          title: 'Rename $current to $name',
          edit: result.edit,
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    final files = await _applyWorkspaceEdit(result.edit);
    if (!mounted) return;
    _snack(
      files == 0
          ? 'Nothing changed.'
          : 'Renamed $current to $name in $files file(s).',
    );
  }

  /// Lists quick fixes and refactors for the selection, then applies the one
  /// that was picked. Some servers answer with a command instead of edits.
  Future<void> _showCodeActions() async {
    if (_tabs.isEmpty) return;
    final tab = _tabs[_active];
    final selection = tab.controller.selection;
    if (!selection.isValid) return;
    final result = await widget.state.lspCodeActions(
      tab.path,
      selection.start,
      tab.controller.text,
      endOffset: selection.end,
    );
    if (!mounted) return;
    if (result.error.isNotEmpty) {
      _snack(result.error);
      return;
    }
    if (result.actions.isEmpty) {
      _snack(
        tab.server.isEmpty
            ? 'No language server handles ${tab.title}.'
            : 'No code actions here.',
      );
      return;
    }
    final action = await showDialog<LspCodeAction>(
      context: context,
      builder: (context) =>
          _CodeActionsDialog(actions: result.actions, path: tab.path),
    );
    if (action == null || !mounted) return;
    if (action.hasEdit) {
      final files = await _applyWorkspaceEdit(action.edit);
      if (!mounted) return;
      _snack(
        files == 0
            ? 'Nothing changed.'
            : 'Applied “${action.title}” in $files file(s).',
      );
      return;
    }
    if (action.hasCommand) {
      final error = await widget.state.lspExecuteCommand(
        tab.path,
        action.commandId,
        action.commandArguments,
      );
      if (!mounted) return;
      _snack(error.isEmpty ? 'Ran “${action.title}”.' : error);
      unawaited(widget.state.lspChange(tab.path, tab.controller.text));
      return;
    }
    _snack('“${action.title}” has nothing to apply.');
  }

  /// Writes [edit] into the open buffers and, for files that are not open,
  /// straight to the workspace through the configured filesystem.
  Future<int> _applyWorkspaceEdit(LspWorkspaceEdit edit) async {
    var files = 0;
    for (final path in edit.paths) {
      if (!mounted) break;
      _EditorTab? tab;
      for (final candidate in _tabs) {
        if (candidate.path == path) {
          tab = candidate;
          break;
        }
      }
      var before = tab?.controller.text;
      before ??= (await widget.state.fs.read(path)).text;
      if (before == null) continue;
      final after = edit.applyTo(path, before);
      if (after == null) continue;
      if (tab != null) {
        final target = tab;
        final caret = target.controller.selection.baseOffset.clamp(
          0,
          after.length,
        );
        target.controller.value = TextEditingValue(
          text: after,
          selection: TextSelection.collapsed(offset: caret),
        );
        setState(() {});
      } else {
        final error = await widget.state.saveWorkspaceFile(path, after);
        if (error != null) {
          _snack(error);
          continue;
        }
      }
      files++;
    }
    if (files > 0) _reloadTree();
    return files;
  }

  /// Word at [offset], for prefilling the rename field.
  static String _identifierAt(String text, int offset) {
    bool isWord(int code) =>
        (code >= 0x30 && code <= 0x39) ||
        (code >= 0x41 && code <= 0x5A) ||
        (code >= 0x61 && code <= 0x7A) ||
        code == 0x5F ||
        code == 0x24;
    if (text.isEmpty) return '';
    var start = offset.clamp(0, text.length);
    if (start == text.length || !isWord(text.codeUnitAt(start))) {
      if (start > 0 && isWord(text.codeUnitAt(start - 1))) start--;
    }
    if (start >= text.length || !isWord(text.codeUnitAt(start))) return '';
    var begin = start;
    var end = start;
    while (begin > 0 && isWord(text.codeUnitAt(begin - 1))) {
      begin--;
    }
    while (end < text.length && isWord(text.codeUnitAt(end))) {
      end++;
    }
    return text.substring(begin, end);
  }

  /// Lists the file's symbols; picking one jumps to it.
  Future<void> _showSymbols() async {
    if (_tabs.isEmpty) return;
    final tab = _tabs[_active];
    final symbols = await widget.state.lspSymbols(
      tab.path,
      tab.controller.text,
    );
    if (!mounted) return;
    if (symbols.isEmpty) {
      _snack(
        tab.server.isEmpty
            ? 'No language server handles ${tab.title}.'
            : '${tab.server} returned no symbols.',
      );
      return;
    }
    final picked = await showDialog<LspSymbol>(
      context: context,
      builder: (context) => _SymbolsDialog(symbols: symbols, path: tab.path),
    );
    if (picked == null || !mounted) return;
    await _openLocation(picked.location);
  }

  Future<void> _openLocation(LspLocation location) async {
    final target = uriToPath(_workspace, location.uri);
    if (target == null) {
      _snack('That location is outside the workspace: ${location.uri}');
      return;
    }
    await _open(target, line: location.range.start.line + 1);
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
      selection: TextSelection.collapsed(
        offset: before.length + insertion.length,
      ),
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
                  Icon(Icons.code, size: 15, color: AgColors.textDim),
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
          Divider(height: 1, thickness: 1, color: AgColors.border),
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
                          style: TextStyle(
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
                VerticalDivider(width: 1, thickness: 1, color: AgColors.border),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: _editorMotion(context, 180),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      final curved = CurvedAnimation(
                        parent: animation,
                        curve: Curves.easeOutCubic,
                      );
                      return FadeTransition(
                        opacity: curved,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0.015, 0),
                            end: Offset.zero,
                          ).animate(curved),
                          child: child,
                        ),
                      );
                    },
                    child: tab == null
                        ? const _EmptyEditor(key: ValueKey('editor-empty'))
                        : Column(
                            key: ValueKey('editor-${tab.path}'),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _tabBar(),
                              Divider(
                                height: 1,
                                thickness: 1,
                                color: AgColors.border,
                              ),
                              _toolbar(tab),
                              Expanded(
                                child: AnimatedSwitcher(
                                  duration: _editorMotion(context, 140),
                                  child: KeyedSubtree(
                                    key: ValueKey(
                                      'body-${tab.path}-${tab.preview}',
                                    ),
                                    child: _body(tab),
                                  ),
                                ),
                              ),
                            ],
                          ),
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
          style: TextStyle(fontSize: 11, color: AgColors.textFaint),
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
          child: AnimatedContainer(
            duration: _editorMotion(context, 130),
            curve: Curves.easeOut,
            color: active ? AgColors.surfaceHi : Colors.transparent,
            padding: EdgeInsets.fromLTRB(8.0 + depth * 11, 4, 6, 4),
            child: Row(
              children: [
                if (child.isDirectory)
                  AnimatedRotation(
                    turns: expanded ? 0.25 : 0,
                    duration: _editorMotion(context, 150),
                    child: Icon(
                      Icons.keyboard_arrow_right,
                      size: 12,
                      color: AgColors.textDim,
                    ),
                  )
                else
                  Icon(
                    Icons.insert_drive_file_outlined,
                    size: 12,
                    color: AgColors.textFaint,
                  ),
                const SizedBox(width: 4),
                Expanded(
                  child: AnimatedDefaultTextStyle(
                    duration: _editorMotion(context, 130),
                    style: TextStyle(
                      fontSize: 11,
                      color: active ? AgColors.text : AgColors.textDim,
                    ),
                    child: Text(child.name, overflow: TextOverflow.ellipsis),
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
              child: AnimatedContainer(
                duration: _editorMotion(context, 150),
                curve: Curves.easeOut,
                padding: const EdgeInsets.only(left: 12, right: 4),
                decoration: BoxDecoration(
                  color: i == _active ? AgColors.surface : Colors.transparent,
                  border: Border(
                    right: BorderSide(color: AgColors.border, width: 1),
                    top: BorderSide(
                      color: i == _active
                          ? AgColors.accent
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: _editorMotion(context, 150),
                      style: TextStyle(
                        fontSize: 11,
                        color: i == _active ? AgColors.text : AgColors.textDim,
                      ),
                      child: Text(_tabs[i].title),
                    ),
                    if (_tabs[i].dirty)
                      Padding(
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
                      icon: Icon(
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
    final previewable =
        tab.path.endsWith('.md') ||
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
              style: TextStyle(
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
            icon: Icons.format_align_left,
            tooltip: 'Format document (Shift+Alt+F)',
            onPressed: _formatDocument,
          ),
          IconSquareButton(
            icon: Icons.arrow_outward,
            tooltip: 'Go to definition (F12)',
            onPressed: _goToDefinition,
          ),
          _DiagnosticsBadge(
            diagnostics: widget.state.lspDiagnostics(tab.path),
            server: tab.server,
            onTap: _showDiagnostics,
          ),
          PopupMenuButton<String>(
            tooltip: 'Language features',
            padding: EdgeInsets.zero,
            icon: Icon(Icons.more_horiz, size: 15, color: AgColors.textDim),
            color: AgColors.surface,
            onSelected: (value) {
              switch (value) {
                case 'references':
                  _findReferences();
                case 'symbols':
                  _showSymbols();
                case 'format':
                  _formatDocument();
                case 'definition':
                  _goToDefinition();
                case 'problems':
                  _showDiagnostics();
                case 'rename':
                  _renameSymbol();
                case 'actions':
                  _showCodeActions();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'references',
                height: 32,
                child: Text(
                  'Find references  ⇧F12',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              PopupMenuItem(
                value: 'rename',
                height: 32,
                child: Text(
                  'Rename symbol  F2',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              PopupMenuItem(
                value: 'actions',
                height: 32,
                child: Text(
                  'Quick fix / refactor  ⌃.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              PopupMenuItem(
                value: 'symbols',
                height: 32,
                child: Text(
                  'Go to symbol  ⌃⇧O',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              PopupMenuItem(
                value: 'definition',
                height: 32,
                child: Text(
                  'Go to definition  F12',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              PopupMenuItem(
                value: 'format',
                height: 32,
                child: Text(
                  'Format document  ⇧⌥F',
                  style: TextStyle(fontSize: 12),
                ),
              ),
              PopupMenuItem(
                value: 'problems',
                height: 32,
                child: Text('Problems  ⌃⇧M', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          IconSquareButton(
            icon: Icons.playlist_add_check,
            tooltip: 'Complete from language server (Ctrl/Cmd+Space)',
            onPressed: _lspComplete,
          ),
          IconSquareButton(
            icon: tab.completing ? Icons.hourglass_top : Icons.auto_awesome,
            tooltip: 'AI completion at cursor (Ctrl/Cmd+Shift+Space)',
            active: tab.completing,
            onPressed: tab.completing ? null : _complete,
          ),
          IconSquareButton(
            icon: Icons.difference_outlined,
            tooltip: 'Changes in this file',
            active: tab.dirty,
            onPressed: _showChanges,
          ),
          ListenableBuilder(
            listenable: tab.undo,
            builder: (context, _) => Row(
              children: [
                IconSquareButton(
                  icon: Icons.undo_outlined,
                  tooltip: 'Undo (Ctrl/Cmd+Z)',
                  onPressed: tab.undo.value.canUndo ? tab.undo.undo : null,
                ),
                IconSquareButton(
                  icon: Icons.redo_outlined,
                  tooltip: 'Redo (Ctrl/Cmd+Shift+Z)',
                  onPressed: tab.undo.value.canRedo ? tab.undo.redo : null,
                ),
              ],
            ),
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

  Widget _statusBar(_EditorTab tab, List<LspDiagnostic> diagnostics) {
    final selection = tab.controller.selection;
    final offset = selection.isValid ? selection.baseOffset : 0;
    final position = positionOfOffset(tab.controller.text, offset);
    final errors = diagnostics.where((d) => d.isError).length;
    final warnings = diagnostics
        .where((d) => d.severity == LspSeverity.warning)
        .length;
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      color: AgColors.sidebar,
      child: Row(
        children: [
          Text(
            'Ln ${position.line + 1}, Col ${position.character + 1}',
            style: TextStyle(
              fontSize: 10,
              fontFamily: 'monospace',
              color: AgColors.textFaint,
            ),
          ),
          const Spacer(),
          if (tab.server.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(
                tab.server,
                style: TextStyle(fontSize: 10, color: AgColors.textFaint),
              ),
            ),
          if (errors > 0)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                children: [
                  Icon(Icons.error_outline, size: 11, color: AgColors.red),
                  const SizedBox(width: 3),
                  Text(
                    '$errors',
                    style: TextStyle(fontSize: 10, color: AgColors.red),
                  ),
                ],
              ),
            ),
          if (warnings > 0)
            Row(
              children: [
                Icon(
                  Icons.warning_amber_outlined,
                  size: 11,
                  color: AgColors.amber,
                ),
                const SizedBox(width: 3),
                Text(
                  '$warnings',
                  style: TextStyle(fontSize: 10, color: AgColors.amber),
                ),
              ],
            ),
          if (diagnostics.isEmpty && tab.server.isNotEmpty)
            Text(
              'no problems',
              style: TextStyle(fontSize: 10, color: AgColors.textFaint),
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
    final diagnostics = widget.state.lspDiagnostics(tab.path);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _save,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _save,
        const SingleActivator(LogicalKeyboardKey.space, control: true):
            _lspComplete,
        const SingleActivator(LogicalKeyboardKey.space, meta: true):
            _lspComplete,
        const SingleActivator(
          LogicalKeyboardKey.space,
          control: true,
          shift: true,
        ): _complete,
        const SingleActivator(
          LogicalKeyboardKey.space,
          meta: true,
          shift: true,
        ): _complete,
        const SingleActivator(LogicalKeyboardKey.f12): _goToDefinition,
        const SingleActivator(LogicalKeyboardKey.f2): _renameSymbol,
        const SingleActivator(LogicalKeyboardKey.period, control: true):
            _showCodeActions,
        const SingleActivator(LogicalKeyboardKey.period, meta: true):
            _showCodeActions,
        const SingleActivator(LogicalKeyboardKey.keyD, control: true): () {
          // Ctrl/Cmd+D opens the saved-vs-buffer comparison.
          _showChanges();
        },
        const SingleActivator(LogicalKeyboardKey.f12, shift: true):
            _findReferences,
        const SingleActivator(
          LogicalKeyboardKey.keyO,
          control: true,
          shift: true,
        ): _showSymbols,
        const SingleActivator(LogicalKeyboardKey.keyO, meta: true, shift: true):
            _showSymbols,
        const SingleActivator(LogicalKeyboardKey.keyD, meta: true): () {
          _showChanges();
        },
        const SingleActivator(LogicalKeyboardKey.keyF, shift: true, alt: true):
            _formatDocument,
        const SingleActivator(
          LogicalKeyboardKey.keyM,
          control: true,
          shift: true,
        ): _showDiagnostics,
      },
      child: Container(
        color: AgColors.canvas,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (tab.readOnly)
              Container(
                color: AgColors.accent.withValues(alpha: 0.12),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    Icon(Icons.lock_outline, size: 14, color: AgColors.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tab.readOnlyReason,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AgColors.accent.withValues(alpha: .95),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (tab.externalChange != null)
              Container(
                color: AgColors.amber.withValues(alpha: 0.14),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber, size: 14, color: AgColors.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'This file changed on disk. Your buffer was not '
                        'replaced.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AgColors.amber.withValues(alpha: .95),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _reloadFromDisk(tab),
                      child: const Text(
                        'Reload',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          setState(() => tab.externalChange = null),
                      child: const Text(
                        'Dismiss',
                        style: TextStyle(fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              // One undo controller per tab: switching tabs keeps each file's
              // stack, so Ctrl+Z never undoes another file's edit.
              child: TextField(
                controller: tab.controller,
                focusNode: tab.focusNode,
                undoController: tab.undo,
                readOnly: tab.readOnly,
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
            _statusBar(tab, diagnostics),
          ],
        ),
      ),
    );
  }
}

class _EmptyEditor extends StatelessWidget {
  const _EmptyEditor({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.edit_note, size: 26, color: AgColors.textFaint),
          const SizedBox(height: 8),
          Text(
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

/// Compact diagnostics counter in the editor toolbar.
class _DiagnosticsBadge extends StatelessWidget {
  final List<LspDiagnostic> diagnostics;
  final String server;
  final VoidCallback onTap;

  const _DiagnosticsBadge({
    required this.diagnostics,
    required this.server,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (server.isEmpty) return const SizedBox.shrink();
    final errors = diagnostics.where((d) => d.isError).length;
    final warnings = diagnostics
        .where((d) => d.severity == LspSeverity.warning)
        .length;
    final color = errors > 0
        ? AgColors.red
        : warnings > 0
        ? AgColors.amber
        : AgColors.green;
    final label = errors > 0
        ? '$errors'
        : warnings > 0
        ? '$warnings'
        : '0';
    return Tooltip(
      message: 'Problems (Ctrl/Cmd+Shift+M)',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            children: [
              Icon(
                errors > 0 ? Icons.error_outline : Icons.check_circle_outline,
                size: 13,
                color: color,
              ),
              const SizedBox(width: 3),
              Text(label, style: TextStyle(fontSize: 10.5, color: color)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Filterable list of language-server completions.
class _CompletionDialog extends StatefulWidget {
  final List<LspCompletion> items;
  final String server;
  final String path;

  const _CompletionDialog({
    required this.items,
    required this.server,
    required this.path,
  });

  @override
  State<_CompletionDialog> createState() => _CompletionDialogState();
}

class _CompletionDialogState extends State<_CompletionDialog> {
  final TextEditingController _filter = TextEditingController();
  int _selected = 0;

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  List<LspCompletion> get _visible {
    final query = _filter.text.trim().toLowerCase();
    if (query.isEmpty) return widget.items;
    return widget.items
        .where(
          (item) =>
              item.label.toLowerCase().contains(query) ||
              item.detail.toLowerCase().contains(query),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        width: 460,
        height: 420,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
              child: TextField(
                controller: _filter,
                autofocus: true,
                style: const TextStyle(fontSize: 12.5),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Filter completions from ${widget.server}',
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _selected = 0),
                onSubmitted: (_) {
                  if (visible.isEmpty) return;
                  Navigator.of(context).pop(visible[_selected]);
                },
              ),
            ),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Text(
                        'No matches.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AgColors.textFaint,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final item = visible[index];
                        final selected = index == _selected;
                        return InkWell(
                          onTap: () => Navigator.of(context).pop(item),
                          onHover: (_) => setState(() => _selected = index),
                          child: Container(
                            color: selected
                                ? AgColors.surfaceHi
                                : Colors.transparent,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _kindIcon(item.kind),
                                  size: 13,
                                  color: AgColors.accent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    item.label,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                ),
                                if (item.detail.isNotEmpty)
                                  Text(
                                    item.detail,
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: AgColors.textFaint,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Container(
              height: 28,
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              color: AgColors.canvas,
              child: Text(
                '${visible.length} items · ${widget.path}',
                style: TextStyle(fontSize: 10, color: AgColors.textFaint),
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _kindIcon(int kind) => switch (kind) {
    2 || 3 => Icons.functions,
    4 => Icons.data_object,
    5 => Icons.category_outlined,
    6 => Icons.percent,
    7 => Icons.widgets_outlined,
    10 => Icons.tune,
    14 => Icons.settings_outlined,
    _ => Icons.label_outline,
  };
}

/// Problems list; choosing a row returns the diagnostic so the editor can jump.
class _DiagnosticsDialog extends StatelessWidget {
  final List<LspDiagnostic> diagnostics;
  final String path;
  final String server;

  const _DiagnosticsDialog({
    required this.diagnostics,
    required this.path,
    required this.server,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        width: 560,
        height: 420,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
              child: Row(
                children: [
                  const Text(
                    'Problems',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      server.isEmpty ? path : '$path · $server',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AgColors.textFaint,
                      ),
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
            Divider(height: 1, color: AgColors.border),
            Expanded(
              child: diagnostics.isEmpty
                  ? Center(
                      child: Text(
                        'No problems reported.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AgColors.textFaint,
                        ),
                      ),
                    )
                  : ListView.separated(
                      itemCount: diagnostics.length,
                      separatorBuilder: (_, __) =>
                          Divider(height: 1, color: AgColors.border),
                      itemBuilder: (context, index) {
                        final diagnostic = diagnostics[index];
                        final color = switch (diagnostic.severity) {
                          LspSeverity.error => AgColors.red,
                          LspSeverity.warning => AgColors.amber,
                          _ => AgColors.accent,
                        };
                        return ListTile(
                          dense: true,
                          leading: Icon(
                            diagnostic.isError
                                ? Icons.error_outline
                                : Icons.warning_amber_outlined,
                            size: 15,
                            color: color,
                          ),
                          title: Text(
                            diagnostic.message,
                            style: const TextStyle(fontSize: 12),
                          ),
                          subtitle: Text(
                            '${diagnostic.line}:${diagnostic.column}'
                            '${diagnostic.code.isEmpty ? '' : ' · ${diagnostic.code}'}'
                            '${diagnostic.source.isEmpty ? '' : ' · ${diagnostic.source}'}',
                            style: TextStyle(
                              fontSize: 10,
                              color: AgColors.textFaint,
                            ),
                          ),
                          onTap: () => Navigator.of(context).pop(diagnostic),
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

/// Reference list; the chosen location is returned so the editor can open it.
class _LocationsDialog extends StatelessWidget {
  final String title;
  final List<LspLocation> locations;
  final String workspace;

  const _LocationsDialog({
    required this.title,
    required this.locations,
    required this.workspace,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        width: 560,
        height: 420,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
              child: Row(
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AgColors.border),
            Expanded(
              child: ListView.separated(
                itemCount: locations.length,
                separatorBuilder: (_, __) =>
                    Divider(height: 1, color: AgColors.border),
                itemBuilder: (context, index) {
                  final location = locations[index];
                  final relative =
                      uriToPath(workspace, location.uri) ?? location.uri;
                  return ListTile(
                    dense: true,
                    leading: Icon(
                      Icons.short_text,
                      size: 15,
                      color: AgColors.textFaint,
                    ),
                    title: Text(
                      relative,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                      ),
                    ),
                    trailing: Text(
                      '${location.range.start.line + 1}:'
                      '${location.range.start.character + 1}',
                      style: TextStyle(fontSize: 10, color: AgColors.textFaint),
                    ),
                    onTap: () => Navigator.of(context).pop(location),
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

/// Document-symbol picker.
class _SymbolsDialog extends StatefulWidget {
  final List<LspSymbol> symbols;
  final String path;

  const _SymbolsDialog({required this.symbols, required this.path});

  @override
  State<_SymbolsDialog> createState() => _SymbolsDialogState();
}

class _SymbolsDialogState extends State<_SymbolsDialog> {
  final TextEditingController _filter = TextEditingController();
  int _selected = 0;

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  List<LspSymbol> get _visible {
    final query = _filter.text.trim().toLowerCase();
    if (query.isEmpty) return widget.symbols;
    return widget.symbols
        .where((symbol) => symbol.name.toLowerCase().contains(query))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        width: 520,
        height: 440,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
              child: TextField(
                controller: _filter,
                autofocus: true,
                style: const TextStyle(fontSize: 12.5),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Go to symbol in ${widget.path}',
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() => _selected = 0),
                onSubmitted: (_) {
                  if (visible.isEmpty) return;
                  Navigator.of(context).pop(visible[_selected]);
                },
              ),
            ),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Text(
                        'No symbols match.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AgColors.textFaint,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final symbol = visible[index];
                        final selected = index == _selected;
                        return InkWell(
                          onTap: () => Navigator.of(context).pop(symbol),
                          onHover: (_) => setState(() => _selected = index),
                          child: Container(
                            color: selected
                                ? AgColors.surfaceHi
                                : Colors.transparent,
                            padding: EdgeInsets.only(
                              left: 14 + symbol.depth * 16.0,
                              right: 14,
                              top: 7,
                              bottom: 7,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  symbol.depth == 0
                                      ? Icons.functions
                                      : Icons.subdirectory_arrow_right,
                                  size: 13,
                                  color: AgColors.accent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    symbol.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                ),
                                Text(
                                  '${symbol.line}',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: AgColors.textFaint,
                                  ),
                                ),
                              ],
                            ),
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

/// Saved-vs-buffer comparison with an optional revert.
class _DiffDialog extends StatelessWidget {
  final String path;
  final String before;
  final String after;

  const _DiffDialog({
    required this.path,
    required this.before,
    required this.after,
  });

  @override
  Widget build(BuildContext context) {
    final diff = unifiedDiff(before, after, label: path);
    final stat = diffStat(before, after);
    final lines = diff.split('\n');
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        width: 760,
        height: 520,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
              child: Row(
                children: [
                  const Text(
                    'Unsaved changes',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      path,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                        color: AgColors.textFaint,
                      ),
                    ),
                  ),
                  Text(
                    '+${stat.added}  −${stat.removed}',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                      color: AgColors.textDim,
                    ),
                  ),
                  const SizedBox(width: 10),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: AgColors.border),
            Expanded(
              child: Container(
                color: AgColors.canvas,
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: lines.length,
                  itemBuilder: (context, index) {
                    final line = lines[index];
                    final Color color;
                    if (line.startsWith('+++') || line.startsWith('---')) {
                      color = AgColors.textFaint;
                    } else if (line.startsWith('@@')) {
                      color = AgColors.accent;
                    } else if (line.startsWith('+')) {
                      color = AgColors.green;
                    } else if (line.startsWith('-')) {
                      color = AgColors.red;
                    } else {
                      color = AgColors.textDim;
                    }
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 1,
                      ),
                      child: Text(
                        line,
                        style: TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                          height: 1.4,
                          color: color,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            Divider(height: 1, color: AgColors.border),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: const Text('Keep editing'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: FilledButton.styleFrom(
                      backgroundColor: AgColors.red,
                    ),
                    child: const Text('Revert'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for the new name of a symbol, keeping the old one visible.
class _RenameDialog extends StatefulWidget {
  final String current;
  final String path;

  const _RenameDialog({required this.current, required this.path});

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final TextEditingController _name =
      TextEditingController(text: widget.current)
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.current.length,
        );
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _name.text.trim();
    if (value.isEmpty || value == widget.current) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AgColors.surface,
      title: const Text('Rename symbol', style: TextStyle(fontSize: 15)),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.path,
              style: TextStyle(
                fontSize: 10.5,
                fontFamily: 'monospace',
                color: AgColors.textFaint,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _name,
              focusNode: _focus,
              style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
              decoration: const InputDecoration(
                labelText: 'New name',
                isDense: true,
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Rename')),
      ],
    );
  }
}

/// Confirmation for an edit that touches several files.
class _WorkspaceEditDialog extends StatelessWidget {
  final String title;
  final LspWorkspaceEdit edit;

  const _WorkspaceEditDialog({required this.title, required this.edit});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AgColors.surface,
      title: Text(title, style: const TextStyle(fontSize: 15)),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${edit.paths.length} files, ${edit.editCount} edits',
              style: TextStyle(fontSize: 11.5, color: AgColors.textDim),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final path in edit.paths)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Text(
                          '$path  ·  ${edit.changes[path]!.length} edit(s)',
                          style: TextStyle(
                            fontSize: 11,
                            fontFamily: 'monospace',
                            color: AgColors.textDim,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

/// Quick-fix menu keyed by the action title and its kind.
class _CodeActionsDialog extends StatelessWidget {
  final List<LspCodeAction> actions;
  final String path;

  const _CodeActionsDialog({required this.actions, required this.path});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AgColors.surface,
      title: const Text('Code actions', style: TextStyle(fontSize: 15)),
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              path,
              style: TextStyle(
                fontSize: 10.5,
                fontFamily: 'monospace',
                color: AgColors.textFaint,
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: actions.length,
                itemBuilder: (context, index) {
                  final action = actions[index];
                  return ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    leading: Icon(
                      action.preferred ? Icons.lightbulb : Icons.build_outlined,
                      size: 16,
                      color: action.preferred
                          ? AgColors.accent
                          : AgColors.textDim,
                    ),
                    title: Text(
                      action.title,
                      style: const TextStyle(fontSize: 12),
                    ),
                    subtitle: action.detail.isEmpty
                        ? null
                        : Text(
                            action.detail,
                            style: TextStyle(
                              fontSize: 10,
                              color: AgColors.textFaint,
                            ),
                          ),
                    onTap: () => Navigator.of(context).pop(action),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

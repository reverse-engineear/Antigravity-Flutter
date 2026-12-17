/// Saving an editor buffer without silently clobbering a file that something
/// else changed on disk (a formatter, a git checkout, another editor, the
/// agent). The editor decides what to ask the user; this function decides what
/// is safe.
library;

import './workspace_fs.dart';

class EditorSaveResult {
  final bool saved;
  final String? error;

  /// Non-null when the disk content no longer matches the version the tab was
  /// opened from. The caller must ask before writing.
  final String? conflictText;

  const EditorSaveResult._({required this.saved, this.error, this.conflictText});

  const EditorSaveResult.saved() : this._(saved: true);

  const EditorSaveResult.conflict(String disk)
      : this._(saved: false, conflictText: disk);

  const EditorSaveResult.failed(String message)
      : this._(saved: false, error: message);

  bool get conflicted => conflictText != null;
}

/// Writes [buffer] to [path] unless the disk moved under us.
///
/// [saved] is the text the tab last loaded or saved. When the current disk text
/// matches neither [saved] nor [buffer], someone else changed the file: return
/// the disk text and let the user choose. [force] is only set after that
/// choice.
Future<EditorSaveResult> writeEditorBuffer({
  required WorkspaceFs fs,
  required String path,
  required String buffer,
  required String saved,
  bool force = false,
}) async {
  final disk = await fs.read(path);
  if (!force && disk.error == null) {
    final text = disk.text;
    if (text != null && text != saved && text != buffer) {
      return EditorSaveResult.conflict(text);
    }
  }
  final error = await fs.write(path, buffer);
  if (error != null) return EditorSaveResult.failed(error);
  return const EditorSaveResult.saved();
}

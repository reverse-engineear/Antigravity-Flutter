/// Bounds for opening and previewing large files in the editor.
///
/// `read_file` and the agent's workspace backend refuse files over 2 MiB, but
/// a human still sometimes needs to look at a big log or generated file. The
/// editor opens a bounded prefix instead, pinned read-only so the truncated
/// buffer can never be written back over the original.
library;

/// Normal open cap; matches `readWorkspaceText`'s default.
const int kEditorOpenCap = 2 * 1024 * 1024;

/// Characters shown in a read-only preview.
const int kEditorPreviewChars = 2 * 1024 * 1024;

/// Largest file the editor will pull into memory for a preview.
const int kEditorHardCap = 64 * 1024 * 1024;

/// The prefix of [text] a preview should show.
({String text, bool truncated}) previewPrefix(
  String text, {
  int limit = kEditorPreviewChars,
}) {
  if (limit <= 0 || text.length <= limit) {
    return (text: text, truncated: false);
  }
  return (text: text.substring(0, limit), truncated: true);
}

/// Banner text for a read-only large-file preview.
String largeFileNotice(String reason, {required bool truncated}) {
  final base = reason.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (!truncated) return '$base Opening is read-only; saving is disabled.';
  final mb = (kEditorPreviewChars / 1024 / 1024).toStringAsFixed(1);
  return '$base Showing the first $mb MB read-only; saving is disabled.';
}

import 'dart:convert';
import 'dart:io';

import '../models/models.dart';
import './workspace.dart';

/// Turns files produced by the agent (or opened in the editor) into Artifacts:
/// classification, dedupe, bounded previews and pruning.
class ArtifactService {
  static const int maxArtifacts = 200;
  static const int maxPreviewBytes = 128 * 1024;

  static const Map<String, ArtifactKind> _kindByExtension = {
    'dart': ArtifactKind.code,
    'ts': ArtifactKind.code,
    'tsx': ArtifactKind.code,
    'js': ArtifactKind.code,
    'jsx': ArtifactKind.code,
    'py': ArtifactKind.code,
    'rs': ArtifactKind.code,
    'go': ArtifactKind.code,
    'java': ArtifactKind.code,
    'kt': ArtifactKind.code,
    'c': ArtifactKind.code,
    'h': ArtifactKind.code,
    'cc': ArtifactKind.code,
    'cpp': ArtifactKind.code,
    'cs': ArtifactKind.code,
    'rb': ArtifactKind.code,
    'php': ArtifactKind.code,
    'swift': ArtifactKind.code,
    'sh': ArtifactKind.code,
    'bash': ArtifactKind.code,
    'zsh': ArtifactKind.code,
    'sql': ArtifactKind.code,
    'css': ArtifactKind.code,
    'scss': ArtifactKind.code,
    'yaml': ArtifactKind.code,
    'yml': ArtifactKind.code,
    'toml': ArtifactKind.code,
    'ini': ArtifactKind.code,
    'xml': ArtifactKind.code,
    'md': ArtifactKind.markdown,
    'markdown': ArtifactKind.markdown,
    'mdx': ArtifactKind.markdown,
    'html': ArtifactKind.html,
    'htm': ArtifactKind.html,
    'json': ArtifactKind.json,
    'jsonc': ArtifactKind.json,
    'csv': ArtifactKind.data,
    'tsv': ArtifactKind.data,
    'txt': ArtifactKind.data,
    'log': ArtifactKind.data,
    'png': ArtifactKind.image,
    'jpg': ArtifactKind.image,
    'jpeg': ArtifactKind.image,
    'gif': ArtifactKind.image,
    'webp': ArtifactKind.image,
    'bmp': ArtifactKind.image,
    'ico': ArtifactKind.image,
    'svg': ArtifactKind.image,
    'pdf': ArtifactKind.other,
  };

  static ArtifactKind kindOf(String path) {
    final normalized = path.toLowerCase();
    final dot = normalized.lastIndexOf('.');
    if (dot < 0 || dot == normalized.length - 1) return ArtifactKind.other;
    return _kindByExtension[normalized.substring(dot + 1)] ??
        ArtifactKind.other;
  }

  static String titleOf(String path) {
    final normalized = path.replaceAll('\\', '/');
    final slash = normalized.lastIndexOf('/');
    return slash < 0 ? normalized : normalized.substring(slash + 1);
  }

  /// Builds an artifact for a workspace-relative path. Missing files still
  /// produce an entry (0 bytes) so a deleted output remains visible.
  static Future<Artifact> fromPath({
    required String workspace,
    required String path,
    String tool = '',
  }) async {
    final relative = _relative(workspace, path);
    var bytes = 0;
    final absolute = resolveInsideWorkspace(workspace, relative);
    if (absolute != null) {
      try {
        final file = File(absolute);
        if (await file.exists()) bytes = (await file.stat()).size;
      } catch (_) {}
    }
    return Artifact(
      path: relative,
      kind: kindOf(relative),
      title: titleOf(relative),
      bytes: bytes,
      sourceTool: tool,
    );
  }

  /// Adds or updates an artifact, newest first, keeping pinned entries and
  /// dropping the oldest unpinned ones past the cap.
  static void register(List<Artifact> artifacts, Artifact artifact) {
    if (artifact.path.trim().isEmpty) return;
    artifacts.removeWhere((existing) => existing.path == artifact.path);
    artifacts.insert(0, artifact);
    if (artifacts.length <= maxArtifacts) return;
    final pinned = artifacts.where((a) => a.pinned).toList();
    final rest = artifacts.where((a) => !a.pinned).toList();
    final keep = <Artifact>[...pinned, ...rest];
    artifacts
      ..clear()
      ..addAll(keep.take(maxArtifacts));
  }

  static void remove(List<Artifact> artifacts, String path) {
    artifacts.removeWhere((artifact) => artifact.path == path);
  }

  /// Text preview for the preview dialog. Images return null (rendered from
  /// the file instead); huge files are clipped.
  static Future<({String? text, String? error})> preview(
    Artifact artifact,
    String workspace,
  ) async {
    if (artifact.kind == ArtifactKind.image) {
      return (text: null, error: null);
    }
    final absolute = resolveInsideWorkspace(workspace, artifact.path);
    if (absolute == null) {
      return (text: null, error: 'Path is outside the workspace.');
    }
    final file = File(absolute);
    if (!await file.exists()) {
      return (text: null, error: 'File no longer exists.');
    }
    try {
      final handle = await file.open();
      final bytes = await handle.read(maxPreviewBytes);
      await handle.close();
      final text = utf8.decode(bytes, allowMalformed: true);
      final truncated = (await file.length()) > bytes.length;
      return (
        text: truncated ? '$text\n\n\u2026 preview truncated' : text,
        error: null,
      );
    } catch (error) {
      return (text: null, error: '$error');
    }
  }

  /// A rough text view of HTML for contexts without a renderer (previews show
  /// source; this is used for the page outline and artifacts search).
  static String htmlToText(String html) {
    var text = html
        .replaceAll(
            RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), ' ')
        .replaceAll(
            RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(
            RegExp(r'</(p|div|li|h[1-6]|tr)>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"');
    return text
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
        .where((line) => line.isNotEmpty)
        .join('\n');
  }

  static String _relative(String workspace, String path) {
    final normalized = path.replaceAll('\\', '/');
    final root = workspace.replaceAll('\\', '/').replaceAll(RegExp(r'/+$'), '');
    if (root.isNotEmpty && normalized.startsWith('$root/')) {
      return normalized.substring(root.length + 1);
    }
    return normalized;
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../core/models/models.dart';
import '../../core/services/artifacts.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

IconData artifactIcon(ArtifactKind kind) => switch (kind) {
      ArtifactKind.image => Icons.image_outlined,
      ArtifactKind.markdown => Icons.article_outlined,
      ArtifactKind.html => Icons.language,
      ArtifactKind.json => Icons.data_object,
      ArtifactKind.data => Icons.grid_on_outlined,
      ArtifactKind.code => Icons.code,
      ArtifactKind.other => Icons.insert_drive_file_outlined,
    };

Color artifactColor(ArtifactKind kind) => switch (kind) {
      ArtifactKind.image => AgColors.green,
      ArtifactKind.markdown => AgColors.accent,
      ArtifactKind.html => AgColors.amber,
      ArtifactKind.json => AgColors.amber,
      ArtifactKind.data => AgColors.textDim,
      ArtifactKind.code => AgColors.accent,
      ArtifactKind.other => AgColors.textFaint,
    };

class ArtifactsSection extends StatelessWidget {
  final AppState state;

  const ArtifactsSection({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final artifacts = state.artifacts;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 16, 8, 6),
          child: Row(
            children: [
              const Text(
                'Artifacts',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.7,
                  color: AgColors.textFaint,
                ),
              ),
              if (artifacts.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  '${artifacts.length}',
                  style: const TextStyle(
                    fontSize: 10,
                    color: AgColors.textFaint,
                  ),
                ),
              ],
              const Spacer(),
              if (state.editorOpen)
                IconSquareButton(
                  icon: Icons.close,
                  tooltip: 'Hide editor',
                  onPressed: state.closeEditor,
                ),
              IconSquareButton(
                icon: Icons.code,
                tooltip: 'Toggle editor',
                active: state.editorOpen,
                onPressed: state.toggleEditor,
              ),
            ],
          ),
        ),
        if (artifacts.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              'Files written by the agent, screenshots and editor saves appear '
              'here.',
              style: TextStyle(
                fontSize: 11.5,
                color: AgColors.textFaint,
                height: 1.45,
              ),
            ),
          ),
        for (final artifact in artifacts.take(12))
          _ArtifactRow(artifact: artifact, state: state),
        if (artifacts.length > 12)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Text(
              '+${artifacts.length - 12} older artifacts',
              style: const TextStyle(
                fontSize: 10.5,
                color: AgColors.textFaint,
              ),
            ),
          ),
      ],
    );
  }
}

class _ArtifactRow extends StatelessWidget {
  final Artifact artifact;
  final AppState state;

  const _ArtifactRow({required this.artifact, required this.state});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => showArtifactPreview(context, state, artifact),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Row(
          children: [
            Icon(
              artifactIcon(artifact.kind),
              size: 13,
              color: artifactColor(artifact.kind),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          artifact.title,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (artifact.pinned) ...[
                        const SizedBox(width: 5),
                        const Icon(
                          Icons.push_pin,
                          size: 10,
                          color: AgColors.amber,
                        ),
                      ],
                    ],
                  ),
                  Text(
                    '${artifact.path} · ${artifact.sizeLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 9.5,
                      color: AgColors.textFaint,
                    ),
                  ),
                ],
              ),
            ),
            if (artifact.sourceTool == 'browser_screenshot')
              const Padding(
                padding: EdgeInsets.only(left: 4),
                child: Icon(
                  Icons.photo_camera_outlined,
                  size: 11,
                  color: AgColors.textFaint,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> showArtifactPreview(
  BuildContext context,
  AppState state,
  Artifact artifact,
) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (context) => ArtifactPreviewDialog(
      state: state,
      artifact: artifact,
    ),
  );
}

class ArtifactPreviewDialog extends StatelessWidget {
  final AppState state;
  final Artifact artifact;

  const ArtifactPreviewDialog({
    super.key,
    required this.state,
    required this.artifact,
  });

  @override
  Widget build(BuildContext context) {
    final absolute = state.artifactAbsolutePath(artifact);
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AgColors.border),
      ),
      child: SizedBox(
        width: 760,
        height: 600,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
              child: Row(
                children: [
                  Icon(
                    artifactIcon(artifact.kind),
                    size: 16,
                    color: artifactColor(artifact.kind),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          artifact.title,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          artifact.path,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 10,
                            color: AgColors.textFaint,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconSquareButton(
                    icon: artifact.pinned
                        ? Icons.push_pin
                        : Icons.push_pin_outlined,
                    tooltip: artifact.pinned ? 'Unpin' : 'Pin',
                    active: artifact.pinned,
                    onPressed: () {
                      state.pinArtifact(artifact, !artifact.pinned);
                      Navigator.of(context).pop();
                      showArtifactPreview(context, state, artifact);
                    },
                  ),
                  IconSquareButton(
                    icon: Icons.code,
                    tooltip: 'Open in editor',
                    onPressed: () {
                      state.openInEditor(artifact.path);
                      Navigator.of(context).pop();
                    },
                  ),
                  IconSquareButton(
                    icon: Icons.delete_outline,
                    tooltip: 'Remove from artifacts',
                    onPressed: () {
                      state.removeArtifact(artifact);
                      Navigator.of(context).pop();
                    },
                  ),
                  const SizedBox(width: 4),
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
              child: artifact.kind == ArtifactKind.image
                  ? _ImagePreview(path: absolute)
                  : _TextPreview(artifact: artifact, state: state),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImagePreview extends StatelessWidget {
  final String path;

  const _ImagePreview({required this.path});

  @override
  Widget build(BuildContext context) {
    if (path.isEmpty) {
      return const Center(
        child: Text(
          'No workspace is configured.',
          style: TextStyle(fontSize: 12, color: AgColors.textFaint),
        ),
      );
    }
    return Container(
      color: AgColors.canvas,
      padding: const EdgeInsets.all(16),
      child: InteractiveViewer(
        maxScale: 6,
        child: Center(
          child: Image.file(
            File(path),
            fit: BoxFit.contain,
            errorBuilder: (context, error, stack) => Text(
              'Could not load image: $error',
              style: const TextStyle(fontSize: 12, color: AgColors.red),
            ),
          ),
        ),
      ),
    );
  }
}

class _TextPreview extends StatelessWidget {
  final Artifact artifact;
  final AppState state;

  const _TextPreview({required this.artifact, required this.state});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<({String? text, String? error})>(
      future: ArtifactService.preview(
        artifact,
        state.settings.workspacePath.trim().isEmpty
            ? (state.current?.workspace ?? '')
            : state.settings.workspacePath,
      ),
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        if (data?.error != null) {
          return Center(
            child: Text(
              data!.error!,
              style: const TextStyle(fontSize: 12, color: AgColors.textFaint),
            ),
          );
        }
        final text = data?.text ?? '';
        if (artifact.kind == ArtifactKind.markdown) {
          return Markdown(
            data: text,
            padding: const EdgeInsets.all(20),
            styleSheet:
                MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
              p: const TextStyle(fontSize: 13, height: 1.6),
              code: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          );
        }
        return Container(
          color: AgColors.canvas,
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: SelectableText(
              text,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                height: 1.5,
                color: AgColors.text,
              ),
            ),
          ),
        );
      },
    );
  }
}

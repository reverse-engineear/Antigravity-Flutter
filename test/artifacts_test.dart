import 'dart:io';

import 'package:antigravity_flutter/core/services/artifacts.dart';
import 'package:antigravity_flutter/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('artifact kinds are inferred from extensions', () {
    expect(ArtifactService.kindOf('lib/main.dart'), ArtifactKind.code);
    expect(ArtifactService.kindOf('README.md'), ArtifactKind.markdown);
    expect(ArtifactService.kindOf('index.html'), ArtifactKind.html);
    expect(ArtifactService.kindOf('data.json'), ArtifactKind.json);
    expect(ArtifactService.kindOf('rows.csv'), ArtifactKind.data);
    expect(ArtifactService.kindOf('shot.PNG'), ArtifactKind.image);
    expect(ArtifactService.kindOf('archive.zip'), ArtifactKind.other);
    expect(ArtifactService.kindOf('Makefile'), ArtifactKind.other);
  });

  test('fromPath records size and relative paths', () async {
    final dir = await Directory.systemTemp.createTemp('artifacts_from');
    addTearDown(() => dir.delete(recursive: true));
    await File('${dir.path}/notes.md').writeAsString('# Hello\n');

    final artifact = await ArtifactService.fromPath(
      workspace: dir.path,
      path: '${dir.path}/notes.md',
      tool: 'write_file',
    );
    expect(artifact.path, 'notes.md');
    expect(artifact.title, 'notes.md');
    expect(artifact.kind, ArtifactKind.markdown);
    expect(artifact.bytes, 8);
    expect(artifact.sizeLabel, '8 B');
    expect(artifact.sourceTool, 'write_file');
  });

  test('register dedupes, keeps newest first and respects the cap', () {
    final artifacts = <Artifact>[];
    for (var i = 0; i < ArtifactService.maxArtifacts + 5; i++) {
      ArtifactService.register(
        artifacts,
        Artifact(
          path: 'file$i.txt',
          kind: ArtifactKind.data,
          title: 'file$i.txt',
        ),
      );
    }
    expect(artifacts, hasLength(ArtifactService.maxArtifacts));
    expect(artifacts.first.path, 'file${ArtifactService.maxArtifacts + 4}.txt');
    expect(artifacts.any((a) => a.path == 'file0.txt'), isFalse);

    ArtifactService.register(
      artifacts,
      Artifact(
        path: 'file${ArtifactService.maxArtifacts + 4}.txt',
        kind: ArtifactKind.data,
        title: 'again',
      ),
    );
    expect(artifacts.where((a) => a.path.endsWith('204.txt')), hasLength(1));
    expect(artifacts.first.title, 'again');
  });

  test('pinned artifacts survive pruning', () {
    final artifacts = <Artifact>[];
    for (var i = 0; i < ArtifactService.maxArtifacts; i++) {
      ArtifactService.register(
        artifacts,
        Artifact(
          path: 'f$i.txt',
          kind: ArtifactKind.data,
          title: 'f$i',
        ),
      );
    }
    artifacts.last.pinned = true;
    final pinnedPath = artifacts.last.path;
    ArtifactService.register(
      artifacts,
      Artifact(
        path: 'newest.txt',
        kind: ArtifactKind.data,
        title: 'newest',
      ),
    );
    expect(artifacts, hasLength(ArtifactService.maxArtifacts));
    expect(artifacts.any((a) => a.path == pinnedPath), isTrue);
  });

  test('preview clips large files and handles images', () async {
    final dir = await Directory.systemTemp.createTemp('artifacts_preview');
    addTearDown(() => dir.delete(recursive: true));
    await File('${dir.path}/big.txt')
        .writeAsString('a' * (ArtifactService.maxPreviewBytes + 10));
    await File('${dir.path}/pic.png').writeAsBytes([137, 80, 78, 71]);

    final big = await ArtifactService.fromPath(
      workspace: dir.path,
      path: 'big.txt',
    );
    final preview = await ArtifactService.preview(big, dir.path);
    expect(preview.text, contains('preview truncated'));
    expect(
      preview.text!.length,
      lessThanOrEqualTo(ArtifactService.maxPreviewBytes + 32),
    );

    final image = await ArtifactService.fromPath(
      workspace: dir.path,
      path: 'pic.png',
    );
    final imagePreview = await ArtifactService.preview(image, dir.path);
    expect(imagePreview.text, isNull);
    expect(imagePreview.error, isNull);

    final missing = await ArtifactService.preview(
      Artifact(path: 'gone.txt', kind: ArtifactKind.data, title: 'gone.txt'),
      dir.path,
    );
    expect(missing.error, 'File no longer exists.');
  });

  test('htmlToText strips tags, scripts and entities', () {
    final text = ArtifactService.htmlToText(
      '<html><head><style>p { color: red }</style></head>'
      '<body><script>alert(1)</script><h1>Title</h1>'
      '<p>Hello&nbsp;<b>world</b></p></body></html>',
    );
    expect(text, contains('Title'));
    expect(text, contains('Hello world'));
    expect(text, isNot(contains('alert')));
    expect(text, isNot(contains('<h1>')));
  });

  test('artifacts survive conversation JSON round-trip', () {
    final conversation = Conversation(
      id: 'c1',
      title: 'talk',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      workspace: '/w',
      modelLabel: 'Test',
    );
    conversation.artifacts.add(
      Artifact(
        path: 'shots/a.png',
        kind: ArtifactKind.image,
        title: 'a.png',
        bytes: 1234,
        sourceTool: 'browser_screenshot',
        pinned: true,
      ),
    );
    final restored = Conversation.fromJson(
      (conversation.toJson() as Map).cast<String, dynamic>(),
    );
    expect(restored.artifacts, hasLength(1));
    final artifact = restored.artifacts.single;
    expect(artifact.path, 'shots/a.png');
    expect(artifact.kind, ArtifactKind.image);
    expect(artifact.bytes, 1234);
    expect(artifact.pinned, isTrue);
    expect(artifact.sourceTool, 'browser_screenshot');
    expect(artifact.sizeLabel, '1.2 KB');
  });
}

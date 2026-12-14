import 'dart:io';

import 'package:antigravity_flutter/core/services/checkpoints.dart';
import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/tools.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('journal pre-images restore overwritten and created files', () async {
    final dir = await Directory.systemTemp.createTemp('checkpoint_test');
    addTearDown(() => dir.delete(recursive: true));
    await File('${dir.path}/a.txt').writeAsString('one');

    final journal = ChangeJournal();
    final runner = ToolRunner(dir.path, journal: journal);

    final wrote = await runner.run('write_file', {
      'path': 'a.txt',
      'content': 'two',
    });
    expect(wrote.failed, isFalse);
    final created = await runner.run('write_file', {
      'path': 'sub/b.txt',
      'content': 'new file',
    });
    expect(created.failed, isFalse);

    final checkpoint = await CheckpointService.build(
      label: 'Before two writes',
      messageIndex: 1,
      journal: journal,
      workspace: dir.path,
      includeWorkspaceSnapshot: false,
    );
    expect(checkpoint.files, hasLength(2));
    final a = checkpoint.files.firstWhere((f) =>
        f.path.replaceAll('\\', '/').endsWith('/a.txt'));
    expect(a.existed, isTrue);
    expect(a.content, 'one');
    final b = checkpoint.files.firstWhere((f) =>
        f.path.replaceAll('\\', '/').endsWith('/b.txt'));
    expect(b.existed, isFalse);

    // Drift further, then restore.
    await File('${dir.path}/a.txt').writeAsString('three');
    expect(await File('${dir.path}/a.txt').readAsString(), 'three');
    expect(await File('${dir.path}/sub/b.txt').exists(), isTrue);

    final result = await CheckpointService.restore(checkpoint);
    expect(result.restored, 1);
    expect(result.deleted, 1);
    expect(await File('${dir.path}/a.txt').readAsString(), 'one');
    expect(await File('${dir.path}/sub/b.txt').exists(), isFalse);
  });

  test('edit_file also records the pre-edit content', () async {
    final dir = await Directory.systemTemp.createTemp('checkpoint_edit');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/main.dart');
    await file.writeAsString('const version = 1;\n');

    final journal = ChangeJournal();
    final runner = ToolRunner(dir.path, journal: journal);
    final result = await runner.run('edit_file', {
      'path': 'main.dart',
      'old_text': 'version = 1',
      'new_text': 'version = 2',
    });
    expect(result.failed, isFalse);

    final checkpoint = await CheckpointService.build(
      label: 'Before edit',
      messageIndex: 0,
      journal: journal,
      workspace: dir.path,
      includeWorkspaceSnapshot: false,
    );
    expect(checkpoint.files.single.content, contains('version = 1'));
    await CheckpointService.restore(checkpoint);
    expect(await file.readAsString(), contains('version = 1'));
  });

  test('workspace snapshot skips build and VCS directories', () async {
    final dir = await Directory.systemTemp.createTemp('checkpoint_snapshot');
    addTearDown(() => dir.delete(recursive: true));
    await Directory('${dir.path}/src').create();
    await Directory('${dir.path}/.git').create();
    await Directory('${dir.path}/node_modules').create();
    await File('${dir.path}/src/main.dart').writeAsString('void main() {}');
    await File('${dir.path}/.git/config').writeAsString('secret');
    await File('${dir.path}/node_modules/x.js').writeAsString('junk');
    await File('${dir.path}/photo.png').writeAsString('not really a png');

    final snapshot = await CheckpointService.snapshotWorkspace(dir.path);
    final paths = snapshot.map((f) => f.path).toList();
    expect(paths.where((p) => p.endsWith('main.dart')), hasLength(1));
    expect(paths.where((p) => p.contains('.git')), isEmpty);
    expect(paths.where((p) => p.contains('node_modules')), isEmpty);
    expect(paths.where((p) => p.endsWith('.png')), isEmpty);

    final checkpoint = Checkpoint(
      id: 'cp1',
      label: 'Before command',
      messageIndex: 0,
      createdAt: DateTime.now(),
      files: snapshot,
      workspaceSnapshot: true,
    );
    await File('${dir.path}/src/main.dart').writeAsString('void main() { }');
    await CheckpointService.restore(checkpoint);
    expect(await File('${dir.path}/src/main.dart').readAsString(),
        'void main() {}');
  });

  test('rewind truncates messages and removes the checkpoint and newer ones',
      () async {
    final now = DateTime.now();
    ChatMessage message(String id, ChatRole role) =>
        ChatMessage(id: id, role: role, text: id);
    final conversation = Conversation(
      id: 'c1',
      title: 'talk',
      createdAt: now,
      updatedAt: now,
      workspace: '',
      modelLabel: 'Test',
      messages: [
        message('u1', ChatRole.user),
        message('a1', ChatRole.assistant),
        message('u2', ChatRole.user),
        message('a2', ChatRole.assistant),
      ],
    );
    final older = Checkpoint(
      id: 'older',
      label: 'older',
      messageIndex: 2,
      createdAt: now.subtract(const Duration(minutes: 2)),
    );
    final newer = Checkpoint(
      id: 'newer',
      label: 'newer',
      messageIndex: 3,
      createdAt: now,
    );
    conversation.checkpoints.addAll([older, newer]);

    final result = await CheckpointService.rewind(conversation, older);
    expect(result.summary, 'No file changes');
    expect(conversation.messages.map((m) => m.id), ['u1', 'a1']);
    expect(conversation.checkpoints, isEmpty);
    expect(conversation.updatedAt.isAfter(now), isTrue);
  });

  test('prune keeps recent checkpoints within the count budget', () {
    final conversation = Conversation(
      id: 'c1',
      title: 'talk',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      workspace: '',
      modelLabel: 'Test',
    );
    for (var i = 0; i < 6; i++) {
      conversation.checkpoints.add(
        Checkpoint(
          id: 'cp$i',
          label: 'cp$i',
          messageIndex: i,
          createdAt: DateTime.now(),
        ),
      );
    }
    CheckpointService.prune(conversation, maxCheckpoints: 3);
    expect(
      conversation.checkpoints.map((c) => c.id),
      ['cp3', 'cp4', 'cp5'],
    );
  });

  test('checkpoints survive conversation JSON round-trip', () {
    final conversation = Conversation(
      id: 'c1',
      title: 'talk',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      workspace: '/w',
      modelLabel: 'Test',
      messages: [
        ChatMessage(id: 'u1', role: ChatRole.user, text: 'hi'),
      ],
    );
    conversation.checkpoints.add(
      Checkpoint(
        id: 'cp1',
        label: 'Before write',
        messageIndex: 1,
        createdAt: DateTime.now(),
        files: [
          const CheckpointFile(
            path: '/w/a.txt',
            existed: true,
            content: 'old',
          ),
          const CheckpointFile(path: '/w/b.txt', existed: false),
        ],
        workspaceSnapshot: true,
      ),
    );

    final restored = Conversation.fromJson(
      (conversation.toJson() as Map).cast<String, dynamic>(),
    );
    expect(restored.checkpoints, hasLength(1));
    final checkpoint = restored.checkpoints.single;
    expect(checkpoint.label, 'Before write');
    expect(checkpoint.messageIndex, 1);
    expect(checkpoint.workspaceSnapshot, isTrue);
    expect(checkpoint.files.map((f) => f.path), ['/w/a.txt', '/w/b.txt']);
    expect(checkpoint.files.first.content, 'old');
  });
}

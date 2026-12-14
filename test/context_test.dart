import 'dart:io';

import 'package:antigravity_flutter/core/services/attachments.dart';
import 'package:antigravity_flutter/core/services/commands.dart';
import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('task items round-trip through JSON and conversations', () {
    final task =
        TaskItem(id: 't1', title: 'Read docs', status: TaskStatus.completed);
    final restored = TaskItem.fromJson(task.toJson());
    expect(restored.id, 't1');
    expect(restored.title, 'Read docs');
    expect(restored.status, TaskStatus.completed);

    final conversation = Conversation(
      id: 'c1',
      title: 'talk',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      workspace: '/w',
      modelLabel: 'Test',
      tasks: [
        task,
        TaskItem(id: 't2', title: 'Write code', status: TaskStatus.inProgress),
      ],
    );
    final again = Conversation.fromJson(
      (conversation.toJson() as Map).cast<String, dynamic>(),
    );
    expect(again.tasks, hasLength(2));
    expect(again.tasks.last.status, TaskStatus.inProgress);
  });

  test('slash commands parse known and unknown names', () {
    expect(parseSlashCommand('hello'), isNull);
    expect(parseSlashCommand('   '), isNull);
    expect(parseSlashCommand('/'), isNull);

    final clear = parseSlashCommand('/clear')!;
    expect(clear.name, 'clear');
    expect(clear.known, isTrue);
    expect(clear.args, '');

    final model = parseSlashCommand('  /MODEL pro ')!;
    expect(model.name, 'model');
    expect(model.args, 'pro');

    final unknown = parseSlashCommand('/frobnicate now')!;
    expect(unknown.known, isFalse);
    expect(unknown.name, 'frobnicate');
    expect(unknown.args, 'now');

    for (final spec in kSlashCommands) {
      expect(parseSlashCommand('/${spec.name}')!.known, isTrue);
    }
  });

  test('parseTaskList normalizes, caps and filters malformed entries', () {
    final tasks = parseTaskList([
      {'title': 'Read docs', 'status': 'completed'},
      {'title': '  ', 'status': 'pending'},
      {'title': 'Write code', 'status': 'in_progress'},
      {'title': 'Ship it', 'status': 'made-up'},
      'not a map',
    ]);
    expect(tasks, hasLength(3));
    expect(tasks.first.status, TaskStatus.completed);
    expect(tasks[1].status, TaskStatus.inProgress);
    expect(tasks.last.status, TaskStatus.pending);

    final many = parseTaskList([
      for (var i = 0; i < 30; i++) {'title': 't$i'},
    ]);
    expect(many, hasLength(12));
    expect(parseTaskList('nope'), isEmpty);
  });

  test('rules compose global text and project files', () {
    const rules = ProjectRules(
      global: 'Be concise.',
      files: [
        RuleFile(path: 'AGENTS.md', label: 'AGENTS.md', content: 'Run tests.'),
      ],
    );
    expect(rules.isEmpty, isFalse);
    final text = rules.compose();
    expect(text, contains('## Global rules'));
    expect(text, contains('Be concise.'));
    expect(text, contains('## AGENTS.md'));
    expect(text, contains('Run tests.'));
    expect(const ProjectRules().isEmpty, isTrue);
  });

  test('loadProjectRules reads AGENTS.md and .antigravity/rules.md', () async {
    final dir = await Directory.systemTemp.createTemp('rules_load');
    addTearDown(() => dir.delete(recursive: true));
    await File('${dir.path}/AGENTS.md').writeAsString('Project rule');
    await Directory('${dir.path}/.antigravity').create();
    await File('${dir.path}/.antigravity/rules.md').writeAsString('Local rule');

    final rules = await loadProjectRules(dir.path, 'Global rule');
    expect(rules.global, 'Global rule');
    expect(
        rules.files.map((f) => f.label),
        containsAll([
          'AGENTS.md (project)',
          '.antigravity/rules.md',
        ]));
    final composed = rules.compose();
    expect(composed, contains('Project rule'));
    expect(composed, contains('Local rule'));
    expect(composed, contains('Global rule'));
  });

  test('attachments resolve relative paths and reject bad files', () async {
    final dir = await Directory.systemTemp.createTemp('attach_load');
    addTearDown(() => dir.delete(recursive: true));
    await File('${dir.path}/pic.png').writeAsBytes([137, 80, 78, 71]);

    final relative = await loadAttachment(dir.path, 'pic.png');
    expect(relative.error, isNull);
    expect(relative.attachment!.name, 'pic.png');
    expect(relative.attachment!.mime, 'image/png');
    expect(relative.attachment!.path, '${dir.path}/pic.png');
    expect(await readAttachmentBytes(relative.attachment!), [137, 80, 78, 71]);

    final missing = await loadAttachment(dir.path, 'nope.png');
    expect(missing.attachment, isNull);
    expect(missing.error, contains('File not found'));

    await File('${dir.path}/big.bin').writeAsBytes(List.filled(16, 0));
    final big = await loadAttachment(dir.path, 'big.bin', maxBytes: 8);
    expect(big.error, contains('larger than'));
  });

  test('unknown extensions get the octet-stream mime', () {
    expect(isImagePath('a.png'), isTrue);
    expect(isImagePath('a.PNG'), isTrue);
    expect(isImagePath('a.txt'), isFalse);
    expect(imageMimeFor('archive.zip'), 'application/octet-stream');
    expect(imageMimeFor('noext'), 'application/octet-stream');
  });
}

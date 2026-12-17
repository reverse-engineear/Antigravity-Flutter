import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/redact.dart';
import 'package:antigravity_flutter/core/services/run_store.dart';
import 'package:antigravity_flutter/core/services/storage.dart';

void main() {
  late Directory dir;
  late Storage storage;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-runs-');
    storage = Storage(directory: dir);
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  RunSnapshot start(RunStore store) => store.begin(
        conversationId: 'conv_1',
        workspace: '/tmp/ws',
        modelLabel: 'Model',
        lastUserText: 'build the thing',
        messageIndex: 4,
      );

  test('a run left in running state is marked interrupted on load', () async {
    final store = RunStore(storage);
    final run = start(store);
    final tool = store.noteToolStart(
      run,
      'call_1',
      'run_command',
      {'CommandLine': 'pytest'},
    );
    expect(tool.status, 'running');
    await store.save();

    final reopened = RunStore(storage);
    await reopened.load();
    final recovered = reopened.interrupted;
    expect(recovered, isNotNull);
    expect(recovered!.status, 'interrupted');
    expect(recovered.unfinishedTools.single.name, 'run_command');
    expect(recovered.unfinishedTools.single.status, 'interrupted');
    expect(recovered.summary, contains('run_command'));
  });

  test('a completed run is not offered for recovery', () async {
    final store = RunStore(storage);
    final run = start(store);
    final tool = store.noteToolStart(
      run,
      'call_1',
      'read_file',
      {'path': 'a.txt'},
    );
    store.noteToolEnd(run, tool.id, status: 'done');
    await store.finish(run, status: 'completed');

    final reopened = RunStore(storage);
    await reopened.load();
    expect(reopened.interrupted, isNull);
    expect(reopened.runs.single.status, 'completed');
  });

  test('tool history records start, end and redacted output', () async {
    final redactor = Redactor()..register('topsecretvalue');
    final store = RunStore(storage, redactor: redactor);
    final run = start(store);
    final tool = store.noteToolStart(
      run,
      'call_9',
      'run_command',
      {'CommandLine': 'env'},
    );
    store.noteToolEnd(
      run,
      tool.id,
      status: 'done',
      output: 'API_KEY=topsecretvalue',
    );
    await store.save();

    final reopened = RunStore(storage);
    await reopened.load();
    final saved = reopened.runs.single.tools.single;
    expect(saved.status, 'done');
    expect(saved.output, contains(Redactor.replacement));
    expect(saved.output, isNot(contains('topsecretvalue')));
  });

  test('the newest interrupted run is the one offered', () async {
    final store = RunStore(storage);
    final older = start(store);
    await Future<void>.delayed(const Duration(milliseconds: 2));
    final newer = start(store);
    older.updatedAt = DateTime.now().subtract(const Duration(minutes: 1));
    newer.updatedAt = DateTime.now();
    await store.save();

    final reopened = RunStore(storage);
    await reopened.load();
    expect(reopened.interrupted!.id, newer.id);
  });

  test('discarding removes only that run', () async {
    final store = RunStore(storage);
    final first = start(store);
    final second = start(store);
    await store.save();
    await store.remove(first.id);
    expect(store.runs.map((r) => r.id), [second.id]);
    final reopened = RunStore(storage);
    await reopened.load();
    expect(reopened.runs.map((r) => r.id), [second.id]);
  });

  test('journal JSON is valid after an interrupted write', () async {
    final store = RunStore(storage);
    start(store);
    await store.save();
    // A partial temp file left by a crash must not affect the real file.
    File('${dir.path}/${RunStore.fileName}.tmp')
        .writeAsStringSync('{"runs": [');
    final reopened = RunStore(storage);
    await reopened.load();
    expect(reopened.runs, hasLength(1));
    final raw = jsonDecode(
      File('${dir.path}/${RunStore.fileName}').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(raw['runs'], isA<List>());
  });

  test('a corrupt journal falls back to the previous backup', () async {
    final store = RunStore(storage);
    final run = start(store);
    await store.save();
    final valid = File('${dir.path}/${RunStore.fileName}').readAsStringSync();
    File('${dir.path}/${RunStore.fileName}.bak').writeAsStringSync(valid);
    File('${dir.path}/${RunStore.fileName}').writeAsStringSync('{"runs": [');

    final reopened = RunStore(storage);
    await reopened.load();
    expect(reopened.runs.single.id, run.id);
  });

  test('a tool that never ended stays unfinished after finish', () async {
    final store = RunStore(storage);
    final run = start(store);
    store.noteToolStart(run, 'call_x', 'write_file', {'path': 'a'});
    await store.finish(run, status: 'failed');
    expect(run.tools.single.status, 'interrupted');
  });
}

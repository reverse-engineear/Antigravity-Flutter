import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/editor_recovery.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';

/// Crash recovery for unsaved buffers: the disk state is the previous session,
/// the recovery file is the dirty text, and a restore must never invent a file.
void main() {
  late Directory dir;
  late Storage storage;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-recovery-');
    storage = Storage(directory: dir, enforcePermissions: false);
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('a buffer survives a reload', () async {
    final first = EditorRecovery(storage);
    await first.load();
    await first.put('lib/a.dart', 'void main() {}\n');

    final second = EditorRecovery(storage);
    await second.load();
    expect(second.entries, hasLength(1));
    expect(second.entries.single.path, 'lib/a.dart');
    expect(second.entries.single.text, 'void main() {}\n');
  });

  test('removing and clearing are persisted', () async {
    final recovery = EditorRecovery(storage);
    await recovery.load();
    await recovery.put('a', '1');
    await recovery.put('b', '2');
    await recovery.remove('a');

    final reloaded = EditorRecovery(storage);
    await reloaded.load();
    expect(reloaded.entries.map((e) => e.path), ['b']);

    await reloaded.clear();
    final empty = EditorRecovery(storage);
    await empty.load();
    expect(empty.entries, isEmpty);
  });

  test('the buffer count is capped, oldest first', () async {
    final recovery = EditorRecovery(storage);
    await recovery.load();
    final base = DateTime.utc(2026, 1, 1);
    for (var i = 0; i < EditorRecovery.maxBuffers + 5; i++) {
      await recovery.put(
        'file$i',
        'text $i',
        now: base.add(Duration(minutes: i)),
      );
    }
    expect(recovery.entries, hasLength(EditorRecovery.maxBuffers));
    // The newest survive; the first five were pruned.
    expect(recovery.entries.map((e) => e.path), contains('file${EditorRecovery.maxBuffers}'));
    expect(recovery.entries.map((e) => e.path), isNot(contains('file0')));
  });

  test('an oversized buffer is refused without destroying the old one',
      () async {
    final recovery = EditorRecovery(storage);
    await recovery.load();
    await recovery.put('a', 'small');
    await recovery.put('a', 'x' * (EditorRecovery.maxBufferBytes + 1));
    expect(recovery.entries.single.text, 'small');
  });

  test('entries survive malformed surrounding JSON', () async {
    File('${dir.path}/${EditorRecovery.fileName}').writeAsStringSync(
      jsonEncode({
        'buffers': [
          {'path': 'ok', 'text': 'body', 'updatedAt': '2026-01-01T00:00:00Z'},
          'not a map',
          {'path': '', 'text': 'no path'},
          {'text': 'missing path'},
        ],
      }),
    );
    final recovery = EditorRecovery(storage);
    await recovery.load();
    expect(recovery.entries.map((e) => e.path), ['ok']);
  });

  test('an AppState surfaces a buffer stashed by the previous process',
      () async {
    final first = AppState(SettingsStore(storage), ConversationStore(storage));
    await first.init();
    await first.stashEditorBuffer('lib/a.dart', 'unsaved text');
    first.dispose();

    final second = AppState(SettingsStore(storage), ConversationStore(storage));
    await second.init();
    expect(second.editorRecovery.entries.single.text, 'unsaved text');

    await second.clearEditorBuffer('lib/a.dart');
    expect(second.editorRecovery.entries, isEmpty);
    second.dispose();
  });

  test('a byte ceiling is enforced on load as well as write', () async {
    File('${dir.path}/${EditorRecovery.fileName}').writeAsStringSync(
      jsonEncode({
        'buffers': [
          {
            'path': 'huge',
            'text': 'x' * (EditorRecovery.maxBufferBytes + 10),
            'updatedAt': '2026-01-01T00:00:00Z',
          },
        ],
      }),
    );
    final recovery = EditorRecovery(storage);
    await recovery.load();
    expect(recovery.entries, isEmpty);
  });
}

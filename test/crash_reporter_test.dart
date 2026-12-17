import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/crash_reporter.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-crash-');
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  File file() => File('${dir.path}/${CrashReporter.fileName}');

  test('a crash is written synchronously, scrubbed and shown after restart',
      () {
    CrashReporter.install(directory: dir.path, appVersion: '0.10.0');
    CrashReporter.record(
      StateError(
          'bad token sk-ant-abcdefghijklmnopqrstuvwxyz and key '
          'sk-proj-1234567890abcdefghij'),
      StackTrace.current,
      kind: 'uncaught',
    );
    expect(file().existsSync(), isTrue);
    final raw = file().readAsStringSync();
    expect(raw, isNot(contains('sk-ant-abcdefghijklmnopqrstuvwxyz')));
    expect(raw, isNot(contains('sk-proj-1234567890abcdefghij')));

    // A new process reads what the previous one wrote.
    CrashReporter.install(directory: dir.path, appVersion: '0.10.0');
    final latest = CrashReporter.latest;
    expect(latest, isNotNull);
    expect(latest!.kind, 'uncaught');
    expect(latest.appVersion, '0.10.0');
    final preview = CrashReporter.preview(latest);
    expect(preview, contains('Antigravity 0.10.0'));
    expect(preview, contains('[REDACTED]'));
    expect(preview, isNot(contains('sk-ant-')));
    final home = Platform.environment['HOME'] ?? '';
    if (home.isNotEmpty) expect(preview, isNot(contains(home)));
  });

  test('at most five reports are kept, newest last', () {
    CrashReporter.install(directory: dir.path, appVersion: '0.10.0');
    for (var i = 0; i < 7; i++) {
      CrashReporter.record('failure $i', null, kind: 'test');
    }
    expect(CrashReporter.records, hasLength(CrashReporter.maxRecords));
    expect(CrashReporter.latest!.message, 'failure 6');
    expect(CrashReporter.records.first.message, 'failure 2');
  });

  test('discard removes one report, clear removes the file', () {
    CrashReporter.install(directory: dir.path, appVersion: '0.10.0');
    CrashReporter.record('first', null);
    CrashReporter.record('second', null);

    CrashReporter.discard();
    expect(CrashReporter.latest!.message, 'first');
    expect(file().existsSync(), isTrue);

    CrashReporter.clear();
    expect(CrashReporter.records, isEmpty);
    expect(file().existsSync(), isFalse);
  });

  test('a malformed file is ignored instead of blocking startup', () {
    file().writeAsStringSync('{not json');
    CrashReporter.install(directory: dir.path, appVersion: '0.10.0');
    expect(CrashReporter.records, isEmpty);
    expect(CrashReporter.latest, isNull);

    file().writeAsStringSync('{"crashes":[{"no":"date"}]}');
    CrashReporter.install(directory: dir.path, appVersion: '0.10.0');
    expect(CrashReporter.records, isEmpty);
  });

  test('the app surfaces a stored crash and can discard it', () async {
    final now = DateTime.utc(2026, 12, 18, 9);
    file().writeAsStringSync(
      jsonEncode({
        'crashes': [
          {
            'at': now.toIso8601String(),
            'kind': 'uncaught',
            'message': 'render failed',
            'stack': '#0 build (package:app/main.dart:1:1)',
            'appVersion': '0.10.0',
            'platform': 'linux',
          }
        ],
      }),
    );
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(
      SettingsStore(storage),
      ConversationStore(storage),
    );
    addTearDown(state.dispose);
    await state.init();

    expect(state.pendingCrash, isNotNull);
    expect(state.crashReportCount, 1);
    expect(state.crashPreview(), contains('render failed'));
    state.discardCrash();
    expect(state.pendingCrash, isNull);
    expect(state.crashReportCount, 0);
    expect(file().existsSync(), isFalse);
  });
}

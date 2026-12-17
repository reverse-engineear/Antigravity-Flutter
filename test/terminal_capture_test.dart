import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';

void main() {
  late Directory dir;
  late AppState state;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('agy-term-cap-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    state = AppState(SettingsStore(storage), ConversationStore(storage));
    await state.init();
    state.updateWorkspace(dir.path);
  });

  tearDown(() {
    state.dispose();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  TerminalTab tab({String title = 'shell'}) {
    final tab = TerminalTab(id: 'term_test', title: title);
    state.terminalTabs.add(tab);
    state.activeTerminal = state.terminalTabs.length - 1;
    return tab;
  }

  test('only the tail is shared, and only after the explicit call', () {
    final shell = tab();
    for (var i = 0; i < 500; i++) {
      shell.log.add('line $i');
    }
    shell.log.add('token sk-ant-abcdefghijklmnopqrstuvwxyz');
    expect(state.current!.messages, isEmpty);

    final transcript = state.terminalTranscript(maxLines: 200);
    expect(transcript, contains('line 499'));
    expect(transcript, contains('line 301'));
    expect(transcript, isNot(contains('line 300')));
    expect(transcript, isNot(contains('sk-ant-abcdefghijklmnopqrstuvwxyz')));
    expect(transcript, contains('[REDACTED]'));

    final shared = state.shareTerminalTranscript(maxLines: 200);
    expect(shared, 200);
    final message = state.current!.messages.single;
    expect(message.text, contains('Terminal output shared with the agent'));
    expect(message.text, contains('line 499'));
    expect(message.text, isNot(contains('line 300')));
    expect(message.text, isNot(contains('sk-ant-')));
  });

  test('an empty terminal shares nothing', () {
    tab();
    expect(state.terminalTranscript(), isEmpty);
    expect(state.shareTerminalTranscript(), 0);
    expect(state.current!.messages, isEmpty);
  });

  test('sharing during a run queues instead of splitting tool results', () {
    final shell = tab(title: 'run');
    shell.log.addAll(['\$ make test', 'all good']);
    state.streaming = true;
    expect(state.shareTerminalTranscript(), 2);
    expect(state.pendingSteering, 1);
    state.streaming = false;
    // It was not appended to the history mid-batch.
    expect(state.current!.messages, isEmpty);
  });
}

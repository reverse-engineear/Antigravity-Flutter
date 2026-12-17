import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';

/// A provider that records every history it is sent and can steer the run from
/// inside the stream, which is exactly when the user types mid-turn.
class _SteeringClient implements LlmClient {
  final List<List<LlmEvent>> turns;
  final List<List<ChatMessage>> histories = [];
  void Function(int call)? onCall;
  int calls = 0;

  _SteeringClient(this.turns, {this.onCall});

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    histories.add(List<ChatMessage>.from(history));
    final index = calls < turns.length ? calls : turns.length - 1;
    onCall?.call(calls);
    calls++;
    for (final event in turns[index]) {
      yield event;
    }
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => const [];
}

void main() {
  late Directory dir;
  late AppState state;
  late _SteeringClient client;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-steer-');
    File('${dir.path}/notes.txt').writeAsStringSync('hello\n');
    final storage = Storage(directory: dir, enforcePermissions: false);
    client = _SteeringClient(
      [
        // Turn 1: one tool call, so the loop has a batch to finish.
        [
          const LlmToolCall('call_1', 'read_file', {'path': 'notes.txt'}),
          const LlmDone('tool_calls'),
        ],
        // Turn 2: text only. The user steers while this reply streams.
        [const LlmText('I read the file.'), const LlmDone('stop')],
        // Turn 3: the model answers the steered message.
        [const LlmText('Now checking the tests.'), const LlmDone('stop')],
      ],
    );
  });

  tearDown(() {
    state.dispose();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<AppState> boot() async {
    final storage = Storage(directory: dir, enforcePermissions: false);
    final app = AppState(
      SettingsStore(storage),
      ConversationStore(storage),
      clientOverride: () => client,
    );
    await app.init();
    app.updateWorkspace(dir.path);
    app.settings
      ..autoApproveTools = true
      ..requireApprovalForDangerous = false;
    app.sandboxMode = SandboxMode.off;
    state = app;
    return app;
  }

  test('a message sent mid-run is injected after the tool batch', () async {
    final app = await boot();
    client.onCall = (call) {
      // Second model call: the tool batch has completed and the assistant is
      // streaming; this is when the composer accepts a queued message.
      if (call == 1) expect(app.steer('also run the tests'), isTrue);
    };

    await app.send('read the notes');

    expect(client.calls, 3);
    // The steer landed in the third request, after the tool result.
    final third = client.histories[2];
    final steerIndex =
        third.indexWhere((message) => message.text == 'also run the tests');
    final toolIndex = third.indexWhere((message) => message.role == ChatRole.tool);
    expect(steerIndex, greaterThan(toolIndex));
    expect(third[steerIndex].role, ChatRole.user);
    // It was delivered once, not duplicated into the next turn.
    expect(
      third.where((message) => message.text == 'also run the tests'),
      hasLength(1),
    );
    expect(app.pendingSteering, 0);
    expect(app.current!.messages.last.text, 'Now checking the tests.');
  });

  test('steering is refused when no run is active', () async {
    final app = await boot();
    expect(app.steer('do something'), isFalse);
    expect(app.pendingSteering, 0);
  });

  test('a queued message survives a stop and stays in the history', () async {
    final app = await boot();
    client.onCall = (call) {
      if (call == 1) {
        expect(app.steer('keep this note'), isTrue);
        app.stop();
      }
    };

    await app.send('read the notes');

    // The run stopped before the next request, but the note is preserved for
    // the user and the following turn.
    expect(client.calls, 2);
    expect(app.pendingSteering, 0);
    expect(
      app.current!.messages.map((message) => message.text),
      contains('keep this note'),
    );
    expect(app.runStatus, isNot('Working'));
  });
}

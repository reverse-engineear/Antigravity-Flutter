import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';

class ScriptedClient implements LlmClient {
  final List<List<LlmEvent>> turns;
  int calls = 0;

  ScriptedClient(this.turns);

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    final index = calls < turns.length ? calls : turns.length - 1;
    calls++;
    for (final event in turns[index]) {
      yield event;
    }
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => const [];
}

void main() {
  test('independent read-only tools run concurrently in call order', () async {
    var active = 0;
    var maxActive = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      active++;
      if (active > maxActive) maxActive = active;
      // The first request is slower, so the second finishes first; the
      // transcript must still list them in call order.
      final slow = request.uri.path == '/first';
      await Future<void>.delayed(Duration(milliseconds: slow ? 300 : 80));
      request.response.write(slow ? 'FIRST-BODY' : 'SECOND-BODY');
      await request.response.close();
      active--;
    });

    final dir = Directory.systemTemp.createTempSync('agy-parallel-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    final first = 'http://127.0.0.1:${server.port}/first';
    final second = 'http://127.0.0.1:${server.port}/second';
    final scripted = ScriptedClient([
      [
        LlmToolCall('a', 'web_fetch', {'url': first}),
        LlmToolCall('b', 'web_fetch', {'url': second}),
        const LlmDone('tool_calls'),
      ],
      [const LlmText('Fetched both.'), const LlmDone('stop')],
    ]);
    final state = AppState(
      SettingsStore(storage),
      ConversationStore(storage),
      clientOverride: () => scripted,
    );
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await state.init();
    state.settings
      ..workspacePath = dir.path
      ..autoApproveTools = true
      ..requireApprovalForDangerous = false
      ..resumeInterruptedRuns = false
      ..selfCheckOnFinish = false;
    state.sandboxMode = SandboxMode.off;

    await state.send('fetch both');

    expect(
      maxActive,
      greaterThanOrEqualTo(2),
      reason: 'both web_fetch calls should be in flight at once',
    );
    final toolMessages = state.current!.messages
        .where((message) => message.role == ChatRole.tool)
        .toList();
    expect(toolMessages, hasLength(2));
    expect(toolMessages[0].toolCallId, 'a');
    expect(toolMessages[0].text, contains('FIRST-BODY'));
    expect(toolMessages[1].toolCallId, 'b');
    expect(toolMessages[1].text, contains('SECOND-BODY'));
    expect(state.current!.messages.last.text, 'Fetched both.');
  });
}

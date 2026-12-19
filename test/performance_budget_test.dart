import 'dart:async';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/artifacts.dart';
import 'package:antigravity_flutter/core/services/checkpoints.dart';
import 'package:antigravity_flutter/core/services/context.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/run_store.dart';
import 'package:antigravity_flutter/core/services/startup.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/services/tools.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_home.dart';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';

class FloodClient implements LlmClient {
  final int chunks;
  FloodClient(this.chunks);

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    for (var i = 0; i < chunks; i++) {
      yield const LlmText('token ');
    }
    yield const LlmDone('stop');
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => const [];
}

void main() {
  test(
    'long-session persistence caps bound runs, artifacts and checkpoints',
    () async {
      final dir = Directory.systemTemp.createTempSync('agy-caps-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final storage = Storage(directory: dir, enforcePermissions: false);
      final store = RunStore(storage);
      for (var i = 0; i < 35; i++) {
        store.begin(
          conversationId: 'c$i',
          workspace: dir.path,
          modelLabel: 'Gemini 3 Pro',
          lastUserText: 'run $i',
          messageIndex: 0,
        );
      }
      expect(store.runs.length, RunStore.maxRuns);
      expect(store.runs.length, 20);
      final run = store.runs.first;
      for (var i = 0; i < 200; i++) {
        store.noteToolStart(run, 't$i', 'read_file', {'path': 'a$i'});
        store.noteToolEnd(run, 't$i', status: 'done', output: 'x' * 5000);
      }
      expect(run.tools.first.output.length, lessThanOrEqualTo(801));

      final artifacts = <Artifact>[];
      for (var i = 0; i < 260; i++) {
        ArtifactService.register(
          artifacts,
          Artifact(
            path: 'generated/f$i.txt',
            kind: ArtifactKind.data,
            title: 'f$i.txt',
          ),
        );
      }
      expect(artifacts.length, ArtifactService.maxArtifacts);
      expect(artifacts.length, 200);
      // Pinned entries survive pruning.
      artifacts.clear();
      ArtifactService.register(
        artifacts,
        Artifact(
          path: 'pinned.txt',
          kind: ArtifactKind.data,
          title: 'pinned.txt',
          pinned: true,
        ),
      );
      for (var i = 0; i < 250; i++) {
        ArtifactService.register(
          artifacts,
          Artifact(path: 'x$i.txt', kind: ArtifactKind.data, title: 'x$i.txt'),
        );
      }
      expect(artifacts.length, 200);
      expect(artifacts.any((a) => a.path == 'pinned.txt'), isTrue);

      final conversation = Conversation(
        id: 'c',
        title: 'c',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        workspace: '',
        modelLabel: 'Gemini 3 Pro',
      );
      for (var i = 0; i < 45; i++) {
        conversation.checkpoints.add(
          Checkpoint(
            id: 'cp$i',
            label: 'cp$i',
            messageIndex: i,
            createdAt: DateTime.now(),
            files: [
              CheckpointFile(path: 'a.txt', existed: true, content: 'x' * 1000),
            ],
          ),
        );
      }
      CheckpointService.prune(conversation);
      expect(conversation.checkpoints.length, lessThanOrEqualTo(30));
      expect(
        conversation.checkpoints.fold<int>(0, (s, c) => s + c.byteSize),
        lessThanOrEqualTo(4 * 1024 * 1024),
      );

      final clipped = clipToolOutput('a' * 100000);
      expect(clipped.clipped, isTrue);
      expect(clipped.text.length, lessThan(30000));
      final big = List.generate(500, (i) => 'line $i').join('\n');
      expect(
        estimateHistoryTokens([
          ChatMessage(id: 'm', role: ChatRole.user, text: big),
        ]),
        greaterThan(0),
      );
    },
  );

  test(
    'streaming token flood is coalesced and delivers the full text',
    () async {
      final dir = Directory.systemTemp.createTempSync('agy-flood-');
      final storage = Storage(directory: dir, enforcePermissions: false);
      final state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
        clientOverride: () => FloodClient(400),
      );
      addTearDown(() {
        state.dispose();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      await state.init();
      state.settings
        ..autoApproveTools = true
        ..requireApprovalForDangerous = false
        ..resumeInterruptedRuns = false
        ..selfCheckOnFinish = false;
      var notifications = 0;
      state.addListener(() => notifications++);
      await state.send('flood me');
      final message = state.current!.messages.last;
      expect(message.text.length, 400 * 'token '.length);
      expect(notifications, lessThan(100));
      expect(notifications, greaterThan(0));
    },
  );

  test('focus state toggles the background polling guard', () async {
    final dir = Directory.systemTemp.createTempSync('agy-focus-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await state.init();
    expect(AppActivity.active, isTrue);
    state.setAppActive(false);
    expect(state.appActive, isFalse);
    expect(AppActivity.active, isFalse);
    state.setAppActive(true);
    expect(state.appActive, isTrue);
    expect(AppActivity.active, isTrue);
  });

  testWidgets(
    'transcript and tool cards are virtualized for a long conversation',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final dir = Directory.systemTemp.createTempSync('agy-virt-');
      final storage = Storage(directory: dir, enforcePermissions: false);
      final state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
      );
      addTearDown(() {
        state.dispose();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      await tester.runAsync(state.init);
      final conversation = Conversation(
        id: 'virtual',
        title: 'virtual',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        workspace: dir.path,
        modelLabel: 'Gemini 3 Pro',
      );
      for (var i = 0; i < 1000; i++) {
        conversation.messages.add(
          ChatMessage(
            id: 'm$i',
            role: ChatRole.assistant,
            text: 'message $i ' * 20,
            modelLabel: 'Gemini 3 Pro',
            toolCalls: [
              ToolCallRecord(
                id: 'call$i',
                name: 'read_file',
                args: const {'path': 'lib/a.dart'},
                status: ToolStatus.done,
                output: 'ok',
              ),
            ],
          ),
        );
      }
      state.current = conversation;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: HubHome(state: state, conversationMode: true)),
        ),
      );
      await tester.pump();
      final markdownCount = find.byType(MarkdownBody).evaluate().length;
      expect(markdownCount, lessThan(30));
      expect(find.textContaining('message '), findsWidgets);
    },
  );
}

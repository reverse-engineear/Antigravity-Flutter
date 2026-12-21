import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_home.dart';
import 'package:antigravity_flutter/main.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Lets real file IO started by widget callbacks complete. Each IO await needs
/// the real event loop plus a pump to drain its microtask in the fake zone.
Future<void> settleFileIo(WidgetTester tester) async {
  for (var i = 0; i < 25; i++) {
    await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle();
}

void main() {
  late Directory dir;
  late Storage storage;
  late AppState state;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('agy-undo-');
    storage = Storage(directory: dir, enforcePermissions: false);
    state = AppState(SettingsStore(storage), ConversationStore(storage));
    await state.init();
  });

  tearDown(() {
    state.dispose();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Conversation buildConversation({
    required String workspace,
    required String filePath,
    required bool withCheckpoints,
  }) {
    final now = DateTime.now();
    return Conversation(
      id: 'c1',
      title: 'Undo test',
      createdAt: now,
      updatedAt: now,
      workspace: workspace,
      modelLabel: 'Test',
      messages: [
        ChatMessage(id: 'u1', role: ChatRole.user, text: 'first prompt'),
        ChatMessage(id: 'a1', role: ChatRole.assistant, text: 'first reply'),
        ChatMessage(id: 'u2', role: ChatRole.user, text: 'second prompt'),
        ChatMessage(id: 'a2', role: ChatRole.assistant, text: 'second reply'),
      ],
      checkpoints: withCheckpoints
          ? [
        Checkpoint(
          id: 'cp1',
          label: 'Before write',
          messageIndex: 0,
          createdAt: now,
          files: [
            CheckpointFile(
              path: filePath,
              existed: true,
              content: 'version 1',
            ),
            CheckpointFile(
              path: '${File(filePath).parent.path}/created.txt',
              existed: false,
            ),
          ],
        ),
        Checkpoint(
          id: 'cp2',
          label: 'Before second write',
          messageIndex: 2,
          createdAt: now.add(const Duration(seconds: 1)),
          files: [
            CheckpointFile(
              path: filePath,
              existed: true,
              content: 'version 2',
            ),
          ],
        ),
      ]
          : [],
    );
  }

  test(
    'undoToMessage previews and restores all changes since a message',
        () async {
      final work = Directory('${dir.path}/work')
        ..createSync();
      final file = File('${work.path}/main.txt')
        ..writeAsStringSync('version 3');
      final created = File('${work.path}/created.txt')
        ..writeAsStringSync('agent created this');
      final convo = buildConversation(
        workspace: work.path,
        filePath: file.path,
        withCheckpoints: true,
      );
      state.current = convo;
      state.conversations.add(convo);

      final preview = await state.previewUndoToMessage(0);
      expect(preview.hasFileChanges, isTrue);
      expect(preview.checkpointCount, 2);
      expect(preview.files.map((f) => '${f.name}:${f.action.name}').toList(), [
        'created.txt:delete',
        'main.txt:modified',
      ]);

      final result = await state.undoToMessage(0);
      expect(result.ok, isTrue);
      expect(result.restored, 1);
      expect(result.deleted, 1);
      expect(result.messagesRemoved, 4);
      expect(result.prompt, 'first prompt');
      expect(file.readAsStringSync(), 'version 1');
      expect(created.existsSync(), isFalse);
      expect(convo.messages, isEmpty);
      expect(convo.checkpoints, isEmpty);
      expect(state.pendingComposerText, 'first prompt');
      expect(state.pendingComposerRevision, 1);
    },
  );

  test(
    'undoToMessage rewinds only the conversation when nothing was changed',
        () async {
      final work = Directory('${dir.path}/work')
        ..createSync();
      final file = File('${work.path}/main.txt')
        ..writeAsStringSync('untouched');
      final convo = buildConversation(
        workspace: work.path,
        filePath: file.path,
        withCheckpoints: false,
      );
      state.current = convo;
      state.conversations.add(convo);

      final preview = await state.previewUndoToMessage(2);
      expect(preview.hasFileChanges, isFalse);

      final result = await state.undoToMessage(2);
      expect(result.ok, isTrue);
      expect(result.filesChanged, isFalse);
      expect(convo.messages.map((m) => m.id).toList(), ['u1', 'a1']);
      expect(convo.messages.last.text, 'first reply');
      expect(file.readAsStringSync(), 'untouched');
      expect(state.pendingComposerText, 'second prompt');
    },
  );

  testWidgets(
      'chat shows Undo to Here, confirms and restores files', (tester,) async {
    final work = Directory('${dir.path}/work')
      ..createSync();
    final file = File('${work.path}/main.txt')
      ..writeAsStringSync('version 3');
    final convo = buildConversation(
      workspace: work.path,
      filePath: file.path,
      withCheckpoints: true,
    );
    state.current = convo;
    state.conversations.add(convo);

    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          notifier: state,
          child: ListenableBuilder(
            listenable: state,
            builder: (context, _) =>
                Scaffold(body: HubHome(state: state, conversationMode: true)),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    // Right-clicking the user bubble opens Copy Message / Undo to Here.
    await tester.tap(find.text('second prompt'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('Copy Message'), findsOneWidget);
    expect(find.text('Undo to Here'), findsOneWidget);
    await tester.tap(find.text('Undo to Here'));
    await settleFileIo(tester);

    expect(find.text('Confirm Undo'), findsOneWidget);
    expect(find.text('main.txt'), findsOneWidget);
    expect(find.text('Modified'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('confirm-undo-confirm')));
    await settleFileIo(tester);

    expect(find.text('second prompt'), findsOneWidget);
    final fields = tester
        .widgetList<EditableText>(
      find.descendant(
        of: find.byType(HubComposer),
        matching: find.byType(EditableText),
      ),
    )
        .toList();
    expect(
      fields.any((field) => field.controller.text == 'second prompt'),
      isTrue,
    );
    expect(file.readAsStringSync(), 'version 2');
    expect(convo.messages.map((m) => m.id).toList(), ['u1', 'a1']);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets(
      'hovering a user message reveals its undo button', (tester,) async {
    final work = Directory('${dir.path}/work')
      ..createSync();
    final file = File('${work.path}/main.txt')
      ..writeAsStringSync('v2');
    File('${work.path}/created.txt').writeAsStringSync('created');
    final convo = buildConversation(
      workspace: work.path,
      filePath: file.path,
      withCheckpoints: true,
    );
    state.current = convo;
    state.conversations.add(convo);

    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          notifier: state,
          child: ListenableBuilder(
            listenable: state,
            builder: (context, _) =>
                Scaffold(body: HubHome(state: state, conversationMode: true)),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await tester.pump();
    await gesture.moveTo(tester.getCenter(find.text('first prompt')));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Undo to this point'), findsWidgets);
    await tester.tap(find
        .byTooltip('Undo to this point')
        .first);
    await settleFileIo(tester);
    expect(find.text('Confirm Undo'), findsOneWidget);
    expect(find.text('created.txt'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm-undo-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Confirm Undo'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });
}

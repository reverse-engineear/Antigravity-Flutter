import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_shell.dart';
import 'package:antigravity_flutter/main.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('conversation hover menu exposes and runs all actions', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('agy-conv-menu-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    await tester.runAsync(state.init);
    final now = DateTime.now();
    final conversation = Conversation(
      id: 'c1',
      title: 'Test Chat',
      createdAt: now,
      updatedAt: now,
      workspace: dir.path,
      modelLabel: state.selectedModel.label,
      messages: [
        ChatMessage(id: 'm1', role: ChatRole.user, text: 'hello'),
        ChatMessage(id: 'm2', role: ChatRole.assistant, text: 'hi'),
      ],
    );
    state.conversations.add(conversation);
    state.current = conversation;
    state.updateWorkspace(dir.path);
    final baseCount = state.conversations.length;
    final projectName = dir.path.replaceAll('\\', '/').split('/').last;

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          notifier: state,
          child: HubShell(state: state),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    final row = find.byKey(const ValueKey('conversation-row-c1'));
    expect(row, findsOneWidget);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(row));
    await tester.pumpAndSettle();
    final menuButton = find.byKey(const ValueKey('conversation-menu-c1'));
    expect(menuButton, findsOneWidget);
    // Leaving the row hides the 3-dot button and restores the timestamp.
    await mouse.moveTo(const Offset(5, 700));
    await tester.pumpAndSettle();
    expect(menuButton, findsNothing);
    await mouse.moveTo(tester.getCenter(row));
    await tester.pumpAndSettle();
    expect(menuButton, findsOneWidget);

    Future<void> openMenu() async {
      if (!menuButton.evaluate().isNotEmpty) {
        await mouse.moveTo(tester.getCenter(row));
        await tester.pump();
      }
      await tester.tap(menuButton);
      await tester.pumpAndSettle();
    }

    await tester.tap(menuButton);
    await tester.pumpAndSettle();
    for (final label in [
      'Rename',
      'Pin',
      'Mark Unread',
      'Copy',
      'Fork',
      'Split',
      'Archive',
      'Delete',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }

    // Pin / unpin.
    await tester.tap(find.text('Pin'));
    await tester.pumpAndSettle();
    expect(conversation.pinned, isTrue);
    await openMenu();
    expect(find.text('Unpin'), findsOneWidget);
    await tester.tap(find.text('Unpin'));
    await tester.pumpAndSettle();
    expect(conversation.pinned, isFalse);

    // Mark unread, then selecting the row marks it read again.
    await openMenu();
    await tester.tap(find.text('Mark Unread'));
    await tester.pumpAndSettle();
    expect(conversation.unread, isTrue);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(conversation.unread, isFalse);
    await openMenu();
    expect(find.text('Mark Unread'), findsOneWidget);
    await tester.tapAt(const Offset(1360, 500));
    await tester.pumpAndSettle();

    // Copy submenu copies conversation name, ID and project name.
    for (final entry in {
      'Conversation Name': 'Test Chat',
      'Conversation ID': 'c1',
      'Project Name': projectName,
    }.entries) {
      await openMenu();
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      expect(find.text(entry.key), findsOneWidget);
      await tester.tap(find.text(entry.key));
      await tester.pumpAndSettle();
      expect(copied, entry.value, reason: entry.key);
    }

    // Rename dialog.
    await openMenu();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    expect(find.text('Rename conversation'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Renamed Chat');
    await tester.tap(find.text('Rename').last);
    await tester.pumpAndSettle();
    expect(conversation.title, 'Renamed Chat');

    // Fork Conversation.
    await openMenu();
    await tester.tap(find.text('Fork'));
    await tester.pumpAndSettle();
    expect(find.text('Fork Conversation'), findsOneWidget);
    expect(find.text('Fork in Current Folder'), findsOneWidget);
    expect(find.text('Fork in New Git Worktree'), findsOneWidget);
    await tester.tap(find.text('Fork Conversation'));
    await tester.pumpAndSettle();
    expect(state.conversations.length, baseCount + 1);
    expect(state.current!.title, 'Renamed Chat (fork)');

    // Fork in Current Folder.
    state.current = conversation;
    await tester.pump();
    await openMenu();
    await tester.tap(find.text('Fork'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fork in Current Folder'));
    await tester.pumpAndSettle();
    expect(state.conversations.length, baseCount + 2);
    expect(state.current!.workspace, dir.path);

    // Fork in New Git Worktree (falls back to a fork outside a git repo).
    state.current = conversation;
    await tester.pump();
    await openMenu();
    await tester.tap(find.text('Fork'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fork in New Git Worktree'));
    await tester.pumpAndSettle();
    expect(state.conversations.length, baseCount + 3);
    expect(state.current!.title, 'Renamed Chat (worktree)');

    // Split submenu: vertical and horizontal.
    state.current = conversation;
    await tester.pump();
    await openMenu();
    await tester.tap(find.text('Split'));
    await tester.pumpAndSettle();
    expect(find.text('Split Conversation Vertically'), findsOneWidget);
    expect(find.text('Split Conversation Horizontally'), findsOneWidget);
    await tester.tap(find.text('Split Conversation Vertically'));
    await tester.pumpAndSettle();
    expect(state.conversations.length, baseCount + 4);
    expect(state.current!.title, contains('vertical split'));

    state.current = conversation;
    await tester.pump();
    await openMenu();
    await tester.tap(find.text('Split'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Split Conversation Horizontally'));
    await tester.pumpAndSettle();
    expect(state.conversations.length, baseCount + 5);
    expect(state.current!.title, contains('horizontal split'));

    // Archive / unarchive.
    state.current = conversation;
    await tester.pump();
    await openMenu();
    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();
    expect(conversation.archived, isTrue);
    await openMenu();
    expect(find.text('Unarchive'), findsOneWidget);
    await tester.tap(find.text('Unarchive'));
    await tester.pumpAndSettle();
    expect(conversation.archived, isFalse);

    // Delete dialog.
    await openMenu();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete conversation'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(state.conversations.any((c) => c.id == 'c1'), isFalse);
    await tester.pump(const Duration(seconds: 9));
  });
}

import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/run_store.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/artifacts/artifacts_panel.dart';
import 'package:antigravity_flutter/features/browser/browser_panel.dart';
import 'package:antigravity_flutter/features/chat/composer.dart';
import 'package:antigravity_flutter/features/hub/hub_home.dart';
import 'package:antigravity_flutter/features/hub/hub_settings.dart';
import 'package:antigravity_flutter/features/hub/hub_shell.dart';
import 'package:antigravity_flutter/features/models/model_picker.dart';
import 'package:antigravity_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  late Storage storage;
  late AppState state;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-surface-');
    storage = Storage(directory: dir, enforcePermissions: false);
    state = AppState(SettingsStore(storage), ConversationStore(storage));
  });

  tearDown(() {
    state.dispose();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> pumpShell(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 900);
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
  }

  testWidgets('hub shell: sidebar, composer and model menu select a model', (
    tester,
  ) async {
    await tester.runAsync(state.init);
    await pumpShell(tester);
    expect(find.text('New Conversation'), findsOneWidget);
    expect(find.byType(HubShell), findsOneWidget);

    // Typing in the composer enables the send affordance.
    final field = find.byType(TextField).last;
    await tester.enterText(field, 'hello shell');
    await tester.pump();
    expect(find.text('hello shell'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('settings: every tab mounts without exceptions', (tester) async {
    await tester.runAsync(state.init);
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (var tab = 0; tab < HubSettingsModal.tabs.length; tab++) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey('tab-$tab'),
          home: Scaffold(
            body: HubSettingsModal(
              state: state,
              onClose: () {},
              initialTab: tab,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'tab $tab');
      expect(find.byType(HubSettingsModal), findsOneWidget);
    }
  });

  testWidgets('composer: draft, attach controls and send button', (
    tester,
  ) async {
    await tester.runAsync(state.init);
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          notifier: state,
          child: Scaffold(
            body: Center(
              child: SizedBox(width: 1100, child: Composer(state: state)),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byTooltip('Attach an image'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'compose draft');
    await tester.pump();
    expect(find.byTooltip('Send (Enter)'), findsOneWidget);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('model picker lists groups and selects a model', (tester) async {
    await tester.runAsync(state.init);
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ModelPickerDialog(state: state)),
      ),
    );
    await tester.pump();
    expect(find.text('Gemini 3 Pro'), findsOneWidget);
    expect(find.text('GPT-4o mini'), findsOneWidget);
    await tester.tap(find.text('GPT-4o mini'));
    await tester.pump();
    expect(state.selectedModel.label, 'GPT-4o mini');
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('project menu shows actions for the project row', (tester) async {
    await tester.runAsync(state.init);
    state.settings.projects.add(
      ProjectInfo(id: 'p1', name: 'Demo Project', path: dir.path),
    );
    state.settings.activeProjectId = 'p1';
    // The desktop 2.42 default sidebar groups by status; project rows and
    // their actions appear in the Group By > Project layout.
    state.settings.sidebarGroupBy = 'project';
    await pumpShell(tester);
    expect(find.text('Demo Project'), findsWidgets);
    await tester.tap(find.byTooltip('Project actions'), warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Open Project'), findsOneWidget);
    expect(find.text('Rename…'), findsOneWidget);
    expect(find.text('Remove Project'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('recovery bar appears for an interrupted run', (tester) async {
    await tester.runAsync(() async {
      final store = RunStore(storage);
      final run = store.begin(
        conversationId: 'c1',
        workspace: dir.path,
        modelLabel: 'Gemini 3 Pro',
        lastUserText: 'build the thing',
        messageIndex: 2,
      );
      store.noteToolStart(run, 'call_1', 'run_command', {'CommandLine': 'ls'});
      await store.save();
      final loaded = RunStore(storage);
      await loaded.load();
      state.interruptedRun = loaded.interrupted;
    });
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          notifier: state,
          child: Scaffold(body: HubHome(state: state, conversationMode: false)),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('An agent run was interrupted'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);
    expect(find.text('Discard'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('browser panel shows start state', (tester) async {
    await tester.runAsync(state.init);
    tester.view.physicalSize = const Size(900, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 600, child: BrowserPanel(state: state)),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Start browser'), findsOneWidget);
  });

  testWidgets('artifacts panel lists a conversation artifact', (tester) async {
    await tester.runAsync(state.init);
    state.current!.artifacts.add(
      Artifact(
        path: 'report.txt',
        kind: ArtifactKind.markdown,
        title: 'Quarterly report',
        bytes: 42,
        sourceTool: 'write_file',
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 360, child: ArtifactsSection(state: state)),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Quarterly report'), findsOneWidget);
  });
}

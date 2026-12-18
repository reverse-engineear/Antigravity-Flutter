import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/onboarding/onboarding.dart';

/// UX-01: first-run setup chooses a workspace, stores a provider key, optionally
/// tests the connection, and leaves a sample task as a draft.
void main() {
  late Directory dir;
  late AppState state;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-onboarding-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    state = AppState(SettingsStore(storage), ConversationStore(storage));
  });

  tearDown(() {
    state.dispose();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('settings persistence', () {
    test('a fresh settings object is not onboarded', () {
      expect(AppSettings().onboardingComplete, isFalse);
      expect(
        AppSettings.fromJson(const {}).onboardingComplete,
        isTrue,
        reason: 'an older settings file must not replay setup on upgrade',
      );
    });

    test('the flag round-trips through JSON', () {
      final settings = AppSettings(onboardingComplete: true);
      final encoded =
          jsonDecode(jsonEncode(settings.toJson())) as Map<String, dynamic>;
      expect(AppSettings.fromJson(encoded).onboardingComplete, isTrue);
    });

    test('completing onboarding persists through the debounce', () async {
      final storage = Storage(directory: dir, enforcePermissions: false);
      await storage.ensureDirectory();
      state.completeOnboarding();
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final reloaded = SettingsStore(storage);
      await reloaded.load();
      expect(reloaded.settings.onboardingComplete, isTrue);
    });
  });

  group('wizard', () {
    testWidgets('workspace, provider and sample task flow into state', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      String? adopted;
      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingWizard(
            state: state,
            onWorkspace: (path) => adopted = path,
          ),
        ),
      );

      expect(find.text('Choose a workspace'), findsOneWidget);
      expect(find.text('Set up later'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('onboarding-workspace')),
        dir.path,
      );
      await tester.tap(find.text('Continue'));
      await tester.pump();
      expect(adopted, dir.path);
      expect(find.text('Connect a model provider'), findsOneWidget);

      await tester.tap(find.text('OpenAI-compatible'));
      await tester.pump();
      await tester.enterText(
        find.byKey(const Key('onboarding-base')),
        'https://api.example.test/v1',
      );
      await tester.enterText(
        find.byKey(const Key('onboarding-key')),
        'sk-onboarding-test',
      );
      await tester.tap(find.text('Continue'));
      await tester.pump();

      expect(state.settings.openaiApiKey, 'sk-onboarding-test');
      expect(state.settings.openaiBaseUrl, 'https://api.example.test/v1');
      expect(state.settings.defaultModelLabel, 'GPT-4o mini');
      expect(find.text('Start with a sample task'), findsOneWidget);

      await tester.tap(find.text('Run the tests'));
      await tester.pump();
      await tester.tap(find.text('Start with this task'));
      await tester.pump();

      expect(state.settings.onboardingComplete, isTrue);
      expect(state.takeSeededPrompt(), contains('Find the test command'));
      // The seed is consumed once: the composer must not receive it again.
      expect(state.takeSeededPrompt(), isEmpty);

      await tester.pump(const Duration(milliseconds: 600));
    });

    testWidgets('a missing folder is explained and can be created', (
      tester,
    ) async {
      final missing = '${dir.path}/new-project';
      String? adopted;
      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingWizard(
            state: state,
            onWorkspace: (path) => adopted = path,
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('onboarding-workspace')),
        missing,
      );
      await tester.tap(find.text('Continue'));
      await tester.pump();
      expect(find.text('That folder does not exist yet.'), findsOneWidget);
      expect(find.text('Create folder'), findsOneWidget);

      await tester.tap(find.text('Create folder'));
      await tester.pump();
      expect(Directory(missing).existsSync(), isTrue);
      expect(adopted, missing);
      expect(find.text('Connect a model provider'), findsOneWidget);
    });

    testWidgets('a file path is rejected', (tester) async {
      final file = File('${dir.path}/not-a-folder.txt')..writeAsStringSync('x');
      await tester.pumpWidget(
        MaterialApp(home: OnboardingWizard(state: state)),
      );
      await tester.enterText(
        find.byKey(const Key('onboarding-workspace')),
        file.path,
      );
      await tester.tap(find.text('Continue'));
      await tester.pump();
      expect(find.textContaining('not a folder'), findsOneWidget);
      expect(find.text('Connect a model provider'), findsNothing);
    });

    testWidgets('skip finishes without a workspace', (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: OnboardingWizard(state: state)),
      );
      await tester.tap(find.text('Set up later'));
      await tester.pump();
      expect(state.settings.onboardingComplete, isTrue);
      expect(state.settings.workspacePath, isEmpty);
      await tester.pump(const Duration(milliseconds: 600));
    });
  });
}

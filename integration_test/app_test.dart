import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/launch.dart';
import 'package:antigravity_flutter/core/services/run_store.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_shell.dart';
import 'package:antigravity_flutter/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// TST-01 Linux integration test (run with flutter drive / xvfb-run):
/// cold start of the real hub shell, opening a workspace, sending a prompt to
/// a real loopback provider, approving a tool call and the recovery banner.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('cold start, workspace, loopback prompt, tool approval',
      (tester) async {
    final workspace = Directory.systemTemp.createTempSync('agy-it-ws-');
    final data = Directory.systemTemp.createTempSync('agy-it-data-');
    File('${workspace.path}/hello.txt').writeAsStringSync('hello\n');

    var requests = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await utf8.decoder.bind(request).join();
      requests++;
      request.response.headers.contentType =
          ContentType.parse('text/event-stream');
      if (requests == 1) {
        request.response.write(
          'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1",'
          '"type":"function","function":{"name":"run_command",'
          '"arguments":"{\\"CommandLine\\":\\"echo hi\\"}"}}]}}]}\n\n'
          'data: {"choices":[{"delta":{},"finish_reason":"tool_calls"}]}\n\n'
          'data: [DONE]\n\n',
        );
      } else {
        request.response.write(
          'data: {"choices":[{"delta":{"content":"Done from loopback."}}]}\n\n'
          'data: {"choices":[{"delta":{},"finish_reason":"stop"}]}\n\n'
          'data: [DONE]\n\n',
        );
      }
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));

    final storage = Storage(directory: data, enforcePermissions: false);
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    await state.init();
    state.settings
      ..autoApproveTools = false
      ..requireApprovalForDangerous = true
      ..resumeInterruptedRuns = false
      ..selfCheckOnFinish = false
      ..onboardingComplete = true
      ..telemetryConsent = 'denied';
    state.sandboxMode = SandboxMode.off;
    const label = 'Loopback';
    final model = ModelInfo(
      label: label,
      modelId: 'test-model',
      provider: 'openai',
      group: 'Custom',
      isCustom: true,
      baseUrl: 'http://127.0.0.1:${server.port}/v1',
    );
    state.settings.customModels.add(model);
    state.settings.modelApiKeys[label] = 'sk-test-key';
    state.selectModel(model);
    state.applyLaunchRequest(LaunchRequest(workspace: workspace.path));
    expect(state.settings.workspacePath, workspace.path);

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
    expect(find.byType(HubShell), findsOneWidget);
    expect(find.text('New Conversation'), findsWidgets);

    // Send a prompt through the real composer; the loopback provider asks for
    // a tool call, the approval bar appears, and approving lets the run finish.
    await tester.enterText(find.byType(TextField).last, 'run echo');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_forward));
    await tester.pump();
    for (var i = 0; i < 60 && state.pendingApproval == null; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(state.pendingApproval, isNotNull);
    expect(find.text('Approve'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pump();
    for (var i = 0; i < 100 && state.streaming; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 200));
    expect(state.streaming, isFalse);
    final assistantTexts = state.current!.messages
        .where((m) => m.role == ChatRole.assistant)
        .map((m) => m.text)
        .join('\n');
    expect(assistantTexts, contains('Done from loopback.'));
    expect(find.textContaining('Done from loopback.'), findsWidgets);
    expect(state.jobs, isNotEmpty);
    state.dispose();
    try {
      workspace.deleteSync(recursive: true);
    } catch (_) {}
    try {
      data.deleteSync(recursive: true);
    } catch (_) {}
  });

  testWidgets('recovery banner appears for an interrupted run', (tester) async {
    final data = Directory.systemTemp.createTempSync('agy-it-recover-');
    final storage = Storage(directory: data, enforcePermissions: false);
    final store = RunStore(storage);
    final run = store.begin(
      conversationId: 'c1',
      workspace: data.path,
      modelLabel: 'Model',
      lastUserText: 'finish the task',
      messageIndex: 2,
    );
    store.noteToolStart(run, 'call_1', 'run_command', {
      'CommandLine': 'flutter test',
    });
    await store.save();
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    await state.init();
    state.settings
      ..workspacePath = data.path
      ..onboardingComplete = true
      ..telemetryConsent = 'denied'
      ..resumeInterruptedRuns = true;
    expect(state.interruptedRun, isNotNull);
    await tester.pumpWidget(
      MaterialApp(
        home: AppScope(
          notifier: state,
          child: HubShell(state: state),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('An agent run was interrupted'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);
    expect(find.text('Discard'), findsOneWidget);
    state.dispose();
    try {
      data.deleteSync(recursive: true);
    } catch (_) {}
  });
}

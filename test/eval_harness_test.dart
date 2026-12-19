import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// TST-07 agent evaluation harness: each JSON file in `test/eval_scenarios/`
/// describes a scripted provider trajectory, approval answers and expectations.
/// Scenarios replay against the real `AppState` agent loop with a fake client
/// and report pass/fail individually. Add a scenario by dropping in a JSON
/// file; no code change is needed.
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

LlmEvent _event(Map<String, dynamic> raw) {
  switch (raw['type']) {
    case 'text':
      return LlmText(raw['text']?.toString() ?? '');
    case 'thinking':
      return LlmThinking(raw['text']?.toString() ?? '');
    case 'tool':
      return LlmToolCall(
        raw['id']?.toString() ?? 'call',
        raw['name']?.toString() ?? '',
        (raw['args'] as Map? ?? const {}).cast<String, dynamic>(),
      );
    case 'usage':
      return LlmUsage(
        input: (raw['input'] as num?)?.toInt() ?? 0,
        output: (raw['output'] as num?)?.toInt() ?? 0,
        cached: (raw['cached'] as num?)?.toInt() ?? 0,
      );
    case 'error':
      return LlmFailure(raw['message']?.toString() ?? 'provider error');
    default:
      return LlmDone(raw['reason']?.toString() ?? 'stop');
  }
}

Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('condition not met');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Future<List<String>> runScenario(File file) async {
  final failures = <String>[];
  final scenario = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final name = scenario['name']?.toString() ?? file.uri.pathSegments.last;
  final turnsRaw = scenario['turns'] as List? ?? const [];
  final turns = [
    for (final turn in turnsRaw)
      [
        for (final event in (turn as List))
          _event((event as Map).cast<String, dynamic>()),
      ],
  ];
  final approvals = [
    for (final answer in (scenario['approvals'] as List? ?? const []))
      answer == true,
  ];
  final expect = (scenario['expect'] as Map? ?? const {})
      .cast<String, dynamic>();

  final dir = Directory.systemTemp.createTempSync('agy-eval-');
  final storage = Storage(directory: dir, enforcePermissions: false);
  final scripted = ScriptedClient(turns);
  final state = AppState(
    SettingsStore(storage),
    ConversationStore(storage),
    clientOverride: () => scripted,
  );
  try {
    await state.init();
    state.settings
      ..workspacePath = dir.path
      ..autoApproveTools = false
      ..requireApprovalForDangerous = true
      ..resumeInterruptedRuns = false
      ..selfCheckOnFinish = false
      ..browserEnabled = false;
    state.sandboxMode = SandboxMode.off;
    state.mode = scenario['mode']?.toString() ?? 'Agent';

    final running = state.send(scenario['prompt']?.toString() ?? 'go');
    var approvalIndex = 0;
    await _waitFor(() {
      if (state.pendingApproval != null) {
        final answer = approvalIndex < approvals.length
            ? approvals[approvalIndex]
            : false;
        approvalIndex++;
        state.resolveApproval(answer);
      }
      return !state.streaming;
    });
    await running;

    final messages = state.current?.messages ?? const <ChatMessage>[];
    final assistant = messages
        .where((m) => m.role == ChatRole.assistant && m.text.trim().isNotEmpty)
        .map((m) => m.text.trim())
        .toList();
    if (expect['lastAssistant'] != null &&
        (assistant.isEmpty || assistant.last != expect['lastAssistant'])) {
      failures.add(
        'lastAssistant: expected "${expect['lastAssistant']}", got '
        '"${assistant.isEmpty ? '' : assistant.last}"',
      );
    }
    if (expect['status'] != null && state.runStatus != expect['status']) {
      failures.add(
        'status: expected "${expect['status']}", got "${state.runStatus}"',
      );
    }
    if (expect['jobs'] != null && state.jobs.length != expect['jobs']) {
      failures.add(
        'jobs: expected ${expect['jobs']}, got ${state.jobs.length}',
      );
    }
    final toolCalls = messages.expand((m) => m.toolCalls).toList();
    if (expect['toolStatuses'] != null) {
      final expected = (expect['toolStatuses'] as List)
          .map((e) => '$e')
          .toList();
      final actual = toolCalls.map((c) => c.status.name).toList();
      if (actual.length != expected.length ||
          !List.generate(
            expected.length,
            (i) => expected[i] == actual[i],
          ).every((ok) => ok)) {
        failures.add('toolStatuses: expected $expected, got $actual');
      }
    }
    for (final needle in (expect['toolTextContains'] as List? ?? const [])) {
      final found = messages
          .where((m) => m.role == ChatRole.tool)
          .any((m) => m.text.contains('$needle'));
      if (!found) failures.add('no tool output contains "$needle"');
    }
    final auditSources = state.hub.permissions.trail
        .map((e) => e.source)
        .toSet();
    for (final source in (expect['auditSources'] as List? ?? const [])) {
      if (!auditSources.contains('$source')) {
        failures.add('audit trail missing source "$source"');
      }
    }
    final absent = expect['absentFile']?.toString() ?? '';
    if (absent.isNotEmpty && File('${dir.path}/$absent').existsSync()) {
      failures.add('file "$absent" should not exist');
    }
  } finally {
    state.dispose();
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  }
  if (failures.isEmpty) {
    // ignore: avoid_print
    print('PASS  $name');
    return const [];
  }
  // ignore: avoid_print
  print('FAIL  $name: ${failures.join('; ')}');
  return failures;
}

void main() {
  test('every eval scenario passes', () async {
    final files =
        Directory('test/eval_scenarios')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    expect(files, isNotEmpty);
    final failures = <String>[];
    for (final file in files) {
      failures.addAll(await runScenario(file));
    }
    expect(failures, isEmpty, reason: failures.join('\n'));
  });
}

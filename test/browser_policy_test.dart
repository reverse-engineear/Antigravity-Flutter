import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/browser_policy.dart';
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
  group('BrowserDomainPolicy', () {
    test('empty lists allow any http/https page but not script schemes', () {
      const policy = BrowserDomainPolicy.open;
      expect(policy.isOpen, isTrue);
      expect(policy.checkUrl('https://example.com/a').allowed, isTrue);
      expect(policy.checkUrl('http://localhost:8080').allowed, isTrue);
      expect(policy.checkUrl('about:blank').allowed, isTrue);
      expect(policy.checkUrl('javascript:alert(1)').allowed, isFalse);
      expect(policy.checkUrl('data:text/html,hi').allowed, isFalse);
      expect(policy.checkUrl('not a url').allowed, isFalse);
    });

    test('blocked wins over allowed and supports wildcards and ports', () {
      final policy = BrowserDomainPolicy.parse(
        allowed: '*.example.com\nhttps://api.test:8443',
        blocked: 'ads.example.com\ntracking.test',
      );
      expect(policy.checkUrl('https://docs.example.com/x').allowed, isTrue);
      expect(policy.checkUrl('https://ads.example.com/x').allowed, isFalse);
      final denied = policy.checkUrl('https://ads.example.com/x');
      expect(denied.reason, contains('Blocked by browser domain policy'));
      expect(policy.checkUrl('https://api.test:8443/v1').allowed, isTrue);
      expect(policy.checkUrl('https://api.test/v1').allowed, isFalse);
      expect(policy.checkUrl('https://tracking.test/x').allowed, isFalse);
      expect(policy.checkUrl('https://evil.test/x').allowed, isFalse);
      expect(
        policy.checkUrl('https://evil.test/x').reason,
        contains('not in the browser allowed domains'),
      );
    });

    test('an allow list alone restricts every other host', () {
      final policy = BrowserDomainPolicy.parse(
        allowed: 'docs.example.com',
        blocked: '',
      );
      expect(policy.checkUrl('https://docs.example.com/page').allowed, isTrue);
      expect(policy.checkUrl('https://example.com/page').allowed, isFalse);
    });
  });

  group('AppState browser policy', () {
    late Directory dir;
    late Storage storage;
    late AppState state;

    Future<void> setUpState(List<List<LlmEvent>> turns) async {
      dir = Directory.systemTemp.createTempSync('agy-browser-policy-');
      storage = Storage(directory: dir, enforcePermissions: false);
      final scripted = ScriptedClient(turns);
      state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
        clientOverride: () => scripted,
      );
      await state.init();
      state.settings
        ..workspacePath = dir.path
        ..autoApproveTools = true
        ..requireApprovalForDangerous = false
        ..resumeInterruptedRuns = false
        ..selfCheckOnFinish = false
        ..browserEnabled = true;
      state.sandboxMode = SandboxMode.off;
    }

    tearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('a blocked domain is refused before Chromium is launched', () async {
      await setUpState([
        [
          const LlmToolCall('b1', 'browser_open', {
            'url': 'https://ads.example.com/page',
          }),
          const LlmDone('tool_calls'),
        ],
        [const LlmText('Blocked.'), const LlmDone('stop')],
      ]);
      state.setBrowserBlockedDomains('ads.example.com');

      await state.send('open page');

      final toolMessage = state.current!.messages.firstWhere(
        (message) => message.role == ChatRole.tool,
      );
      expect(toolMessage.text, contains('Blocked by browser domain policy'));
      final call = state.current!.messages
          .expand((message) => message.toolCalls)
          .firstWhere((call) => call.id == 'b1');
      expect(call.status, ToolStatus.failed);
      expect(state.browserError, isNull);
    });

    test('a host outside the allow list is refused', () async {
      await setUpState([
        [
          const LlmToolCall('b1', 'browser_open', {
            'url': 'https://other.example.org/',
          }),
          const LlmDone('tool_calls'),
        ],
        [const LlmText('Not allowed.'), const LlmDone('stop')],
      ]);
      state.setBrowserAllowedDomains('docs.example.com');

      await state.send('open');

      final toolMessage = state.current!.messages.firstWhere(
        (message) => message.role == ChatRole.tool,
      );
      expect(toolMessage.text, contains('not in the browser allowed domains'));
    });

    test('policy fields survive a settings JSON round trip', () async {
      await setUpState([
        [const LlmText('ok'), const LlmDone('stop')],
      ]);
      state.setBrowserAllowedDomains('docs.example.com\n*.test');
      state.setBrowserBlockedDomains('ads.example.com');
      final copy = AppSettings.fromJson(state.settings.toJson());
      expect(copy.browserAllowedDomains, contains('docs.example.com'));
      expect(copy.browserBlockedDomains, 'ads.example.com');
    });
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/services/context.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

/// Serves one scripted SSE body per request, like the real Gemini endpoint.
class _ScriptedServer {
  final HttpServer _server;
  final List<String> _bodies = [];
  final List<String> requests = [];

  _ScriptedServer._(this._server) {
    _server.listen((request) async {
      requests.add(await utf8.decoder.bind(request).join());
      final body = _bodies.isEmpty
          ? 'data: {"candidates":[{"content":{"parts":[{"text":""}]}}]}\n\n'
          : _bodies.removeAt(0);
      request.response.headers.contentType =
          ContentType.parse('text/event-stream');
      request.response.write(body);
      await request.response.close();
    });
  }

  static Future<_ScriptedServer> start(List<String> bodies) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _ScriptedServer._(server).._bodies.addAll(bodies);
  }

  String get baseUrl => 'http://127.0.0.1:${_server.port}/v1beta';

  Future<void> close() => _server.close(force: true);
}

String _sse(String text) => 'data: ${jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': text},
            ],
          },
        },
      ],
    })}\n\n';

ChatMessage _message(ChatRole role, String text, {List<ToolCallRecord>? calls}) =>
    ChatMessage(id: uniqueId(), role: role, text: text, toolCalls: calls ?? []);

void main() {
  const model = ModelInfo(
    label: 'Test',
    modelId: 'gemini-3-flash',
    provider: 'gemini',
    group: 'Gemini',
    contextTokens: 8000,
    maxTokensUntilCompaction: 1000,
  );

  test('estimates size from text, thinking and tool output', () {
    final messages = [
      _message(ChatRole.user, 'x' * 400),
      ChatMessage(
        id: uniqueId(),
        role: ChatRole.assistant,
        text: 'x' * 400,
        thinking: 'x' * 400,
        toolCalls: [
          ToolCallRecord(
            id: 'call-1',
            name: 'run_command',
            args: {'CommandLine': 'ls'},
            output: 'x' * 800,
          ),
        ],
      ),
    ];
    // 400 + 400 + 400 + 800 chars = 2000 -> 500 tokens, plus the compact
    // summaries of the tool call.
    final estimate = estimateHistoryTokens(messages);
    expect(estimate, greaterThanOrEqualTo(500));
    expect(estimate, lessThan(600));
  });

  test('plans nothing below budget and keeps the anchor and tail', () {
    final small = [
      _message(ChatRole.user, 'task'),
      _message(ChatRole.assistant, 'ok'),
    ];
    expect(planCompaction(small, 1000).isEmpty, isTrue);
    expect(planCompaction(small, 0).isEmpty, isTrue);

    final big = <ChatMessage>[_message(ChatRole.user, 'the task')];
    for (var i = 0; i < 30; i++) {
      big.add(_message(ChatRole.assistant, 'x' * 400));
    }
    final plan = planCompaction(big, 500);
    expect(plan.isEmpty, isFalse);
    expect(plan.start, 1, reason: 'the task message is the anchor');
    expect(plan.start + plan.count, big.length - 6);
    expect(plan.retained, 6);

    // Too few messages to bother with.
    expect(
      planCompaction([
        _message(ChatRole.user, 'x' * 4000),
        _message(ChatRole.assistant, 'x' * 4000),
      ], 500).isEmpty,
      isTrue,
    );
  });

  test('applies a summary in place of the summarised range', () {
    final messages = <ChatMessage>[
      _message(ChatRole.user, 'task'),
      _message(ChatRole.assistant, 'a'),
      _message(ChatRole.assistant, 'b'),
      _message(ChatRole.assistant, 'c'),
    ];
    applyCompaction(
      messages,
      const CompactionPlan(start: 1, count: 2),
      summaryMessage('tried a and b'),
    );
    expect(messages.map((m) => m.text), [
      'task',
      '[Earlier context, compacted]\ntried a and b',
      'c',
    ]);
    expect(messages[1].role, ChatRole.assistant);
  });

  test('summarizeHistory sends a clipped transcript and returns the text',
      () async {
    final server = await _ScriptedServer.start([
      _sse('Summary: created lib/a.dart.\n'),
    ]);
    final client = GeminiClient(apiKey: 'k', endpoint: Uri.parse(server.baseUrl));
    final summary = await summarizeHistory(client, model, [
      _message(ChatRole.user, 'add a file'),
      ChatMessage(
        id: uniqueId(),
        role: ChatRole.assistant,
        text: 'writing',
        toolCalls: [
          ToolCallRecord(
            id: 'call-1',
            name: 'write_file',
            args: {'path': 'lib/a.dart'},
            status: ToolStatus.done,
            output: 'wrote ${'y' * 2000}',
          ),
        ],
      ),
    ]);
    expect(summary, isNotNull);
    expect(summary, startsWith('Summary: created lib/a.dart.'));
    expect(summary, contains('[Compacted facts]'));
    expect(summary, contains('lib/a.dart'));
    final sent = jsonDecode(server.requests.single) as Map<String, dynamic>;
    final contents = sent['contents'] as List;
    final transcript = (contents.last as Map)['parts'][0]['text'] as String;
    expect(transcript, contains('[tool write_file -> done]'));
    expect(transcript, contains('…'), reason: 'long output is clipped');
    final system = sent['systemInstruction'] as Map;
    expect(system['parts'][0]['text'], contains('400 words'));
    await server.close();
  });

  test('compactionDigest keeps unique paths and bounded recent commands', () {
    ChatMessage call(String name, Map<String, dynamic> args) => ChatMessage(
          id: uniqueId(),
          role: ChatRole.assistant,
          text: '${'narration ' * 50}${'noise' * 200}',
          toolCalls: [
            ToolCallRecord(
              id: uniqueId(),
              name: name,
              args: args,
              status: ToolStatus.done,
            ),
          ],
        );
    final slice = [
      _message(ChatRole.user, 'do the work'),
      call('write_file', {'path': 'lib/a.dart'}),
      call('write_file', {'path': 'lib/a.dart'}),
      call('edit_file', {'path': 'lib/b.dart'}),
      for (var i = 0; i < 10; i++)
        call('run_command', {'CommandLine': 'step ${i} --flag'}),
      call('read_file', {'path': 'lib/c.dart'}),
    ];
    final digest = compactionDigest(slice, maxCommands: 3);
    expect('lib/a.dart'.allMatches(digest), hasLength(1));
    expect(digest, contains('lib/b.dart'));
    expect(digest, isNot(contains('lib/c.dart')),
        reason: 'reads are not changes');
    expect(digest, contains('step 9 --flag'));
    expect(digest, isNot(contains('step 6 --flag')));
    expect(digest.length, lessThanOrEqualTo(1600));
  });

  test('compactionDigest is empty when nothing changed', () {
    expect(compactionDigest([_message(ChatRole.user, 'chat')]), isEmpty);
  });

  test('summarizeHistory clips chatter harder than tool output', () async {
    final server = await _ScriptedServer.start([_sse('ok')]);
    final client = GeminiClient(apiKey: 'k', endpoint: Uri.parse(server.baseUrl));
    await summarizeHistory(client, model, [
      ChatMessage(
        id: uniqueId(),
        role: ChatRole.assistant,
        text: 'chatter ' * 500,
        toolCalls: [
          ToolCallRecord(
            id: 'c1',
            name: 'run_command',
            args: {'CommandLine': 'make test'},
            status: ToolStatus.done,
            output: 'result ' * 500,
            exitCode: 2,
          ),
        ],
      ),
    ]);
    final sent = jsonDecode(server.requests.single) as Map<String, dynamic>;
    final transcript =
        ((sent['contents'] as List).last as Map)['parts'][0]['text'] as String;
    expect(transcript.indexOf('chatter'), greaterThanOrEqualTo(0));
    expect(transcript, contains('chatter chatter'));
    expect(transcript, contains('exit: 2'));
    // Assistant narration is cut at 600 chars; the tool output keeps 2000.
    expect('chatter'.allMatches(transcript).length, lessThan(150));
    expect('result'.allMatches(transcript).length, greaterThan(200));
    await server.close();
  });

  test('summarizeHistory returns null on provider failure', () async {
    final server = await _ScriptedServer.start([
      'data: {"error":{"message":"quota"}}\n\n',
    ]);
    final client = GeminiClient(apiKey: 'k', endpoint: Uri.parse(server.baseUrl));
    final summary = await summarizeHistory(client, model, [
      _message(ChatRole.user, 'hi'),
    ]);
    expect(summary, isNull);
    await server.close();
  });

  test('dropOldestUntilFit stops at the floor', () {
    final messages = <ChatMessage>[_message(ChatRole.user, 'task')];
    for (var i = 0; i < 10; i++) {
      messages.add(_message(ChatRole.assistant, 'x' * 800));
    }
    dropOldestUntilFit(messages, 100);
    expect(messages, hasLength(4));
    expect(messages.first.text, 'task');
    expect(estimateHistoryTokens(messages), greaterThan(100));
  });

  test('consecutive same-role turns are merged for Gemini', () async {
    expect(
      mergeRoleTurns([
        {
          'role': 'user',
          'parts': [
            {'text': 'a'},
          ],
        },
        {
          'role': 'user',
          'parts': [
            {'text': 'b'},
          ],
        },
        {
          'role': 'model',
          'parts': [
            {'text': 'c'},
          ],
        },
      ]).map((turn) => turn['role']),
      ['user', 'model'],
    );

    final server = await _ScriptedServer.start([_sse('ok')]);
    final client = GeminiClient(apiKey: 'k', endpoint: Uri.parse(server.baseUrl));
    await client
        .stream(
          model: model,
          history: [
            _message(ChatRole.user, 'the task'),
            summaryMessage('compact summary'),
            _message(ChatRole.assistant, 'looking at the file'),
            ChatMessage(
              id: uniqueId(),
              role: ChatRole.tool,
              text: 'file contents',
              toolName: 'read_file',
            ),
            _message(ChatRole.user, 'continue'),
          ],
          systemPrompt: '',
          tools: const [],
        )
        .toList();
    final sent = jsonDecode(server.requests.single) as Map<String, dynamic>;
    final contents = (sent['contents'] as List).cast<Map>();
    expect(contents.map((turn) => turn['role']), ['user', 'model', 'user']);
    final last = (contents.last['parts'] as List).cast<Map>();
    expect(last, hasLength(2), reason: 'tool result and next user turn merge');
    await server.close();
  });
}

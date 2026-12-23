import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/state/automation_hub.dart';
import 'package:flutter_test/flutter_test.dart';

/// A tiny scripted HTTP server: each request pops the next response body and
/// status code from a queue so a test can assert on exactly what was sent.
class MockServer {
  final HttpServer _server;
  final List<({String body, int status, String contentType})> _responses;
  final List<String> paths = [];
  final List<String> bodies = [];
  final List<String> headers = [];

  MockServer._(this._server, this._responses) {
    _server.listen((request) async {
      paths.add(request.uri.toString());
      bodies.add(await utf8.decoder.bind(request).join());
      headers.add(request.headers.toString());
      if (_responses.isEmpty) {
        request.response.statusCode = 500;
        await request.response.close();
        return;
      }
      final next = _responses.removeAt(0);
      request.response.headers.contentType = ContentType.parse(
        next.contentType,
      );
      request.response.statusCode = next.status;
      request.response.write(next.body);
      await request.response.close();
    });
  }

  static Future<MockServer> start(
    List<({String body, int status, String contentType})> responses,
  ) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return MockServer._(server, responses);
  }

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() => _server.close(force: true);
}

({String body, int status, String contentType}) sse(String body) =>
    (body: body, status: 200, contentType: 'text/event-stream');

({String body, int status, String contentType}) json(String body, int status) =>
    (body: body, status: status, contentType: 'application/json');

const model = ModelInfo(
  label: 'Test Gemini',
  modelId: 'gemini-test',
  provider: 'gemini',
  group: 'Gemini',
);

const openAiModel = ModelInfo(
  label: 'Test GPT',
  modelId: 'gpt-test',
  provider: 'openai',
  group: 'OpenAI-compatible',
);

List<ChatMessage> history() => [
  ChatMessage(id: 'u1', role: ChatRole.user, text: 'read a.txt'),
  ChatMessage(
    id: 'a1',
    role: ChatRole.assistant,
    text: 'Sure.',
    toolCalls: [
      ToolCallRecord(
        id: 't1',
        name: 'read_file',
        args: {'path': 'a.txt'},
        output: 'hello',
        status: ToolStatus.done,
      ),
    ],
  ),
  ChatMessage(
    id: 't2',
    role: ChatRole.tool,
    toolName: 'read_file',
    text: 'hello',
  ),
];

void main() {
  group('GeminiClient', () {
    test('parses text, thinking, tool calls and finish reason', () async {
      final server = await MockServer.start([
        sse(
          'data: {"candidates":[{"content":{"parts":[{"text":"Hel","thought":true}]}}]}\n\n'
          'data: {"candidates":[{"content":{"parts":[{"text":"lo"}]}}]}\n\n'
          'data: {"candidates":[{"content":{"parts":[{"text":" there"}]}}]}\n\n'
          'data: {"candidates":[{"content":{"parts":[{"functionCall":{"name":"read_file","args":{"path":"a.txt"}}}]},"finishReason":"STOP"}]}\n\n',
        ),
      ]);

      final client = GeminiClient(
        apiKey: 'k',
        endpoint: Uri.parse(server.baseUrl),
      );
      final events = await client
          .stream(
            model: model,
            history: history(),
            systemPrompt: 'be useful',
            tools: kToolSpecs,
          )
          .toList();

      final thinking = events
          .whereType<LlmThinking>()
          .map((e) => e.text)
          .join();
      final text = events.whereType<LlmText>().map((e) => e.text).join();
      final call = events.whereType<LlmToolCall>().single;
      final done = events.whereType<LlmDone>().single;

      expect(thinking, 'Hel');
      expect(text, 'lo there');
      expect(call.name, 'read_file');
      expect(call.args['path'], 'a.txt');
      expect(done.finishReason, 'STOP');

      // Request shape: SSE endpoint, api key header, tools + system prompt.
      expect(
        server.paths.single,
        contains('gemini-test:streamGenerateContent'),
      );
      final sent = jsonDecode(server.bodies.single) as Map<String, dynamic>;
      expect(sent['systemInstruction']['parts'][0]['text'], 'be useful');
      expect(
        (sent['tools'] as List).single['functionDeclarations'],
        hasLength(kToolSpecs.length),
      );
      final contents = sent['contents'] as List;
      expect(contents.first['role'], 'user');
      expect(contents[1]['role'], 'model');
      expect(
        contents[1]['parts'][0]['text'],
        contains('[tool call] read_file'),
      );
      expect(contents.last['role'], 'user');
      expect(
        contents.last['parts'][0]['text'],
        contains('Tool result (read_file)'),
      );
      expect(server.headers.single, contains('k'));

      await server.close();
    });

    test('user image attachments become inlineData parts', () async {
      final dir = await Directory.systemTemp.createTemp('llm_img');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/shot.png');
      await file.writeAsBytes([1, 2, 3, 4]);
      final server = await MockServer.start([
        sse(
          'data: {"candidates":[{"content":{"parts":[{"text":"ok"}]},"finishReason":"STOP"}]}\n\n',
        ),
      ]);
      final client = GeminiClient(
        apiKey: 'k',
        endpoint: Uri.parse(server.baseUrl),
      );
      await client
          .stream(
            model: model,
            history: [
              ChatMessage(
                id: 'u',
                role: ChatRole.user,
                text: 'look at this',
                attachments: [
                  Attachment(
                    path: file.path,
                    name: 'shot.png',
                    mime: 'image/png',
                  ),
                ],
              ),
            ],
            systemPrompt: '',
            tools: const [],
          )
          .toList();

      final sent = jsonDecode(server.bodies.single) as Map<String, dynamic>;
      final parts = (sent['contents'] as List).first['parts'] as List;
      expect(parts.first['inlineData']['mimeType'], 'image/png');
      expect(parts.first['inlineData']['data'], base64Encode([1, 2, 3, 4]));
      expect(parts.last['text'], 'look at this');
      await server.close();
    });

    test('surfaces provider errors', () async {
      final server = await MockServer.start([
        json('{"error":{"message":"API key not valid"}}', 400),
      ]);
      final client = GeminiClient(
        apiKey: 'bad',
        endpoint: Uri.parse(server.baseUrl),
      );
      final events = await client
          .stream(
            model: model,
            history: history(),
            systemPrompt: '',
            tools: const [],
          )
          .toList();
      expect(events.single, isA<LlmFailure>());
      expect(
        (events.single as LlmFailure).message,
        contains('API key not valid'),
      );
      await server.close();
    });

    test('fails fast without a key', () async {
      final client = GeminiClient(apiKey: '');
      final events = await client
          .stream(
            model: model,
            history: history(),
            systemPrompt: '',
            tools: const [],
          )
          .toList();
      expect(
        (events.single as LlmFailure).message,
        contains('No Gemini API key'),
      );
    });

    test('lists models, keeping generateContent entries', () async {
      final server = await MockServer.start([
        json(
          '{"models":['
          '{"name":"models/gemini-test","displayName":"Test","inputTokenLimit":1000,'
          '"supportedGenerationMethods":["generateContent"]},'
          '{"name":"models/embed","displayName":"Embed","supportedGenerationMethods":["embedContent"]}'
          ']}',
          200,
        ),
      ]);
      final client = GeminiClient(
        apiKey: 'k',
        endpoint: Uri.parse(server.baseUrl),
      );
      final models = await client.listModels(model);
      expect(models.single.modelId, 'gemini-test');
      expect(models.single.contextTokens, 1000);
      await server.close();
    });
  });

  group('OpenAiClient', () {
    test('assembles streamed tool calls split across deltas', () async {
      final server = await MockServer.start([
        sse(
          'data: {"choices":[{"delta":{"content":"I will "}}]}\n\n'
          'data: {"choices":[{"delta":{"content":"read it."}}]}\n\n'
          'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","function":{"name":"read_file","arguments":"{\\"path\\":"}}]}}]}\n\n'
          'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\\"a.txt\\"}"}}]},"finish_reason":"tool_calls"}]}\n\n'
          'data: [DONE]\n\n',
        ),
      ]);

      final client = OpenAiClient(apiKey: 'k', baseUrl: server.baseUrl);
      final events = await client
          .stream(
            model: openAiModel,
            history: history(),
            systemPrompt: 'be useful',
            tools: kToolSpecs,
          )
          .toList();

      expect(
        events.whereType<LlmText>().map((e) => e.text).join(),
        'I will read it.',
      );
      final call = events.whereType<LlmToolCall>().single;
      expect(call.id, 'call_1');
      expect(call.name, 'read_file');
      expect(call.args['path'], 'a.txt');
      expect(events.whereType<LlmDone>().single.finishReason, 'tool_calls');

      expect(server.paths.single, endsWith('/chat/completions'));
      final sent = jsonDecode(server.bodies.single) as Map<String, dynamic>;
      expect(sent['model'], 'gpt-test');
      expect(sent['stream'], isTrue);
      final messages = sent['messages'] as List;
      expect(messages.first['role'], 'system');
      expect(messages[1]['role'], 'user');
      expect(messages[2]['role'], 'assistant');
      expect(messages[2]['content'], 'Sure.');
      final calls = messages[2]['tool_calls'] as List;
      expect(calls.single['id'], 't1');
      expect(calls.single['type'], 'function');
      expect(calls.single['function']['name'], 'read_file');
      expect(jsonDecode(calls.single['function']['arguments'] as String), {
        'path': 'a.txt',
      });
      expect(messages.last['role'], 'tool');
      expect(messages.last['tool_call_id'], 't1');
      expect(messages.last['content'], 'hello');

      await server.close();
    });

    test('user image attachments become image_url parts', () async {
      final dir = await Directory.systemTemp.createTemp('oai_img');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/shot.png');
      await file.writeAsBytes([9, 8, 7]);
      final server = await MockServer.start([
        sse(
          'data: {"choices":[{"delta":{"content":"ok"},"finish_reason":"stop"}]}\n\n'
          'data: [DONE]\n\n',
        ),
      ]);
      final client = OpenAiClient(apiKey: '', baseUrl: server.baseUrl);
      await client
          .stream(
            model: openAiModel,
            history: [
              ChatMessage(
                id: 'u',
                role: ChatRole.user,
                text: 'look at this',
                attachments: [
                  Attachment(
                    path: file.path,
                    name: 'shot.png',
                    mime: 'image/png',
                  ),
                ],
              ),
            ],
            systemPrompt: '',
            tools: const [],
          )
          .toList();

      final sent = jsonDecode(server.bodies.single) as Map<String, dynamic>;
      final messages = sent['messages'] as List;
      final user = messages.lastWhere((m) => m['role'] == 'user');
      final content = user['content'] as List;
      expect(content.first['type'], 'text');
      expect(content.last['type'], 'image_url');
      expect(
        content.last['image_url']['url'],
        startsWith('data:image/png;base64,'),
      );
      await server.close();
    });

    test('reports HTTP errors with the body', () async {
      final server = await MockServer.start([
        json('{"error":{"message":"model not found"}}', 404),
      ]);
      final client = OpenAiClient(apiKey: '', baseUrl: server.baseUrl);
      final events = await client
          .stream(
            model: openAiModel,
            history: history(),
            systemPrompt: '',
            tools: const [],
          )
          .toList();
      expect((events.single as LlmFailure).message, contains('404'));
      expect(
        (events.single as LlmFailure).message,
        contains('model not found'),
      );
      await server.close();
    });

    test('network failures become LlmFailure instead of throwing', () async {
      final client = OpenAiClient(apiKey: '', baseUrl: 'http://127.0.0.1:1/v1');
      final events = await client
          .stream(
            model: openAiModel,
            history: history(),
            systemPrompt: '',
            tools: const [],
          )
          .toList();
      expect(events.single, isA<LlmFailure>());
    });
  });

  group('usage reporting', () {
    test('gemini emits one LlmUsage from the final chunk', () async {
      final server = await MockServer.start([
        sse(
          'data: {"candidates":[{"content":{"parts":[{"text":"hi"}]}}]}\n\n'
          'data: {"candidates":[{"content":{"parts":[{"text":"!"}]}}],'
          '"usageMetadata":{"promptTokenCount":12,"candidatesTokenCount":7,'
          '"cachedContentTokenCount":3}}\n\n',
        ),
      ]);
      final client = GeminiClient(
        apiKey: 'k',
        endpoint: Uri.parse(server.baseUrl),
      );
      final events = await client
          .stream(
            model: model,
            history: history(),
            systemPrompt: '',
            tools: const [],
          )
          .toList();
      final usage = events.whereType<LlmUsage>().single;
      expect(usage.input, 12);
      expect(usage.output, 7);
      expect(usage.cached, 3);
      expect(events.last, isA<LlmDone>());
      await server.close();
    });

    test('openai emits usage and asks for stream_options', () async {
      final server = await MockServer.start([
        sse(
          'data: {"choices":[{"delta":{"content":"ok"}}]}\n\n'
          'data: {"choices":[],"usage":{"prompt_tokens":20,'
          '"completion_tokens":5,"prompt_tokens_details":{"cached_tokens":8}}}\n\n'
          'data: [DONE]\n\n',
        ),
      ]);
      final client = OpenAiClient(apiKey: 'k', baseUrl: server.baseUrl);
      final events = await client
          .stream(
            model: openAiModel,
            history: history(),
            systemPrompt: '',
            tools: const [],
          )
          .toList();
      final usage = events.whereType<LlmUsage>().single;
      expect(usage.input, 20);
      expect(usage.output, 5);
      expect(usage.cached, 8);
      final sent = jsonDecode(server.bodies.single) as Map<String, dynamic>;
      expect(sent['stream_options'], {'include_usage': true});
      expect(sent['max_tokens'], 8192);
      await server.close();
    });

    test('hub records per-model usage and resets it', () {
      final hub = AutomationHub();
      var changes = 0;
      hub.onChanged = () => changes++;
      final before = hub.usage.total;

      hub.recordUsage('gemini-3-pro', input: 1000, output: 500, cached: 200);
      hub.recordUsage('gemini-3-pro', input: 500, output: 100);
      hub.recordUsage('gpt-5', input: 200, output: 50);

      expect(changes, 3);
      expect(hub.usage.input, before + 1700);
      final gemini = hub.usageByModel['gemini-3-pro']!;
      expect(gemini.calls, 2);
      expect(gemini.input, 1500);
      expect(gemini.cost('gemini-3-pro'), greaterThan(0));

      hub.recordUsage('gemini-3-pro', input: 0, output: 0, cached: 0);
      expect(hub.usage.calls, 3);
      expect(changes, 3);

      hub.resetUsage();
      expect(hub.usage.total, 0);
      expect(hub.usageByModel, isEmpty);
      expect(changes, 4);
    });
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/subagent.dart';
import 'package:antigravity_flutter/core/services/tools.dart';
import 'package:flutter_test/flutter_test.dart';

class ScriptedServer {
  final HttpServer _server;
  final List<String> responses;
  final List<String> requestBodies = [];

  ScriptedServer._(this._server, this.responses) {
    _server.listen((request) async {
      requestBodies.add(await utf8.decoder.bind(request).join());
      final body = responses.isEmpty
          ? 'data: {"candidates":[{"content":{"parts":[{"text":"out of script"}]}}]}\n\n'
          : responses.removeAt(0);
      request.response.headers.contentType =
          ContentType.parse('text/event-stream');
      request.response.write(body);
      await request.response.close();
    });
  }

  static Future<ScriptedServer> start(List<String> responses) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return ScriptedServer._(server, responses);
  }

  String get baseUrl => 'http://127.0.0.1:${_server.port}';

  Future<void> close() => _server.close(force: true);
}

const model = ModelInfo(
  label: 'Test Gemini',
  modelId: 'gemini-test',
  provider: 'gemini',
  group: 'Gemini',
  maxTokensUntilCompaction: 128000,
);

String text(String value) =>
    'data: {"candidates":[{"content":{"parts":[{"text":"$value"}]},'
    '"finishReason":"STOP"}]}\n\n';

String toolCall(String name, Map<String, dynamic> args) =>
    'data: {"candidates":[{"content":{"parts":[{"functionCall":'
    '{"name":"$name","args":${jsonEncode(args)}}}]},'
    '"finishReason":"STOP"}]}\n\n';

class NeverClient implements LlmClient {
  int streams = 0;

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    streams++;
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => [];
}

void main() {
  test('subagent runs its own tool loop and reports the result', () async {
    final server = await ScriptedServer.start([
      toolCall('read_file', {'path': 'notes.txt'}),
      text('The note says hello.'),
    ]);
    final dir = await Directory.systemTemp.createTemp('subagent_test');
    await File('${dir.path}/notes.txt').writeAsString('hello from a file');
    addTearDown(() async {
      await server.close();
      await dir.delete(recursive: true);
    });

    final runner = SubagentRunner(
      settings: AppSettings(geminiApiKey: 'test-key'),
      model: model,
      workspace: dir.path,
      toolSpecs: kToolSpecs,
      execute: (name, args) => ToolRunner(dir.path).run(name, args),
      clientFactory: (m) => GeminiClient(
        apiKey: 'test-key',
        endpoint: Uri.parse(server.baseUrl),
      ),
    );

    final run = await runner.run(
      const SubagentTask(
        title: 'Read notes',
        prompt: 'Read notes.txt and report its contents.',
      ),
    );

    expect(run.status, SubagentStatus.done);
    expect(run.output, contains('hello'));
    expect(run.steps, 2);
    expect(run.error, isNull);

    final toolMessages =
        run.transcript.where((m) => m.role == ChatRole.tool).toList();
    expect(toolMessages, hasLength(1));
    expect(toolMessages.single.text, contains('hello from a file'));

    final call = run.transcript
        .expand((m) => m.toolCalls)
        .firstWhere((c) => c.name == 'read_file');
    expect(call.status, ToolStatus.done);

    // The second request replays the tool result into the child's history.
    expect(server.requestBodies, hasLength(2));
    final second = jsonDecode(server.requestBodies[1]) as Map<String, dynamic>;
    final contents = second['contents'] as List;
    expect(
      contents.last['parts'][0]['text'],
      contains('Tool result (read_file)'),
    );
    expect(contents.last['parts'][0]['text'], contains('hello from a file'));
  });

  test('cancellation stops the loop before any model call', () async {
    final client = NeverClient();
    final runner = SubagentRunner(
      settings: AppSettings(geminiApiKey: 'test-key'),
      model: model,
      workspace: Directory.systemTemp.path,
      toolSpecs: kToolSpecs,
      execute: (name, args) async => ToolResult('not used'),
      isCancelled: () => true,
      clientFactory: (m) => client,
    );

    final run = await runner.run(const SubagentTask(prompt: 'do something'));
    expect(run.status, SubagentStatus.cancelled);
    expect(client.streams, 0);
  });

  test('runAll runs independent tasks in parallel', () async {
    final server = await ScriptedServer.start([
      text('alpha done'),
      text('beta done'),
    ]);
    addTearDown(server.close);
    final runner = SubagentRunner(
      settings: AppSettings(geminiApiKey: 'test-key'),
      model: model,
      workspace: Directory.systemTemp.path,
      toolSpecs: kToolSpecs,
      execute: (name, args) =>
          ToolRunner(Directory.systemTemp.path).run(name, args),
      clientFactory: (m) => GeminiClient(
        apiKey: 'test-key',
        endpoint: Uri.parse(server.baseUrl),
      ),
    );

    final runs = await runner.runAll([
      const SubagentTask(title: 'Alpha', prompt: 'alpha task'),
      const SubagentTask(title: 'Beta', prompt: 'beta task'),
    ]);

    expect(runs, hasLength(2));
    expect(runs.map((r) => r.status), everyElement(SubagentStatus.done));
    expect(runs.map((r) => r.output), containsAll(['alpha done', 'beta done']));
    expect(server.requestBodies, hasLength(2));
  });

  test('browser subagents get the browser prompt and tool list', () {
    final runner = SubagentRunner(
      settings: AppSettings(geminiApiKey: 'k'),
      model: model,
      workspace: '/w',
      rules: 'Always be precise.',
      toolSpecs: kBrowserToolSpecs,
      execute: (name, args) async => ToolResult('ok'),
    );
    final browser = SubagentRun(
      id: 'r1',
      title: 'Check docs',
      prompt: 'open example.com',
      kind: SubagentKind.browser,
      modelLabel: model.label,
    );
    final browserPrompt = runner.systemPrompt(browser);
    expect(browserPrompt, contains('browser subagent'));
    expect(browserPrompt, contains('browser_open'));
    expect(browserPrompt, contains('browser_screenshot'));
    expect(browserPrompt, contains('Always be precise.'));

    final general = SubagentRun(
      id: 'r2',
      title: 'Read notes',
      prompt: 'read notes',
      modelLabel: model.label,
    );
    expect(runner.systemPrompt(general), isNot(contains('browser subagent')));
  });

  test('a failed tool call is recorded and the child can recover', () async {
    final server = await ScriptedServer.start([
      toolCall('read_file', {'path': 'missing.txt'}),
      text('I could not read it.'),
    ]);
    final dir = await Directory.systemTemp.createTemp('subagent_fail');
    addTearDown(() async {
      await server.close();
      await dir.delete(recursive: true);
    });
    final runner = SubagentRunner(
      settings: AppSettings(geminiApiKey: 'test-key'),
      model: model,
      workspace: dir.path,
      toolSpecs: kToolSpecs,
      execute: (name, args) => ToolRunner(dir.path).run(name, args),
      clientFactory: (m) => GeminiClient(
        apiKey: 'test-key',
        endpoint: Uri.parse(server.baseUrl),
      ),
    );

    final run = await runner.run(
      const SubagentTask(prompt: 'Read missing.txt if it exists.'),
    );

    expect(run.status, SubagentStatus.done);
    expect(run.output, contains('could not'));
    final call = run.transcript.expand((m) => m.toolCalls).single;
    expect(call.status, ToolStatus.failed);
    expect(call.output, contains('File not found'));
  });

  test('parallel writers are warned when they touch the same file', () async {
    final dir = await Directory.systemTemp.createTemp('subagent_conflict');
    final server = await ScriptedServer.start([
      toolCall('write_file', {'path': 'shared.txt', 'content': 'writer a\n'}),
      text('wrote a'),
      toolCall('write_file', {'path': 'shared.txt', 'content': 'writer b\n'}),
      text('wrote b'),
    ]);
    addTearDown(() async {
      await server.close();
      await dir.delete(recursive: true);
    });

    final registry = <String, String>{};
    SubagentRunner runnerFor() => SubagentRunner(
          settings: AppSettings(geminiApiKey: 'k'),
          model: model,
          workspace: dir.path,
          toolSpecs: kToolSpecs,
          writeRegistry: registry,
          execute: (name, args) => ToolRunner(dir.path).run(name, args),
          clientFactory: (m) => GeminiClient(
            apiKey: 'k',
            endpoint: Uri.parse(server.baseUrl),
          ),
        );

    final first = await runnerFor().run(
      const SubagentTask(title: 'Writer A', prompt: 'write shared.txt'),
    );
    final second = await runnerFor().run(
      const SubagentTask(title: 'Writer B', prompt: 'write shared.txt'),
    );

    expect(first.output, contains('wrote a'));
    expect(second.output, contains('wrote b'));
    final call = second.transcript.expand((m) => m.toolCalls).first;
    expect(call.output, contains('[conflict]'));
    expect(call.output, contains('Writer A'));
  });

  test('a provider failure keeps its message in the transcript', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await utf8.decoder.bind(request).join();
      request.response.statusCode = 500;
      request.response.write('{"error":{"message":"provider exploded"}}');
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));

    final runner = SubagentRunner(
      settings: AppSettings(geminiApiKey: 'test-key'),
      model: model,
      workspace: Directory.systemTemp.path,
      toolSpecs: kToolSpecs,
      execute: (name, args) async => ToolResult('not used'),
      clientFactory: (m) => GeminiClient(
        apiKey: 'test-key',
        endpoint: Uri.parse('http://127.0.0.1:${server.port}'),
      ),
    );

    final run = await runner.run(SubagentTask(prompt: 'do something'));
    expect(run.status, SubagentStatus.failed);
    expect(run.error, contains('provider exploded'));
    expect(run.output, contains('provider exploded'));

    final assistant = run.transcript.last;
    expect(assistant.role, ChatRole.assistant);
    expect(assistant.isError, isTrue);
    expect(
      assistant.text,
      contains('provider exploded'),
      reason: 'the failure text must survive the end of the stream',
    );
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/models.dart';
import './attachments.dart';

sealed class LlmEvent {
  const LlmEvent();
}

class LlmText extends LlmEvent {
  final String text;
  const LlmText(this.text);
}

class LlmThinking extends LlmEvent {
  final String text;
  const LlmThinking(this.text);
}

class LlmToolCall extends LlmEvent {
  final String id;
  final String name;
  final Map<String, dynamic> args;
  const LlmToolCall(this.id, this.name, this.args);
}

class LlmDone extends LlmEvent {
  final String? finishReason;
  const LlmDone([this.finishReason]);
}

/// Token counts reported by the provider at the end of a stream.
class LlmUsage extends LlmEvent {
  final int input;
  final int output;
  final int cached;

  const LlmUsage({this.input = 0, this.output = 0, this.cached = 0});
}

class LlmFailure extends LlmEvent {
  final String message;
  const LlmFailure(this.message);
}

abstract class LlmClient {
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  });

  Future<List<ModelInfo>> listModels(ModelInfo model);
}

class LlmService {
  final AppSettings settings;
  LlmService(this.settings);

  /// The credential a model uses: its own entry wins over the provider-wide
  /// key, so two endpoints can hold different subscriptions.
  String keyFor(ModelInfo model) {
    final own = settings.modelApiKeys[model.label]?.trim() ?? '';
    if (own.isNotEmpty) return own;
    return model.provider == 'gemini'
        ? settings.geminiApiKey
        : settings.openaiApiKey;
  }

  LlmClient clientFor(ModelInfo model) {
    switch (model.provider) {
      case 'openai':
        return OpenAiClient(
          apiKey: keyFor(model),
          baseUrl: model.baseUrl ?? settings.openaiBaseUrl,
          workspace: settings.workspacePath,
        );
      case 'gemini':
      default:
        return GeminiClient(
          apiKey: keyFor(model),
          workspace: settings.workspacePath,
        );
    }
  }
}

// ---------------------------------------------------------------------------
// Shared helpers
// ---------------------------------------------------------------------------

/// Flattens tool calls into text so replayed history works across providers
/// without provider-specific call/result pairing requirements.
String flattenToolCalls(ChatMessage message) {
  if (message.toolCalls.isEmpty) return message.text;
  final buffer = StringBuffer(message.text);
  for (final call in message.toolCalls) {
    buffer.writeln();
    buffer.writeln('[tool call] ${call.name} ${jsonEncode(call.args)}');
    if (call.output != null) {
      buffer.writeln('[tool result] ${call.output}');
    }
  }
  return buffer.toString();
}

/// Gemini rejects two turns with the same role in a row, which a compacted
/// history (anchor, summary, live turns) or a tool result next to a user
/// message can easily produce. Adjacent same-role entries are folded into one
/// turn by appending their parts.
List<Map<String, dynamic>> mergeRoleTurns(List<Map<String, dynamic>> turns) {
  final merged = <Map<String, dynamic>>[];
  for (final turn in turns) {
    final parts = (turn['parts'] as List? ?? const [])
        .map((part) => Map<String, dynamic>.from(part as Map))
        .toList();
    if (merged.isNotEmpty && merged.last['role'] == turn['role']) {
      (merged.last['parts'] as List).addAll(parts);
      continue;
    }
    merged.add({...turn, 'parts': parts});
  }
  return merged;
}

Iterable<ChatMessage> _dialogue(List<ChatMessage> history) => history.where(
  (m) =>
      !m.isError &&
      (m.role == ChatRole.tool ||
          m.text.trim().isNotEmpty ||
          m.toolCalls.isNotEmpty),
);

// ---------------------------------------------------------------------------
// Gemini
// ---------------------------------------------------------------------------

class GeminiClient implements LlmClient {
  static const defaultEndpoint = 'https://generativelanguage.googleapis.com';
  final String apiKey;

  /// Overridable so a local gateway or a test server can stand in for the
  /// public endpoint (the real Antigravity binary does the same thing with
  /// `AGY_LLM_GATEWAY_URL`).
  final Uri endpoint;
  final http.Client _client;
  final String workspace;

  GeminiClient({
    required this.apiKey,
    Uri? endpoint,
    http.Client? client,
    this.workspace = '',
  }) : endpoint = endpoint ?? Uri.parse(defaultEndpoint),
       _client = client ?? http.Client();

  Uri _url(String path, [Map<String, String>? query]) => endpoint.replace(
    path: '${endpoint.path}/$path'.replaceAll('//', '/'),
    queryParameters: query,
  );

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    if (apiKey.isEmpty) {
      yield const LlmFailure(
        'No Gemini API key configured. Open Settings and add one, or add a custom model that points at a reachable provider.',
      );
      return;
    }

    final contents = <Map<String, dynamic>>[];
    for (final message in _dialogue(history)) {
      switch (message.role) {
        case ChatRole.user:
          contents.add({'role': 'user', 'parts': await _userParts(message)});
          break;
        case ChatRole.assistant:
          final flat = flattenToolCalls(message).trim();
          if (flat.isEmpty) break;
          contents.add({
            'role': 'model',
            'parts': [
              {'text': flat},
            ],
          });
          break;
        case ChatRole.tool:
          contents.add({
            'role': 'user',
            'parts': [
              {'text': 'Tool result (${message.toolName}): ${message.text}'},
            ],
          });
          break;
      }
    }

    final mergedContents = mergeRoleTurns(contents);

    final body = <String, dynamic>{
      'systemInstruction': {
        'parts': [
          {'text': systemPrompt},
        ],
      },
      'contents': mergedContents,
      if (tools.isNotEmpty)
        'tools': [
          {'functionDeclarations': tools.map((t) => t.toGemini()).toList()},
        ],
      'generationConfig': {'temperature': 0.7, 'maxOutputTokens': 32768},
    };

    final uri = _url(
      'v1beta/models/${Uri.encodeComponent(model.modelId)}:streamGenerateContent',
      {'alt': 'sse'},
    );

    http.StreamedResponse response;
    try {
      response = await _client.send(
        http.Request('POST', uri)
          ..headers.addAll({
            'content-type': 'application/json',
            'x-goog-api-key': apiKey,
          })
          ..body = jsonEncode(body),
      );
    } catch (e) {
      yield LlmFailure('Network error contacting Gemini: $e');
      return;
    }

    if (response.statusCode != 200) {
      final text = await response.stream.bytesToString();
      yield LlmFailure(_errorFrom(text, response.statusCode));
      return;
    }

    final toolCalls = <String>[];
    String? finishReason;
    LlmUsage? reportedUsage;

    await for (final line
        in response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (!trimmed.startsWith('data:')) {
        // Some gateways answer a streaming request with one plain JSON
        // document instead of SSE — normally an error envelope. Surface it
        // instead of treating the turn as an empty model reply.
        try {
          final doc = jsonDecode(trimmed);
          if (doc is Map && doc['error'] != null) {
            final error = doc['error'];
            final message = error is Map ? (error['message'] ?? error) : error;
            yield LlmFailure('Provider stream error: $message');
            return;
          }
        } catch (_) {}
        continue;
      }
      final payload = trimmed.substring(5).trim();
      if (payload.isEmpty || payload == '[DONE]') continue;
      Map<String, dynamic> chunk;
      try {
        chunk = jsonDecode(payload) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }
      final usageMetadata = chunk['usageMetadata'];
      if (usageMetadata is Map) {
        reportedUsage = LlmUsage(
          input: (usageMetadata['promptTokenCount'] as num?)?.toInt() ?? 0,
          output: (usageMetadata['candidatesTokenCount'] as num?)?.toInt() ?? 0,
          cached:
              (usageMetadata['cachedContentTokenCount'] as num?)?.toInt() ?? 0,
        );
      }
      final candidates = chunk['candidates'] as List?;
      if (candidates == null || candidates.isEmpty) continue;
      final candidate = candidates.first as Map<String, dynamic>;
      if (candidate['finishReason'] != null) {
        finishReason = candidate['finishReason'] as String;
      }
      final parts =
          (candidate['content'] as Map?)?['parts'] as List? ?? const [];
      for (final raw in parts) {
        final part = (raw as Map).cast<String, dynamic>();
        final text = part['text'] as String?;
        if (text != null && text.isNotEmpty) {
          if (part['thought'] == true) {
            yield LlmThinking(text);
          } else {
            yield LlmText(text);
          }
        }
        final functionCall = part['functionCall'] as Map?;
        if (functionCall != null) {
          final name = functionCall['name'] as String? ?? '';
          final args =
              (functionCall['args'] as Map?)?.cast<String, dynamic>() ?? {};
          final id =
              'gem_${DateTime.now().microsecondsSinceEpoch}_${toolCalls.length}';
          toolCalls.add(name);
          yield LlmToolCall(id, name, args);
        }
      }
    }

    if (reportedUsage != null) yield reportedUsage;
    yield LlmDone(finishReason ?? (toolCalls.isNotEmpty ? 'tool_calls' : null));
  }

  String _errorFrom(String body, int status) {
    try {
      final json = jsonDecode(body) as Map<String, dynamic>;
      final error = json['error'] as Map?;
      if (error != null) {
        return 'Gemini error $status: ${error['message'] ?? error}';
      }
    } catch (_) {}
    return 'Gemini error $status: ${body.length > 500 ? body.substring(0, 500) : body}';
  }

  Future<List<Map<String, dynamic>>> _userParts(ChatMessage message) async {
    final parts = <Map<String, dynamic>>[];
    for (final attachment in message.attachments) {
      final bytes = await readAttachmentBytes(attachment);
      if (bytes == null || !attachment.mime.startsWith('image/')) continue;
      parts.add({
        'inlineData': {
          'mimeType': attachment.mime,
          'data': base64Encode(bytes),
        },
      });
    }
    parts.add({'text': message.text});
    return parts;
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async {
    if (apiKey.isEmpty) {
      throw StateError('No Gemini API key configured');
    }
    final uri = _url('v1beta/models', {'pageSize': '200'});
    final response = await _client.get(
      uri,
      headers: {'x-goog-api-key': apiKey},
    );
    if (response.statusCode != 200) {
      throw StateError(_errorFrom(response.body, response.statusCode));
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final models = json['models'] as List? ?? const [];
    final result = <ModelInfo>[];
    for (final raw in models) {
      final map = (raw as Map).cast<String, dynamic>();
      final methods = (map['supportedGenerationMethods'] as List?) ?? const [];
      if (!methods.contains('generateContent')) continue;
      final name = (map['name'] as String? ?? '').replaceFirst('models/', '');
      if (name.isEmpty) continue;
      final input = (map['inputTokenLimit'] as num?)?.toInt() ?? 128000;
      result.add(
        ModelInfo(
          label: map['displayName'] as String? ?? name,
          modelId: name,
          provider: 'gemini',
          group: 'Gemini',
          contextTokens: input,
          maxTokensUntilCompaction: (input * 0.75).round(),
        ),
      );
    }
    result.sort((a, b) => a.label.compareTo(b.label));
    return result;
  }
}

// ---------------------------------------------------------------------------
// OpenAI-compatible
// ---------------------------------------------------------------------------

class OpenAiClient implements LlmClient {
  final String apiKey;
  final String baseUrl;
  final http.Client _client;
  final String workspace;

  OpenAiClient({
    required this.apiKey,
    required this.baseUrl,
    http.Client? client,
    this.workspace = '',
  }) : _client = client ?? http.Client();

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': systemPrompt},
    ];
    final dialogue = _dialogue(history).toList();
    final hasToolTurns = dialogue.any(
      (m) => m.role == ChatRole.tool || m.toolCalls.isNotEmpty,
    );
    // OpenAI-compatible APIs support the native tool protocol. Sending tool
    // calls as flattened transcript text makes models echo "[tool call] ..."
    // as plain text on the next round instead of calling tools again.
    final nativeTools = tools.isNotEmpty || hasToolTurns;
    final pendingToolIds = <String>[];
    String? lastToolId;
    for (final m in dialogue) {
      if (m.role == ChatRole.user) {
        if (m.attachments.isNotEmpty) {
          final content = <Map<String, dynamic>>[
            {'type': 'text', 'text': m.text},
          ];
          for (final attachment in m.attachments) {
            final bytes = await readAttachmentBytes(attachment);
            if (bytes == null || !attachment.mime.startsWith('image/')) {
              continue;
            }
            content.add({
              'type': 'image_url',
              'image_url': {
                'url': 'data:${attachment.mime};base64,${base64Encode(bytes)}',
              },
            });
          }
          messages.add({'role': 'user', 'content': content});
        } else {
          messages.add({'role': 'user', 'content': m.text});
        }
      } else if (m.role == ChatRole.assistant) {
        if (!nativeTools || m.toolCalls.isEmpty) {
          messages.add({
            'role': 'assistant',
            'content': nativeTools ? m.text : flattenToolCalls(m),
          });
          continue;
        }
        final calls = <Map<String, dynamic>>[];
        for (final call in m.toolCalls) {
          calls.add({
            'id': call.id,
            'type': 'function',
            'function': {'name': call.name, 'arguments': jsonEncode(call.args)},
          });
        }
        pendingToolIds
          ..clear()
          ..addAll(m.toolCalls.map((call) => call.id));
        lastToolId = m.toolCalls.last.id;
        messages.add({
          'role': 'assistant',
          if (m.text.trim().isNotEmpty) 'content': m.text,
          'tool_calls': calls,
        });
      } else if (m.role == ChatRole.tool) {
        if (!nativeTools) {
          messages.add({
            'role': 'user',
            'content': 'Tool result (${m.toolName}): ${m.text}',
          });
          continue;
        }
        var callId = m.toolCallId;
        if ((callId == null || callId.isEmpty) && pendingToolIds.isNotEmpty) {
          callId = pendingToolIds.removeAt(0);
        } else if (pendingToolIds.contains(callId)) {
          pendingToolIds.remove(callId);
        }
        messages.add({
          'role': 'tool',
          'tool_call_id': callId ?? lastToolId ?? 'call_unknown',
          'content': m.text.trim().isEmpty ? '(no output)' : m.text,
        });
      }
    }

    final body = <String, dynamic>{
      'model': model.modelId,
      'messages': messages,
      'stream': true,
      'stream_options': {'include_usage': true},
      // Without an explicit cap, OpenAI-compatible gateways fall back to a
      // small default (often 2048) and silently truncate a multi-file JSON
      // reply, which then looks like a malformed generation. Ask for a full
      // response and let the provider clamp it to the model's own limit.
      'max_tokens': 8192,
      if (tools.isNotEmpty) 'tools': tools.map((t) => t.toOpenAi()).toList(),
    };

    final uri = Uri.parse(
      '${baseUrl.replaceAll(RegExp(r'/+$'), '')}/chat/completions',
    );
    http.StreamedResponse response;
    try {
      response = await _client.send(
        http.Request('POST', uri)
          ..headers.addAll({
            'content-type': 'application/json',
            if (apiKey.isNotEmpty) 'authorization': 'Bearer $apiKey',
          })
          ..body = jsonEncode(body),
      );
    } catch (e) {
      yield LlmFailure('Network error contacting $baseUrl: $e');
      return;
    }

    if (response.statusCode != 200) {
      final text = await response.stream.bytesToString();
      yield LlmFailure(
        'Provider error ${response.statusCode}: '
        '${text.length > 600 ? text.substring(0, 600) : text}',
      );
      return;
    }

    // index -> partial call
    final partialCalls = <int, Map<String, dynamic>>{};
    String? finishReason;
    LlmUsage? reportedUsage;

    await for (final line
        in response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (!trimmed.startsWith('data:')) {
        // Some gateways answer a streaming request with one plain JSON
        // document instead of SSE — normally an error envelope. Surface it
        // instead of treating the turn as an empty model reply.
        try {
          final doc = jsonDecode(trimmed);
          if (doc is Map && doc['error'] != null) {
            final error = doc['error'];
            final message = error is Map ? (error['message'] ?? error) : error;
            yield LlmFailure('Provider stream error: $message');
            return;
          }
        } catch (_) {}
        continue;
      }
      final payload = trimmed.substring(5).trim();
      if (payload.isEmpty) continue;
      if (payload == '[DONE]') break;
      Map<String, dynamic> chunk;
      try {
        chunk = jsonDecode(payload) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }
      final usage = chunk['usage'];
      if (usage is Map) {
        final details = usage['prompt_tokens_details'];
        reportedUsage = LlmUsage(
          input: (usage['prompt_tokens'] as num?)?.toInt() ?? 0,
          output: (usage['completion_tokens'] as num?)?.toInt() ?? 0,
          cached: details is Map
              ? (details['cached_tokens'] as num?)?.toInt() ?? 0
              : 0,
        );
      }
      final choices = chunk['choices'] as List?;
      if (choices == null || choices.isEmpty) continue;
      final choice = (choices.first as Map).cast<String, dynamic>();
      finishReason = choice['finish_reason'] as String? ?? finishReason;
      final delta = (choice['delta'] as Map?)?.cast<String, dynamic>();
      if (delta == null) continue;

      final reasoning =
          (delta['reasoning_content'] ?? delta['reasoning']) as String?;
      if (reasoning != null && reasoning.isNotEmpty) {
        yield LlmThinking(reasoning);
      }

      final text = delta['content'] as String?;
      if (text != null && text.isNotEmpty) yield LlmText(text);

      final toolDeltas = delta['tool_calls'] as List?;
      if (toolDeltas != null) {
        for (final raw in toolDeltas) {
          final t = (raw as Map).cast<String, dynamic>();
          final index = (t['index'] as num?)?.toInt() ?? 0;
          final entry = partialCalls.putIfAbsent(
            index,
            () => {'id': '', 'name': '', 'arguments': StringBuffer()},
          );
          final id = t['id'] as String?;
          if (id != null && id.isNotEmpty) entry['id'] = id;
          final fn = (t['function'] as Map?)?.cast<String, dynamic>();
          if (fn != null) {
            final name = fn['name'] as String?;
            if (name != null && name.isNotEmpty) entry['name'] = name;
            final args = fn['arguments'] as String?;
            if (args != null) (entry['arguments'] as StringBuffer).write(args);
          }
        }
      }
    }

    final indices = partialCalls.keys.toList()..sort();
    for (final index in indices) {
      final entry = partialCalls[index]!;
      final name = entry['name'] as String? ?? '';
      if (name.isEmpty) continue;
      Map<String, dynamic> args = {};
      final rawArgs = (entry['arguments'] as StringBuffer).toString();
      if (rawArgs.isNotEmpty) {
        try {
          args = (jsonDecode(rawArgs) as Map).cast<String, dynamic>();
        } catch (_) {
          args = {'raw': rawArgs};
        }
      }
      yield LlmToolCall(
        entry['id'] as String? ??
            'oai_${DateTime.now().microsecondsSinceEpoch}_$index',
        name,
        args,
      );
    }

    if (reportedUsage != null) yield reportedUsage;
    yield LlmDone(finishReason);
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async {
    final uri = Uri.parse('${baseUrl.replaceAll(RegExp(r'/+$'), '')}/models');
    final response = await _client.get(
      uri,
      headers: {if (apiKey.isNotEmpty) 'authorization': 'Bearer $apiKey'},
    );
    if (response.statusCode != 200) {
      throw StateError(
        'Provider error ${response.statusCode}: ${response.body}',
      );
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final data = json['data'] as List? ?? const [];
    final result = <ModelInfo>[];
    for (final raw in data) {
      if (raw is! Map) continue;
      final id = raw['id'] as String? ?? '';
      if (id.isEmpty) continue;
      final name = (raw['name'] as String? ?? '').trim();
      final owned = (raw['owned_by'] as String? ?? '').trim();
      final limitObj = raw['limit'];
      final rawContext =
          raw['context_length'] ??
          raw['context_window'] ??
          raw['max_context_length'] ??
          (limitObj is Map ? limitObj['context'] : null);
      final context = (rawContext is num ? rawContext.toInt() : 0);
      final contextTokens = context > 0 ? context : 256000;
      result.add(
        ModelInfo(
          label: name.isNotEmpty ? name : id.split('/').last,
          modelId: id,
          provider: 'openai',
          group: owned.isNotEmpty ? owned : 'OpenAI-compatible',
          contextTokens: contextTokens,
          maxTokensUntilCompaction: (contextTokens * 0.75).round(),
          baseUrl: baseUrl,
        ),
      );
    }
    return result;
  }
}

/// Extracts a clean message out of a provider JSON error body.
String describeHttpError(int status, String body) {
  try {
    final json = jsonDecode(body);
    if (json is Map) {
      final error = json['error'];
      if (error is Map) return '${error['message'] ?? error} (HTTP $status)';
      if (error is String) return '$error (HTTP $status)';
    }
  } catch (_) {}
  return 'HTTP $status: ${body.length > 400 ? body.substring(0, 400) : body}';
}

/// Reads a local file path or URL into text, used by the `web_fetch` tool.
Future<String> fetchText(String url) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(url));
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    return body;
  } finally {
    client.close(force: true);
  }
}

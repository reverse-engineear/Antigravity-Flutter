import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Image generation through whichever provider key is configured. The shipped
/// `generate_image` tool returns an image artifact; this writes the bytes to
/// the workspace artifact directory and reports the path.
class ImageGenerator {
  final String openAiKey;
  final String geminiKey;
  final String openAiBaseUrl;
  final String outputDir;
  final http.Client client;

  ImageGenerator({
    required this.openAiKey,
    required this.geminiKey,
    this.openAiBaseUrl = 'https://api.openai.com/v1',
    this.outputDir = '',
    http.Client? client,
  }) : client = client ?? http.Client();

  bool get configured =>
      openAiKey.trim().isNotEmpty || geminiKey.trim().isNotEmpty;

  Future<GeneratedImage> generate(
    String prompt, {
    String size = '1024x1024',
    String label = 'image',
  }) async {
    if (prompt.trim().isEmpty) {
      throw StateError('generate_image needs a prompt.');
    }
    final bytes = openAiKey.trim().isNotEmpty
        ? await _openAi(prompt, size)
        : await _gemini(prompt);
    if (outputDir.trim().isEmpty) {
      throw StateError('No artifact directory is configured.');
    }
    final dir = Directory(outputDir);
    await dir.create(recursive: true);
    final stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(RegExp(r'[:.]'), '-')
        .substring(0, 19);
    final safe = label
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final file = File(
      '${dir.path}/$stamp-${safe.isEmpty ? 'image' : safe}.png',
    );
    await file.writeAsBytes(bytes);
    return GeneratedImage(file.path, bytes.length, prompt);
  }

  Future<List<int>> _openAi(String prompt, String size) async {
    final response = await client
        .post(
          Uri.parse('$openAiBaseUrl/images/generations'),
          headers: {
            'authorization': 'Bearer $openAiKey',
            'content-type': 'application/json',
          },
          body: jsonEncode({
            'model': 'gpt-image-1',
            'prompt': prompt,
            'size': size,
            'n': 1,
          }),
        )
        .timeout(const Duration(minutes: 3));
    final data = jsonDecode(response.body);
    if (response.statusCode >= 400) {
      throw StateError(
        'Image request failed (HTTP ${response.statusCode}): '
        '${_errorText(data, response.body)}',
      );
    }
    if (data is! Map) throw StateError('Unexpected image response.');
    final list = data['data'];
    if (list is List && list.isNotEmpty && list.first is Map) {
      final entry = list.first as Map;
      final b64 = entry['b64_json']?.toString();
      if (b64 != null && b64.isNotEmpty) return base64Decode(b64);
      final url = entry['url']?.toString();
      if (url != null && url.isNotEmpty) {
        final bytes = await client.get(Uri.parse(url)).timeout(
              const Duration(minutes: 2),
            );
        if (bytes.statusCode < 400) return bytes.bodyBytes;
      }
    }
    throw StateError('Image response had no image data.');
  }

  Future<List<int>> _gemini(String prompt) async {
    final model = 'imagen-4.0-generate-001';
    final response = await client
        .post(
          Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/'
            '$model:predict?key=$geminiKey',
          ),
          headers: const {'content-type': 'application/json'},
          body: jsonEncode({
            'instances': [
              {'prompt': prompt},
            ],
            'parameters': {'sampleCount': 1},
          }),
        )
        .timeout(const Duration(minutes: 3));
    final data = jsonDecode(response.body);
    if (response.statusCode >= 400) {
      throw StateError(
        'Image request failed (HTTP ${response.statusCode}): '
        '${_errorText(data, response.body)}',
      );
    }
    if (data is Map && data['predictions'] is List) {
      final predictions = data['predictions'] as List;
      if (predictions.isNotEmpty && predictions.first is Map) {
        final b64 = (predictions.first as Map)['bytesBase64Encoded']
            ?.toString();
        if (b64 != null && b64.isNotEmpty) return base64Decode(b64);
      }
    }
    throw StateError('Gemini returned no image data.');
  }
}

String _errorText(Object? data, String fallback) {
  if (data is Map && data['error'] != null) return '${data['error']}';
  return fallback;
}

class GeneratedImage {
  final String path;
  final int bytes;
  final String prompt;

  const GeneratedImage(this.path, this.bytes, this.prompt);

  String get label {
    final kb = (bytes / 1024).toStringAsFixed(0);
    return '$path ($kb KB)';
  }
}

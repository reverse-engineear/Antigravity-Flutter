/// Live pack probe: sends a rule pack's own `probe` prompt to the model it
/// names, using the credentials the desktop app already stored.
///
///   dart run tool/pack_probe.dart `<pack.md>` [--model "Label"] [--data DIR]
///
/// Exits 0 on pass, 1 on fail, 2 on a setup error.
///
/// Kept free of app imports on purpose: `dart run` cannot compile the Flutter
/// widget tree, so this file re-implements only the three things it needs —
/// front-matter parsing, vault decryption (the same `openssl` command
/// `FileSecretBackend` uses) and one OpenAI-compatible chat request. The app
/// runs the identical probe from the Rules panel through
/// `AppState.testActiveRulePack`, which is covered by `test/rule_packs_test.dart`.
///
/// The system prompt here is the app's rule block plus a direct-answer line,
/// not the full agent prompt: the question is whether the pack shapes the
/// model's answer, not whether tool calling works.
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

Future<void> main(List<String> argv) async {
  exitCode = await _run(argv);
}

Future<int> _run(List<String> argv) async {
  final args = _Args.parse(argv);
  if (args.pack.isEmpty) {
    stderr.writeln(
      'usage: dart run tool/pack_probe.dart <pack.md> '
      '[--model "Label"] [--data DIR]',
    );
    return 2;
  }
  final packFile = File(args.pack);
  if (!packFile.existsSync()) {
    stderr.writeln('No such pack: ${args.pack}');
    return 2;
  }
  final parsed = _parseFrontMatter(packFile.readAsStringSync());
  final model = args.model.isNotEmpty
      ? args.model
      : (parsed.meta['model'] ?? '').trim();
  final probe = (parsed.meta['probe'] ?? '').trim();
  final keywords = (parsed.meta['expect'] ?? '')
      .split(',')
      .map((word) => word.trim())
      .where((word) => word.isNotEmpty)
      .toList();
  if (model.isEmpty) {
    stderr.writeln('The pack declares no model: line, and --model was not given.');
    return 2;
  }
  if (probe.isEmpty) {
    stderr.writeln('The pack declares no probe: line, so there is nothing to send.');
    return 2;
  }
  final dataDir = Directory(args.data);
  if (!dataDir.existsSync()) {
    stderr.writeln('No app data directory at ${args.data}');
    return 2;
  }
  final settingsFile = File('${dataDir.path}/settings.json');
  if (!settingsFile.existsSync()) {
    stderr.writeln('No settings.json in ${dataDir.path}');
    return 2;
  }
  final settings =
      jsonDecode(settingsFile.readAsStringSync()) as Map<String, dynamic>;
  final apiKey = await _readSecret(dataDir, 'modelApiKeys.$model');
  if (apiKey == null || apiKey.isEmpty) {
    stderr.writeln(
      'No stored credential for "$model". Add the key in Settings → Models, '
      'then retry.',
    );
    return 2;
  }

  var baseUrl = (settings['openaiBaseUrl'] as String?)?.trim() ?? '';
  if (baseUrl.isEmpty) baseUrl = 'https://api.openai.com/v1';
  var modelId = '';
  for (final entry in (settings['customModels'] as List? ?? const [])) {
    final map = entry is Map ? entry : const {};
    if ('${map['label']}' == model) {
      modelId = '${map['modelId'] ?? ''}';
      final own = '${map['baseUrl'] ?? ''}'.trim();
      if (own.isNotEmpty) baseUrl = own;
      break;
    }
  }
  if (modelId.isEmpty) {
    stderr.writeln(
      'No model named "$model" in settings.customModels. This CLI probes '
      'OpenAI-compatible custom models; use the app for built-ins.',
    );
    return 2;
  }

  final system = '''
You are Antigravity, an agentic coding assistant running inside a desktop app.

Project and user rules (follow these; they override defaults):
${parsed.body}

Answer the user's message directly, in your own voice, following the rules
above.''';

  final started = DateTime.now();
  String reply = '';
  String failure = '';
  try {
    final response = await http
        .post(
          Uri.parse('${_trimSlash(baseUrl)}/chat/completions'),
          headers: {
            'authorization': 'Bearer $apiKey',
            'content-type': 'application/json',
          },
          body: jsonEncode({
            'model': modelId,
            'stream': false,
            'messages': [
              {'role': 'system', 'content': system},
              {'role': 'user', 'content': probe},
            ],
          }),
        )
        .timeout(const Duration(seconds: 120));
    if (response.statusCode != 200) {
      failure = 'HTTP ${response.statusCode}: ${_clip(response.body)}';
    } else {
      final decoded =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final choices = decoded['choices'] as List? ?? const [];
      if (choices.isEmpty) {
        failure = 'The provider returned no choices: ${_clip(response.body)}';
      } else {
        final message = (choices.first as Map)['message'];
        reply = message is Map ? '${message['content'] ?? ''}' : '';
      }
    }
  } catch (error) {
    failure = error.toString();
  }
  final elapsed = DateTime.now().difference(started).inMilliseconds;

  stdout.writeln('pack:   ${packFile.path}');
  stdout.writeln('model:  $model ($modelId at $baseUrl)');
  stdout.writeln('probe:  $probe');
  stdout.writeln('time:   ${elapsed}ms');
  stdout.writeln('');
  if (failure.isNotEmpty) {
    stdout.writeln('FAIL: $failure');
    return 1;
  }
  stdout.writeln('--- reply ---');
  stdout.writeln(reply.trim());
  stdout.writeln('-------------');
  final lower = reply.toLowerCase();
  final matched = [
    for (final word in keywords)
      if (lower.contains(word.toLowerCase())) word,
  ];
  final missing = [
    for (final word in keywords)
      if (!lower.contains(word.toLowerCase())) word,
  ];
  if (reply.trim().isEmpty) {
    stdout.writeln('FAIL: the model returned no text.');
    return 1;
  }
  if (missing.isEmpty) {
    stdout.writeln(
      matched.isEmpty
          ? 'PASS: the model answered with text.'
          : 'PASS: reply contains ${matched.join(', ')}.',
    );
    return 0;
  }
  stdout.writeln('FAIL: reply is missing ${missing.join(', ')} '
      '(checked: ${[...matched, ...missing].join(', ')}).');
  return 1;
}

String _trimSlash(String value) =>
    value.endsWith('/') ? value.substring(0, value.length - 1) : value;

String _clip(String text) =>
    text.length <= 400 ? text : '${text.substring(0, 400)}…';

/// Decrypts one vault entry exactly the way `FileSecretBackend` does:
/// `openssl enc -d -aes-256-cbc -pbkdf2 -a -A -pass file:secrets.key`, whose
/// output is base64 of the plaintext. Returns null when the entry is absent or
/// the machine has no `openssl`.
Future<String?> _readSecret(Directory dataDir, String key) async {
  final store = File('${dataDir.path}/secrets.json');
  final keyFile = File('${dataDir.path}/secrets.key');
  if (!store.existsSync() || !keyFile.existsSync()) return null;
  try {
    final entries =
        jsonDecode(store.readAsStringSync()) as Map<String, dynamic>;
    final stored = entries[key];
    if (stored == null) return null;
    final process = await Process.start('openssl', [
      'enc',
      '-d',
      '-aes-256-cbc',
      '-pbkdf2',
      '-a',
      '-A',
      '-pass',
      'file:${keyFile.path}',
    ]);
    process.stdin.write('$stored');
    await process.stdin.close();
    final out = await process.stdout.transform(utf8.decoder).join();
    await process.stderr.drain<void>();
    if (await process.exitCode != 0) return null;
    return utf8.decode(base64Decode(out.trim())).trim();
  } catch (_) {
    return null;
  }
}

/// `---` fence with `key: value` lines or a single JSON object, as documented
/// in `docs/rule-packs.md`. Duplicated from `rules.dart` so this file has no
/// app imports.
({Map<String, String> meta, String body}) _parseFrontMatter(String raw) {
  final text = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
  final lines = text.split('\n');
  if (lines.isEmpty || lines.first.trim() != '---') {
    return (meta: const {}, body: text);
  }
  var end = -1;
  for (var i = 1; i < lines.length; i++) {
    final trimmed = lines[i].trim();
    if (trimmed == '---' || trimmed == '...') {
      end = i;
      break;
    }
  }
  if (end < 0) return (meta: const {}, body: text);
  final block = lines.sublist(1, end).join('\n').trim();
  final meta = <String, String>{};
  if (block.startsWith('{')) {
    try {
      final decoded = jsonDecode(block);
      if (decoded is Map) {
        for (final entry in decoded.entries) {
          final value = entry.value;
          if (value is String && value.trim().isNotEmpty) {
            meta[entry.key.toString().toLowerCase()] = value.trim();
          }
        }
      }
    } catch (_) {}
  } else {
    for (final line in block.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final colon = trimmed.indexOf(':');
      if (colon <= 0) continue;
      final key = trimmed.substring(0, colon).trim().toLowerCase();
      var value = trimmed.substring(colon + 1).trim();
      if (value.length >= 2 &&
          ((value.startsWith('"') && value.endsWith('"')) ||
              (value.startsWith("'") && value.endsWith("'")))) {
        value = value.substring(1, value.length - 1).trim();
      }
      if (key.isNotEmpty && value.isNotEmpty) meta[key] = value;
    }
  }
  return (meta: meta, body: lines.sublist(end + 1).join('\n').trimLeft());
}

class _Args {
  final String pack;
  final String model;
  final String data;

  const _Args(this.pack, this.model, this.data);

  static _Args parse(List<String> argv) {
    var pack = '';
    var model = '';
    var data = Platform.environment['HOME'] == null
        ? ''
        : '${Platform.environment['HOME']}/.local/share/'
            'com.example.antigravity_flutter/antigravity_flutter';
    for (var i = 0; i < argv.length; i++) {
      final arg = argv[i];
      String next() => i + 1 < argv.length ? argv[++i] : '';
      switch (arg) {
        case '--model':
          model = next();
        case '--data':
          data = next();
        default:
          if (!arg.startsWith('--') && pack.isEmpty) pack = arg;
      }
    }
    return _Args(pack, model, data);
  }
}

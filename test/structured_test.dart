import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/pipeline.dart';
import 'package:antigravity_flutter/core/services/structured.dart';

Map<String, dynamic>? _parse(String text) => extractJsonObject(text);

void main() {
  group('schema validation', () {
    test('accepts a complete object and reports nothing', () {
      final problems = kPlanSchema.validate({
        'summary': 'calculator',
        'stack': 'Python',
        'tasks': [
          {
            'id': 'core',
            'title': 'Library',
            'files': ['main.py'],
            'depends_on': <String>[],
            'instructions': 'Write add().',
          },
        ],
      });
      expect(problems, isEmpty);
    });

    test('names the exact path of every problem', () {
      final problems = kPlanSchema.validate({
        'tasks': [
          {'id': '', 'files': <String>[]},
          {
            'title': 7,
            'files': ['a.py', 3],
          },
          'not an object',
        ],
      });
      expect(problems, contains('"stack" is required'));
      expect(problems, contains('"tasks[0].id" must not be empty'));
      expect(
        problems,
        contains('"tasks[0].files" must contain at least 1 item(s)'),
      );
      expect(problems, contains('"tasks[1].id" is required'));
      expect(problems, contains('"tasks[1].title" must be a string'));
      expect(problems, contains('"tasks[1].files[1]" must be a string'));
      expect(problems, contains('"tasks[2]" must be an object'));
    });

    test('rejects a non-object reply and empty required lists', () {
      expect(kFilesSchema.validate('nope'), [
        'the reply must be a JSON object',
      ]);
      expect(
        kFilesSchema.validate(<String, dynamic>{}),
        contains('"files" is required'),
      );
      expect(
        kFilesSchema.validate({'files': <dynamic>[]}),
        contains('"files" must contain at least 1 item(s)'),
      );
      expect(
        kFilesSchema.validate({
          'files': [
            {'path': '', 'content': 'x'},
          ],
        }),
        contains('"files[0].path" must not be empty'),
      );
      expect(
        kFilesSchema.validate({
          'files': [
            {'path': 'a.py'},
          ],
        }),
        contains('"files[0].content" is required'),
      );
    });

    test('optional fields may be absent, unknown fields are allowed', () {
      expect(
        kRequirementsSchema.validate({
          'summary': 'x',
          'model_notes': 'ignored',
        }),
        isEmpty,
      );
    });

    test('every pipeline contract matches the shipped pipeline replies', () {
      // The scripted agent in pipeline_test.dart uses these shapes; keeping
      // this assertion here means a schema change that would reject real
      // replies fails loudly instead of silently triggering repairs.
      expect(
        kRequirementsSchema.validate({
          'summary': 'A tiny Python calculator',
          'goals': ['CLI adds numbers'],
          'acceptance': ['python3 -c "import main" exits 0'],
        }),
        isEmpty,
      );
      expect(
        kRepairSchema.validate({
          'explanation': 'Close the expression.',
          'files': [
            {'path': 'main.py', 'content': 'def add(a, b):\n  return a + b\n'},
          ],
        }),
        isEmpty,
      );
    });
  });

  group('structured request', () {
    test('returns the first valid reply without repairing', () async {
      final prompts = <String>[];
      final result = await requestStructured(
        ask: (prompt) async {
          prompts.add(prompt);
          return jsonEncode({
            'files': [
              {'path': 'a.py', 'content': 'x = 1\n'},
            ],
          });
        },
        prompt: 'write a file',
        parse: _parse,
        schema: kFilesSchema,
      );
      expect(result.ok, isTrue);
      expect(result.attempts, 1);
      expect(result.problems, isEmpty);
      expect(prompts, hasLength(1));
    });

    test('repairs a schema violation with the exact problems', () async {
      final prompts = <String>[];
      final result = await requestStructured(
        ask: (prompt) async {
          prompts.add(prompt);
          if (prompts.length == 1) {
            return jsonEncode({
              'files': [
                {'path': 'a.py'},
              ],
            });
          }
          return jsonEncode({
            'files': [
              {'path': 'a.py', 'content': 'x = 1\n'},
            ],
          });
        },
        prompt: 'write a file',
        parse: _parse,
        schema: kFilesSchema,
      );
      expect(result.ok, isTrue);
      expect(result.attempts, 2);
      expect(prompts[1], contains('"files[0].content" is required'));
      expect(prompts[1], contains('write a file'));
      expect(prompts[1], contains('JSON object only'));
    });

    test('repairs prose, then gives up after the bounded attempts', () async {
      final prompts = <String>[];
      final result = await requestStructured(
        ask: (prompt) async {
          prompts.add(prompt);
          return prompts.length == 1 ? 'Sure, here is the file!' : '{}';
        },
        prompt: 'write a file',
        parse: _parse,
        schema: kFilesSchema,
        maxRepairs: 1,
      );
      expect(result.ok, isFalse);
      expect(result.attempts, 2);
      expect(prompts, hasLength(2));
      expect(prompts[1], contains('not JSON'));
      expect(result.problems, contains('"files" is required'));
      expect(result.summary, contains('failed after 2 attempt(s)'));
    });

    test('a null reply is reported, not retried forever', () async {
      var calls = 0;
      final result = await requestStructured(
        ask: (prompt) async {
          calls++;
          return null;
        },
        prompt: 'x',
        parse: _parse,
        schema: kFilesSchema,
        maxRepairs: 0,
      );
      expect(result.ok, isFalse);
      expect(calls, 1);
      expect(result.problems, ['the model returned no reply']);
    });

    test('without a schema only parseability is enforced', () async {
      final result = await requestStructured(
        ask: (prompt) async => 'Here: {"anything": 1}',
        prompt: 'x',
        parse: _parse,
      );
      expect(result.ok, isTrue);
      expect(result.value, {'anything': 1});
    });
  });

  test('the repair prompt lists every problem', () {
    final prompt = repairPrompt('do the thing', [
      '"a" is required',
      '"b" must be a string',
    ]);
    expect(prompt, contains('do the thing'));
    expect(prompt, contains('- "a" is required'));
    expect(prompt, contains('- "b" must be a string'));
    expect(prompt, contains('no partial objects'));
  });
}

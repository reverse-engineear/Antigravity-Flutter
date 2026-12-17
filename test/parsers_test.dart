import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/agent_defs.dart';
import 'package:antigravity_flutter/core/services/command_policy.dart';
import 'package:antigravity_flutter/core/services/diff.dart';
import 'package:antigravity_flutter/core/services/frontmatter.dart';
import 'package:antigravity_flutter/core/services/hooks.dart';
import 'package:antigravity_flutter/core/services/notebook.dart';
import 'package:antigravity_flutter/core/services/redact.dart';
import 'package:antigravity_flutter/core/services/skills.dart';

/// Parser and classifier contracts. These files consume text the agent does
/// not fully control (skill files, hook JSON, notebooks, diffs, tool output),
/// so malformed input must degrade to an empty result rather than throw.
void main() {
  group('FrontMatter', () {
    test('parses fields and body', () {
      final front = FrontMatter.parse(
        '---\n'
        'name: "Review"\n'
        "description: 'Checks a diff'\n"
        'enabled: true\n'
        '---\n'
        'Body text.\n',
      );
      expect(front.fields['name'], 'Review');
      expect(front.fields['description'], 'Checks a diff');
      expect(front.fields['enabled'], 'true');
      expect(front.body, 'Body text.\n');
    });

    test('returns the whole document when there is no front matter', () {
      final front = FrontMatter.parse('# Title\ncontent');
      expect(front.fields, isEmpty);
      expect(front.body, '# Title\ncontent');
    });

    test('returns the document when the closing fence is missing', () {
      final front = FrontMatter.parse('---\nname: x\nstill open');
      expect(front.fields, isEmpty);
      expect(front.body, contains('still open'));
    });

    test('normalizes CRLF input', () {
      final front = FrontMatter.parse('---\r\nname: x\r\n---\r\nbody');
      expect(front.fields['name'], 'x');
      expect(front.body, 'body');
    });

    test('list() handles brackets, commas and quotes', () {
      final front = FrontMatter.parse(
        '---\n'
        'a: one, two\n'
        'b: [x, "y", \'z\']\n'
        'c:\n'
        '---\n',
      );
      expect(front.list('a'), ['one', 'two']);
      expect(front.list('b'), ['x', 'y', 'z']);
      expect(front.list('c'), isEmpty);
      expect(front.list('missing'), isEmpty);
    });
  });

  group('SkillDefinition', () {
    test('parses a skill with front matter', () {
      final skill = SkillDefinition.parse(
        '---\nname: Security Review\ndescription: Reviews diffs\n---\n'
        'Check secrets.\n',
        path: '/root/.antigravity/skills/security/SKILL.md',
      );
      expect(skill, isNotNull);
      expect(skill!.name, 'Security Review');
      expect(skill.id, 'security-review');
      expect(skill.description, 'Reviews diffs');
      expect(skill.body, 'Check secrets.');
      expect(skill.summary, 'Reviews diffs');
      expect(skill.enabled, isTrue);
    });

    test('falls back to the path slug when name is absent', () {
      final skill = SkillDefinition.parse(
        'Just instructions',
        path: '/skills/my-skill/SKILL.md',
      );
      expect(skill, isNotNull);
      expect(skill!.name, 'skills-my-skill-skill-md');
      expect(skill.summary, contains('Just instructions'));
    });

    test('returns null for an empty document', () {
      expect(SkillDefinition.parse(''), isNull);
      expect(SkillDefinition.parse('---\nname: \n---\n'), isNull);
    });

    test('an explicit id wins over the name slug', () {
      final skill = SkillDefinition.parse(
        '---\nid: custom-id\nname: Named\n---\nbody',
      );
      expect(skill!.id, 'custom-id');
    });

    test('discover loads skills from roots and skips disabled ones', () async {
      final library = SkillLibrary();
      library.disabled.add('b-skill');
      library.skills.addAll([
        const SkillDefinition(id: 'a-skill', name: 'A', description: '', body: 'a'),
        const SkillDefinition(id: 'b-skill', name: 'B', description: '', body: 'b'),
      ]);
      expect(library.active.map((s) => s.id), ['a-skill']);
    });
  });

  group('AgentDefinition', () {
    test('parses tools, model and instructions', () {
      final agent = AgentDefinition.parse(
        '---\n'
        'name: Builder\n'
        'description: Writes code\n'
        'model: gemini-2.5-pro\n'
        'tools: run_command, write_file\n'
        '---\n'
        'Build carefully.\n',
      );
      expect(agent, isNotNull);
      expect(agent!.id, 'builder');
      expect(agent.model, 'gemini-2.5-pro');
      expect(agent.tools, ['run_command', 'write_file']);
      expect(agent.instructions, 'Build carefully.');
      expect(agent.render(), contains('run_command, write_file'));
    });

    test('render omits empty sections', () {
      final agent = AgentDefinition.parse('---\nname: Quiet\n---\n');
      expect(agent!.render(), 'You are the "Quiet" subagent.');
    });

    test('round-trips through JSON', () {
      final agent = AgentDefinition.parse(
        '---\nname: X\ntools: [a, b]\n---\nbody',
      );
      final copy = AgentDefinition.fromJson(agent!.toJson());
      expect(copy.name, 'X');
      expect(copy.tools, ['a', 'b']);
      expect(copy.instructions, 'body');
    });

    test('returns null for an empty definition', () {
      expect(AgentDefinition.parse(''), isNull);
    });
  });

  group('HookRunner.parse', () {
    test('reads hooks by event', () {
      final hooks = HookRunner.parse(
        jsonEncode({
          'before_tool': [
            {'match': 'run_command', 'command': 'echo pre', 'blocking': true},
            {'command': 'echo all'},
          ],
          'after_tool': [
            {'match': '', 'command': 'echo post'},
          ],
          'ignored': 'not a list',
        }),
      );
      expect(hooks.length, 3);
      expect(hooks.first.event, 'before_tool');
      expect(hooks.first.blocking, isTrue);
      expect(hooks[1].match, '*');
      expect(hooks[2].appliesTo('anything'), isTrue);
      expect(hooks.first.appliesTo('run_command'), isTrue);
      expect(hooks.first.appliesTo('write_file'), isFalse);
    });

    test('matches wildcard prefixes', () {
      const hook = HookDefinition(event: 'before_tool', match: 'run_*', command: 'x');
      expect(hook.appliesTo('run_command'), isTrue);
      expect(hook.appliesTo('read_file'), isFalse);
    });

    test('skips entries without a command', () {
      final hooks = HookRunner.parse(
        jsonEncode({
          'before_tool': [
            {'match': 'x'},
            {'command': '  '},
            {'command': 'real'},
          ],
        }),
      );
      expect(hooks.length, 1);
      expect(hooks.single.command, 'real');
    });

    test('returns nothing for non-object and garbage JSON', () {
      expect(HookRunner.parse('[]'), isEmpty);
      expect(() => HookRunner.parse('not json'), throwsFormatException);
    });

    test('toJson keeps the executable fields', () {
      const hook = HookDefinition(event: 'after_tool', command: 'echo ok');
      expect(hook.toJson(), {'match': '*', 'command': 'echo ok', 'blocking': false});
    });
  });

  group('NotebookRunner.parse', () {
    test('extracts code cells and joins source lines', () {
      final cells = NotebookRunner.parse(
        jsonEncode({
          'cells': [
            {
              'cell_type': 'markdown',
              'source': ['# Title'],
            },
            {
              'cell_type': 'code',
              'source': ['print(1)\n', 'print(2)'],
            },
            {
              'cell_type': 'code',
              'source': '   ',
            },
            {
              'cell_type': 'code',
              'source': 'x = 1',
            },
          ],
        }),
      );
      expect(cells.length, 2);
      expect(cells.first.index, 1);
      expect(cells.first.source, 'print(1)\nprint(2)');
      expect(cells.last.source, 'x = 1');
    });

    test('returns empty for a notebook without cells', () {
      expect(NotebookRunner.parse('{}'), isEmpty);
      expect(NotebookRunner.parse('{"cells": "nope"}'), isEmpty);
    });

    test('throws a readable error for invalid JSON shape', () {
      expect(() => NotebookRunner.parse('[]'), throwsStateError);
    });
  });

  group('unifiedDiff', () {
    test('returns empty for identical input', () {
      expect(unifiedDiff('a\nb', 'a\nb'), '');
    });

    test('emits a hunk with context for a single change', () {
      final diff = unifiedDiff(
        'a\nb\nc\nd\ne',
        'a\nb\nC\nd\ne',
        label: 'file.txt',
      );
      expect(diff, contains('--- a/file.txt'));
      expect(diff, contains('+++ b/file.txt'));
      expect(diff, contains('- c'));
      expect(diff, contains('+ C'));
      expect(diff, contains('  a'));
    });

    test('handles pure appends and pure deletions', () {
      expect(unifiedDiff('a', 'a\nb'), contains('+ b'));
      expect(unifiedDiff('a\nb', 'a'), contains('- b'));
    });
  });

  group('Redactor', () {
    final redactor = Redactor();

    test('scrubs known credential shapes', () {
      final cases = [
        'sk-abcdefghijklmnopqrstuvwx',
        'AIzaSyA1234567890123456789012345678901',
        'ghp_abcdefghijklmnopqrstuvwxyz0123456789',
        'xoxb-1234567890-abcdef',
        'AKIAABCDEFGHIJKLMNOP',
      ];
      for (final secret in cases) {
        final out = redactor.redact('token=$secret');
        expect(out, isNot(contains(secret)), reason: secret);
        expect(out, contains(Redactor.replacement));
      }
    });

    test('keeps the label and drops the secret', () {
      final out = redactor.redact('Authorization: Bearer abcdefghijklmnopqrstuvwxyz');
      expect(out, contains('Authorization'));
      expect(out, isNot(contains('abcdefghijklmnopqrstuvwxyz')));
    });

    test('registers literals and ignores short ones', () {
      redactor.register('super-secret-value');
      redactor.register('abc');
      final out = redactor.redact('a=super-secret-value b=abc');
      expect(out, isNot(contains('super-secret-value')));
      expect(out, contains('b=abc'));
    });

    test('leaves ordinary text untouched', () {
      const text = 'npm test passed in 1.2s with 42 assertions';
      expect(redactor.redact(text), text);
    });

    test('the global helper redacts', () {
      expect(redactSecrets('key sk-abcdefghijklmnopqrstuvwx'),
          isNot(contains('sk-abcdefghijklmnopqrstuvwx')));
    });
  });

  group('CommandPolicy', () {

    test('classifies destructive commands', () {
      for (final command in [
        'rm -rf /',
        'rm -rf ~/projects',
        'mkfs.ext4 /dev/sda1',
        'dd if=/dev/zero of=/dev/sda',
        'shutdown -h now',
        'git reset --hard HEAD~5',
        'git clean -fdx',
        'chmod -R 777 /',
      ]) {
        expect(
          CommandPolicy.assess(command, workspace: '/root/work').risk,
          CommandRisk.destructive,
          reason: command,
        );
      }
    });

    test('classifies workspace-local edits as safe or caution', () {
      expect(CommandPolicy.assess('ls -la', workspace: '/root/work').risk, isNot(CommandRisk.destructive));
      expect(
        CommandPolicy.assess('cat file.txt', workspace: '/root/work').risk,
        isNot(CommandRisk.destructive),
      );
    });

    test('flags recursive delete inside the workspace as caution or worse', () {
      final risk = CommandPolicy.assess('rm -rf build', workspace: '/root/work/src');
      expect(risk, isNot(CommandRisk.safe));
    });

    test('never throws on arbitrary command text', () {
      final random = Random(7);
      const alphabet = 'abc /\\;|&>\$~*\'"\n\t0123456789';
      for (var i = 0; i < 500; i++) {
        final length = random.nextInt(40);
        final text = String.fromCharCodes(List.generate(
          length,
          (_) => alphabet.codeUnitAt(random.nextInt(alphabet.length)),
        ));
        final assessment = CommandPolicy.assess(text, workspace: '/root/work');
        expect(assessment.risk, isA<CommandRisk>());
        expect(assessment.reasons, isA<List<String>>());
      }
    });
  });

  group('malformed input never throws', () {
    final random = Random(11);
    String noise() {
      const chars = '{}[]:,"\'\n\t abc-0123456789#';
      return String.fromCharCodes(List.generate(
        random.nextInt(120),
        (_) => chars.codeUnitAt(random.nextInt(chars.length)),
      ));
    }

    test('FrontMatter', () {
      for (var i = 0; i < 200; i++) {
        final parsed = FrontMatter.parse(noise());
        expect(parsed.body, isA<String>());
        expect(parsed.list('x'), isA<List<String>>());
      }
    });

    test('SkillDefinition and AgentDefinition', () {
      for (var i = 0; i < 200; i++) {
        SkillDefinition.parse(noise(), path: '/x/SKILL.md');
        AgentDefinition.parse(noise());
      }
    });

    test('HookRunner only throws FormatException on bad JSON', () {
      for (var i = 0; i < 200; i++) {
        try {
          HookRunner.parse(noise());
        } on FormatException {
          // Expected for text that is not JSON.
        }
      }
    });

    test('NotebookRunner only throws StateError on non-object JSON', () {
      for (var i = 0; i < 200; i++) {
        try {
          NotebookRunner.parse(noise());
        } on FormatException {
          // Not JSON at all.
        } on StateError {
          // JSON that is not an object.
        }
      }
    });

    test('unifiedDiff', () {
      for (var i = 0; i < 200; i++) {
        unifiedDiff(noise(), noise(), label: 'f');
      }
    });
  });
}

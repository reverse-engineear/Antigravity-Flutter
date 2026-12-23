import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/services/pipeline.dart';
import 'package:antigravity_flutter/core/services/workspace_fs.dart';
import 'package:flutter_test/flutter_test.dart';

// The pipeline runs its build and test commands through the workspace shell:
// cmd.exe on Windows, /bin/sh elsewhere. Keep the fixture commands native so
// the same stages are exercised on both hosts.
final String _python = Platform.isWindows ? 'python' : 'python3';
final String _buildCommand = Platform.isWindows
    ? 'if not exist dist mkdir dist && echo built>dist\\out.txt && '
          '$_python -c "import main"'
    : 'mkdir -p dist && echo built > dist/out.txt && $_python -c "import main"';
final String _testCommand =
    '$_python -c "import main; assert main.add(2, 3) == 5"';

/// A scripted model: replies depend on the prompt, so the whole pipeline runs
/// without a network. Every reply is a real string the parser has to accept.
class ScriptedAgent {
  int buildCount = 0;
  int repairCount = 0;
  final List<String> prompts = [];

  Future<String> call(String system, String user) async {
    prompts.add(user);
    if (user.contains('"summary": string') && user.contains('"acceptance"')) {
      return jsonEncode({
        'summary': 'A tiny Python calculator',
        'goals': ['CLI adds numbers'],
        'acceptance': ['python3 -c "import main" exits 0'],
      });
    }
    if (user.contains('Design the project')) {
      return jsonEncode({
        'summary': 'calculator',
        'stack': 'Python',
        'layout': ['main.py', 'test_main.py'],
        'tasks': [
          {
            'id': 'core',
            'title': 'Library',
            'files': ['main.py'],
            'depends_on': <String>[],
            'instructions': 'Write add(a,b).',
          },
          {
            'id': 'tests',
            'title': 'Tests',
            'files': ['test_main.py'],
            'depends_on': ['core'],
            'instructions': 'Write a self-checking test.',
          },
        ],
        'install': '',
        'build': _buildCommand,
        'test': _testCommand,
        'run': '',
      });
    }
    if (user.contains('Your task (core)')) {
      buildCount++;
      // First generation is broken on purpose; the compiler must catch it.
      return jsonEncode({
        'files': [
          {
            'path': 'main.py',
            'content': buildCount == 1
                ? 'def add(a, b):\n    return a +\n'
                : 'def add(a, b):\n    return a + b\n',
          },
        ],
      });
    }
    if (user.contains('Your task (tests)')) {
      return jsonEncode({
        'files': [
          {
            'path': 'test_main.py',
            'content': 'import main\n\nassert main.add(1, 1) == 2\n',
          },
        ],
      });
    }
    if (user.contains('A real build failed')) {
      repairCount++;
      return jsonEncode({
        'explanation': 'Close the expression in add().',
        'files': [
          {'path': 'main.py', 'content': 'def add(a, b):\n    return a + b\n'},
        ],
      });
    }
    return '{}';
  }
}

class BrokenForeverAgent extends ScriptedAgent {
  @override
  Future<String> call(String system, String user) async {
    if (user.contains('Your task (core)')) {
      return jsonEncode({
        'files': [
          {'path': 'main.py', 'content': 'def add(a, b):\n    return a +\n'},
        ],
      });
    }
    if (user.contains('A real build failed')) {
      return jsonEncode({
        'explanation': 'Rewrote the same broken expression.',
        'files': [
          {'path': 'main.py', 'content': 'def add(a, b):\n    return a +\n'},
        ],
      });
    }
    return super.call(system, user);
  }
}

void main() {
  group('json extraction', () {
    test('reads fenced JSON', () {
      final json = extractJsonObject('Here you go:\n```json\n{"a": 1}\n```\n');
      expect(json, {'a': 1});
    });

    test('ignores prose around the object', () {
      final json = extractJsonObject('Sure. {"files": []} Hope this helps!');
      expect(json, {'files': <dynamic>[]});
    });

    test('returns null when there is no object', () {
      expect(extractJsonObject('no json here'), isNull);
    });

    test('keeps an envelope whose file content contains fences', () {
      const reply =
          '{"files":[{"path":"README.md","content":"# App\\n\\n'
          'Run:\\n```bash\\npython -m app\\n```\\n"}]}';
      final json = extractJsonObject(reply);
      final files = json?['files'] as List?;
      expect(files, hasLength(1));
      expect((files!.single as Map)['path'], 'README.md');
      expect((files.single as Map)['content'], contains('python -m app'));
    });
  });

  group('task ordering', () {
    test('places dependencies first', () {
      const tasks = [
        DevTask(
          id: 'b',
          title: 'b',
          instructions: '',
          files: ['b'],
          dependsOn: ['a'],
        ),
        DevTask(id: 'a', title: 'a', instructions: '', files: ['a']),
      ];
      final ordered = topologicalOrder(tasks);
      expect(ordered.map((t) => t.id), ['a', 'b']);
    });

    test('breaks cycles instead of hanging', () {
      const tasks = [
        DevTask(
          id: 'a',
          title: 'a',
          instructions: '',
          files: ['a'],
          dependsOn: ['b'],
        ),
        DevTask(
          id: 'b',
          title: 'b',
          instructions: '',
          files: ['b'],
          dependsOn: ['a'],
        ),
      ];
      final ordered = topologicalOrder(tasks);
      expect(ordered.length, 2);
    });
  });

  group('diagnostics', () {
    test('parses Dart analyzer errors', () {
      final out = 'lib/main.dart:12:5: Error: Undefined name "foo".\n';
      final diagnostics = parseDiagnostics('flutter', out);
      expect(diagnostics.single.file, 'lib/main.dart');
      expect(diagnostics.single.line, 12);
      expect(diagnostics.single.signature, contains('undefined name'));
    });

    test('parses TypeScript errors', () {
      final out =
          'src/App.tsx:10:3 - error TS2339: Property "x" does not exist.';
      final diagnostics = parseDiagnostics('node', out);
      expect(diagnostics.single.file, 'src/App.tsx');
      expect(diagnostics.single.message, contains('TS2339'));
    });

    test('parses Python tracebacks', () {
      final out =
          'Traceback (most recent call last):\n'
          '  File "app.py", line 4, in <module>\n'
          '    print(missing)\n'
          'NameError: name "missing" is not defined\n';
      final diagnostics = parseDiagnostics('python', out);
      expect(diagnostics.first.file, 'app.py');
      expect(diagnostics.first.message, contains('NameError'));
    });

    test('parses javac errors', () {
      final out = 'Main.java:7: error: cannot find symbol';
      expect(parseDiagnostics('java', out).single.file, 'Main.java');
    });

    test('signature is stable across line shifts but not message changes', () {
      const a = BuildDiagnostic(
        tool: 'node',
        file: 'x.ts',
        line: 3,
        message: 'TS1: bad',
        raw: '',
      );
      const shifted = BuildDiagnostic(
        tool: 'node',
        file: 'x.ts',
        line: 40,
        message: 'TS1: bad',
        raw: '',
      );
      const changed = BuildDiagnostic(
        tool: 'node',
        file: 'x.ts',
        line: 3,
        message: 'TS2: worse',
        raw: '',
      );
      expect(diagnosticsSignature([a]), diagnosticsSignature([shifted]));
      expect(diagnosticsSignature([a]), isNot(diagnosticsSignature([changed])));
    });
  });

  group('pipeline', () {
    late Directory root;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('agy_pipe_');
    });

    tearDown(() async {
      try {
        await root.delete(recursive: true);
      } catch (_) {}
    });

    DevRequest request() => const DevRequest(
      title: 'Calculator',
      brief: 'A tiny Python calculator with a test.',
      platform: 'python',
    );

    test('runs every stage and verifies a repaired build', () async {
      final agent = ScriptedAgent();
      final events = <PipelineEvent>[];
      final local = LocalWorkspaceFs(root.path);
      var executed = 0;
      final pipeline = DevPipeline(
        fs: local,
        complete: agent.call,
        config: const PipelineConfig(maxFixIterations: 3),
        // The app supplies this hook to route pipeline commands through the
        // tool runner's sandbox and command policy.
        execute: (command, timeout) {
          executed++;
          return local.run(command, timeout: timeout);
        },
        onEvent: events.add,
      );
      final report = await pipeline.run(request());

      expect(executed, greaterThan(0));
      expect(report.status, PipelineStatus.verified, reason: report.reason);
      final names = report.stages.map((s) => s.stage).toSet();
      expect(
        names,
        containsAll([
          PipelineStage.requirements,
          PipelineStage.architecture,
          PipelineStage.decomposition,
          PipelineStage.delegation,
          PipelineStage.build,
          PipelineStage.tests,
          PipelineStage.diagnosis,
          PipelineStage.fix,
          PipelineStage.verification,
          PipelineStage.delivery,
        ]),
      );
      expect(report.fixes.length, 1);
      expect(report.fixes.single.patches, ['main.py']);
      expect(
        File('${root.path}/main.py').readAsStringSync(),
        contains('return a + b'),
      );
      expect(report.artifacts, contains('dist/out.txt'));
      final written = File(
        '${root.path}/.antigravity/pipeline/${report.id}/report.md',
      );
      expect(written.existsSync(), isTrue);
      expect(written.readAsStringSync(), contains('Status: **verified**'));
      expect(events, isNotEmpty);
    });

    test('stops when the same failure repeats', () async {
      final agent = BrokenForeverAgent();
      final pipeline = DevPipeline(
        fs: LocalWorkspaceFs(root.path),
        complete: agent.call,
        config: const PipelineConfig(maxFixIterations: 5),
      );
      final report = await pipeline.run(request());
      expect(report.status, PipelineStatus.blocked);
      expect(report.reason.toLowerCase(), contains('same failure'));
      expect(report.fixes.length, lessThan(5));
    });

    test('cancels between stages', () async {
      final agent = ScriptedAgent();
      var stages = 0;
      final pipeline = DevPipeline(
        fs: LocalWorkspaceFs(root.path),
        complete: agent.call,
        onEvent: (event) {
          if (event.stage == PipelineStage.requirements &&
              event.ok &&
              event.message.startsWith('Done')) {
            stages++;
          }
        },
      );
      final report = await pipeline.run(
        request(),
        isCancelled: () => stages > 0,
      );
      expect(report.status, PipelineStatus.cancelled);
      expect(agent.prompts.length, 1);
    });

    test('declared ownership prevents overlapping writes', () async {
      final seen = <String, int>{};
      Future<String> agent(String system, String user) async {
        if (user.contains('Design the project')) {
          return jsonEncode({
            'summary': 'shared',
            'stack': 'Python',
            'layout': ['a.py'],
            'tasks': [
              {
                'id': 'one',
                'title': 'one',
                'files': ['a.py'],
                'depends_on': <String>[],
                'instructions': '',
              },
              {
                'id': 'two',
                'title': 'two',
                'files': ['a.py'],
                'depends_on': <String>[],
                'instructions': '',
              },
            ],
            'build': '$_python -c "print(1)"',
            'test': '$_python -c "print(2)"',
          });
        }
        if (user.contains('Your task (')) {
          for (final path in ['a.py']) {
            seen[path] = (seen[path] ?? 0) + 1;
          }
          return jsonEncode({
            'files': [
              {'path': 'a.py', 'content': 'x = 1\n'},
            ],
          });
        }
        if (user.contains('"acceptance"')) {
          return jsonEncode({'summary': 's', 'goals': [], 'acceptance': []});
        }
        if (user.contains('A real build failed')) return '{}';
        return '{}';
      }

      final pipeline = DevPipeline(
        fs: LocalWorkspaceFs(root.path),
        complete: agent,
        config: const PipelineConfig(maxFixIterations: 1),
      );
      final report = await pipeline.run(
        const DevRequest(title: 'Ownership', brief: 'x', platform: 'python'),
      );
      // Only one worker was asked to write the shared path.
      expect(seen['a.py'], 1);
      expect(report.status, isNotNull);
    });

    test('a truncated batch reply falls back to per-file requests', () async {
      final agent = TruncatedBatchAgent();
      final pipeline = DevPipeline(
        fs: LocalWorkspaceFs(root.path),
        complete: agent.call,
        config: const PipelineConfig(maxFixIterations: 1),
      );
      final report = await pipeline.run(
        const DevRequest(title: 'Resilience', brief: 'x', platform: 'python'),
      );
      expect(report.status, PipelineStatus.verified, reason: report.reason);
      expect(agent.perFileRequests, 2);
      expect(
        File('${root.path}/main.py').readAsStringSync(),
        contains('return a + b'),
      );
      expect(
        File('${root.path}/test_main.py').readAsStringSync(),
        contains('assert main.add(1, 1) == 2'),
      );
    });
  });
}

/// Returns a batch reply cut off mid-string (what an output-token limit looks
/// like) and then answers the per-file fallback with a code fence instead of
/// the requested JSON envelope.
class TruncatedBatchAgent extends ScriptedAgent {
  int perFileRequests = 0;

  @override
  Future<String> call(String system, String user) async {
    final single = RegExp(r'Write exactly one file: (\S+)').firstMatch(user);
    if (single != null) {
      perFileRequests++;
      final path = single.group(1)!;
      if (path == 'main.py') {
        return '```python\ndef add(a, b):\n    return a + b\n```';
      }
      return '```python\nimport main\n\nassert main.add(1, 1) == 2\n```';
    }
    if (user.contains('Your task (')) {
      return '{"files":[{"path":"main.py","content":"def add(a, b):\\n    '
          'return a +';
    }
    return super.call(system, user);
  }
}

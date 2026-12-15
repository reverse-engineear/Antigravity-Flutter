import 'package:antigravity_flutter/core/services/launch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseLaunchArgs', () {
    test('no arguments is an empty request', () {
      expect(parseLaunchArgs(const []).isEmpty, isTrue);
      expect(parseLaunchArgs(const ['--new-window']).isEmpty, isTrue);
    });

    test('opens a folder from a positional argument or --workspace', () {
      expect(parseLaunchArgs(const ['project']).workspace, 'project');
      expect(
        parseLaunchArgs(const ['--workspace', '/srv/app']).workspace,
        '/srv/app',
      );
      expect(
        parseLaunchArgs(const ['--workspace=/srv/app']).workspace,
        '/srv/app',
      );
      expect(parseLaunchArgs(const ['-w', '/srv/app']).workspace, '/srv/app');
    });

    test('a positional file becomes a goto target', () {
      final request = parseLaunchArgs(const ['lib/main.dart:12']);
      expect(request.workspace, isNull);
      expect(request.file, 'lib/main.dart');
      expect(request.line, 12);
      expect(request.column, 0);

      final column = parseLaunchArgs(const ['src/a.ts:7:4']);
      expect(column.file, 'src/a.ts');
      expect(column.line, 7);
      expect(column.column, 4);
    });

    test('--goto and -g set the caret without an inline position', () {
      final request = parseLaunchArgs(const ['--goto', 'README.md']);
      expect(request.file, 'README.md');
      expect(request.line, 0);

      final positioned = parseLaunchArgs(const ['--goto=lib/a.dart:3:9']);
      expect(positioned.file, 'lib/a.dart');
      expect(positioned.line, 3);
      expect(positioned.column, 9);

      expect(parseLaunchArgs(const ['-g', 'x.go']).file, 'x.go');
    });

    test('workspace and file combine', () {
      final request = parseLaunchArgs(
        const ['--workspace', '/w', '--goto', 'lib/a.dart:2'],
      );
      expect(request.workspace, '/w');
      expect(request.file, 'lib/a.dart');
      expect(request.line, 2);
    });

    test('Windows drive letters are not positions', () {
      final request = parseLaunchArgs([r'C:\src\a.dart']);
      expect(request.file, r'C:\src\a.dart');
      expect(request.line, 0);
      expect(splitGotoTarget(r'C:\src\a.dart').path, r'C:\src\a.dart');
    });

    test('splitGotoTarget leaves a bare path alone', () {
      final target = splitGotoTarget('lib/a.dart');
      expect(target.path, 'lib/a.dart');
      expect(target.line, 0);
      expect(target.column, 0);
    });

    test('help text names the supported flags', () {
      expect(LaunchRequest.usage, contains('--workspace'));
      expect(LaunchRequest.usage, contains('--goto'));
      expect(LaunchRequest.usage, contains('FILE:LINE'));
    });
  });
}

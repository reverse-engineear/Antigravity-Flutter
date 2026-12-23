import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/services/lsp.dart';
import 'package:flutter_test/flutter_test.dart';

String get _dartExecutable {
  if (Platform.executable.endsWith('dart') ||
      Platform.executable.endsWith('dart.exe')) {
    return Platform.executable;
  }
  // `flutter test` runs the test in flutter_tester, so the resolved executable
  // is not a Dart VM. Prefer the SDK's bundled Dart when Flutter set the root.
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null && flutterRoot.isNotEmpty) {
    final bundled = File(
      '$flutterRoot/bin/cache/dart-sdk/bin/dart'
      '${Platform.isWindows ? '.exe' : ''}',
    );
    if (bundled.existsSync()) return bundled.path;
  }
  final dir = Directory(Platform.resolvedExecutable).parent;
  final cacheDart = File(
    '${dir.path}${Platform.pathSeparator}cache${Platform.pathSeparator}dart-sdk${Platform.pathSeparator}bin${Platform.pathSeparator}dart${Platform.isWindows ? '.exe' : ''}',
  );
  if (cacheDart.existsSync()) return cacheDart.path;

  try {
    final res = Process.runSync(Platform.isWindows ? 'where' : 'which', [
      'dart',
    ]);
    if (res.exitCode == 0 && res.stdout.toString().trim().isNotEmpty) {
      final lines = res.stdout.toString().trim().split(RegExp(r'\r?\n'));
      for (final l in lines) {
        final trimmed = l.trim();
        if (trimmed.endsWith('.exe')) return trimmed;
        if (trimmed.endsWith('.bat') && Platform.isWindows) return trimmed;
      }
    }
  } catch (_) {}
  return Platform.isWindows ? 'dart.bat' : 'dart';
}

void main() {
  group('framing', () {
    test('encodes a Content-Length header and decodes split chunks', () {
      final message = {'jsonrpc': '2.0', 'id': 1, 'method': 'initialize'};
      final bytes = encodeLspMessage(message);
      final header = latin1.decode(bytes.sublist(0, 30));
      expect(header, startsWith('Content-Length: '));
      expect(header, contains('\r\n\r\n'));

      final framer = LspFramer();
      // Split inside the header, then inside the body.
      expect(framer.add(bytes.sublist(0, 5)), isEmpty);
      expect(framer.add(bytes.sublist(5, 20)), isEmpty);
      final tail = bytes.sublist(20);
      final firstHalf = tail.sublist(0, tail.length ~/ 2);
      final secondHalf = tail.sublist(tail.length ~/ 2);
      expect(framer.add(firstHalf), isEmpty);
      final decoded = framer.add(secondHalf);
      expect(decoded, hasLength(1));
      expect(decoded.single['method'], 'initialize');
      expect(decoded.single['id'], 1);
    });

    test('yields several messages from one chunk and skips bad headers', () {
      final first = encodeLspMessage({'jsonrpc': '2.0', 'id': 1});
      final second = encodeLspMessage({
        'jsonrpc': '2.0',
        'method': 'textDocument/publishDiagnostics',
      });
      final framer = LspFramer();
      final decoded = framer.add([...first, ...second]);
      expect(decoded, hasLength(2));
      expect(decoded.last['method'], 'textDocument/publishDiagnostics');

      final junk = latin1.encode('X-Unknown: 3\r\n\r\n');
      final afterJunk = framer.add([...junk, ...first]);
      expect(afterJunk, hasLength(1));
      expect(afterJunk.single['id'], 1);
    });
  });

  group('positions and edits', () {
    const text = 'int main() {\n  return 0;\n}\n';

    test('offsets and positions round-trip', () {
      for (var offset = 0; offset <= text.length; offset++) {
        final position = positionOfOffset(text, offset);
        expect(offsetOfPosition(text, position), offset);
      }
      expect(offsetOfPosition(text, const LspPosition(1, 2)), 15);
      expect(offsetOfPosition(text, const LspPosition(99, 0)), text.length);
      expect(
        offsetOfPosition(text, const LspPosition(1, 999)),
        text.indexOf('\n', 13),
      );
    });

    test('edits apply back to front and overlapping edits are dropped', () {
      final formatted = applyTextEdits(text, [
        const LspTextEdit(
          range: LspRange(LspPosition(1, 0), LspPosition(1, 2)),
          newText: '    ',
        ),
        const LspTextEdit(
          range: LspRange(LspPosition(2, 0), LspPosition(2, 1)),
          newText: '',
        ),
      ]);
      expect(formatted, 'int main() {\n    return 0;\n\n');
    });

    test('later edits do not shift earlier positions', () {
      const multi = 'a\nb\nc\n';
      final result = applyTextEdits(multi, [
        const LspTextEdit(
          range: LspRange(LspPosition(2, 0), LspPosition(2, 1)),
          newText: 'C',
        ),
        const LspTextEdit(
          range: LspRange(LspPosition(0, 0), LspPosition(0, 1)),
          newText: 'A',
        ),
      ]);
      expect(result, 'A\nb\nC\n');
    });

    test('paths map to file URIs and back', () {
      final uri = pathToUri('/work/proj', 'lib/a b.dart');
      expect(uri, startsWith('file://'));
      expect(uri, contains('lib/a%20b.dart'));
      expect(uriToPath('/work/proj', uri), 'lib/a b.dart');
      expect(uriToPath('/work/proj', 'file:///other/place.dart'), isNull);
      expect(uriToPath('/work/proj', 'untitled:Untitled-1'), isNull);
      expect(
        workspaceRelativePath('/work/proj', '/work/proj/lib/a.dart'),
        'lib/a.dart',
      );
      expect(
        workspaceRelativePath('/work/proj', '/work/elsewhere/a.dart'),
        isNull,
      );
    });
  });

  group('configuration', () {
    test('suffix matching, language ids and JSON parsing', () {
      const config = LspServerConfig(
        name: 'dart',
        command: 'dart',
        extensions: ['.dart'],
        languageIds: {'.dart': 'dart'},
      );
      expect(config.handles('lib/main.dart'), isTrue);
      expect(config.handles('lib/main.ts'), isFalse);
      expect(config.languageIdFor('lib/main.dart'), 'dart');

      const ts = LspServerConfig(
        name: 'ts',
        command: 'ts-ls',
        extensions: ['.tsx'],
        languageIds: {'.tsx': 'typescriptreact'},
      );
      expect(ts.handles('src/App.TSX'), isTrue);
      expect(ts.languageIdFor('src/App.tsx'), 'typescriptreact');

      final parsed = LspServerConfig.fromJson({
        'name': 'python',
        'command': 'pyright-langserver',
        'args': ['--stdio'],
        'extensions': ['.PY'],
        'languageIds': {'.py': 'python'},
        'initializationOptions': {
          'python': {'analysis': 'strict'},
        },
        'enabled': false,
      });
      expect(parsed.args, ['--stdio']);
      expect(parsed.extensions, ['.py']);
      expect(parsed.handles('a.py'), isTrue);
      expect(parsed.enabled, isFalse);
      expect(parsed.isValid, isFalse);
      expect(parsed.initializationOptions['python'], isNotNull);
    });

    test(
      'loadConfigs prefers .antigravity/lsp.json and validates entries',
      () async {
        final dir = await Directory.systemTemp.createTemp('lsp-config');
        expect(await LspManager.loadConfigs(dir.path), kDefaultLspServers);

        await Directory('${dir.path}/.antigravity').create(recursive: true);
        await File('${dir.path}/.antigravity/lsp.json').writeAsString(
          jsonEncode({
            'servers': [
              {
                'name': 'custom',
                'command': 'my-ls',
                'extensions': ['.foo'],
              },
              {'name': 'broken', 'command': ''},
            ],
          }),
        );
        final configs = await LspManager.loadConfigs(dir.path);
        expect(configs.map((c) => c.name), ['custom']);
        await dir.delete(recursive: true);
      },
    );
  });

  test('install hints are actionable and never run anything', () {
    expect(lspInstallHint('gopls'), contains('go install'));
    expect(lspInstallHint('pyright'), contains('npm install'));
    expect(lspInstallHint('dart'), contains('Flutter'));
    expect(lspInstallHint('unknown-ls'), contains('lsp.json'));
  });

  group('client', () {
    test(
      'starts a server, publishes diagnostics and serves every feature',
      () async {
        final dir = await Directory.systemTemp.createTemp('lsp-client');
        const path = 'lib/a.dart';
        await Directory('${dir.path}/lib').create(recursive: true);
        await File('${dir.path}/$path').writeAsString('int main() {}\n');

        final manager = LspManager(
          servers: [
            LspServerConfig(
              name: 'fake',
              command: _dartExecutable,
              args: [
                '${Directory.current.path}/test/fixtures/fake_lsp_server.dart',
              ],
              extensions: ['.dart'],
            ),
          ],
        )..workspace = dir.path;
        final seen = <String>[];
        manager.onDiagnostics = seen.add;

        const source =
            'void main() {\n  // TODO: write this\n  int x = ERROR;\n}\n';
        await manager.open(path, source);

        final deadline = DateTime.now().add(const Duration(seconds: 20));
        while (DateTime.now().isBefore(deadline) &&
            manager.diagnosticsFor(path).length < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }

        final diagnostics = manager.diagnosticsFor(path);
        expect(diagnostics, hasLength(2));
        expect(diagnostics.where((d) => d.isError).single.line, 3);
        expect(diagnostics.where((d) => d.isError).single.column, 11);
        expect(
          diagnostics
              .firstWhere((d) => d.severity == LspSeverity.warning)
              .message,
          contains('TODO'),
        );
        expect(seen, contains(path));
        expect(manager.errorCount, 1);
        expect(manager.warningCount, 1);

        // Changes republish diagnostics for the new text.
        await manager.change(path, '// clean\n');
        final clean = await manager.diagnose('lib/b.dart', '// clean\n');
        expect(clean, isEmpty);
        expect(manager.runningServers, ['fake']);

        final afterEdit = await manager.diagnose(path, source);
        expect(formatDiagnosticsReport(path, afterEdit), contains('1 error'));
        expect(formatDiagnosticsReport(path, afterEdit), contains('1 warning'));
        expect(formatDiagnosticsReport(path, const []), isEmpty);

        final completions = await manager.completions(
          path,
          source.length,
          source,
        );
        expect(completions.server, 'fake');
        expect(completions.items.map((c) => c.label), contains('alpha'));
        expect(completions.items.first.text, 'alpha()');

        final hover = await manager.hover(path, 0, source);
        expect(hover, 'hover for a.dart');

        final definitions = await manager.definition(path, 0, source);
        expect(definitions, hasLength(1));
        expect(uriToPath(dir.path, definitions.single.uri), path);
        expect(definitions.single.range.start.line, 1);

        final symbols = await manager.symbols(path, source);
        expect(symbols, contains('main'));
        expect(symbols, contains('  helper'));

        final symbolList = await manager.symbolsFor(path, source);
        expect(symbolList.map((s) => s.name), ['main', 'helper']);
        expect(symbolList.first.depth, 0);
        expect(symbolList.last.depth, 1);
        expect(symbolList.last.line, 3);

        final references = await manager.references(path, 0, source);
        expect(references, hasLength(2));
        expect(references.last.range.start.line, 2);

        final rename = await manager.rename(path, 5, source, 'entry');
        expect(rename.error, isEmpty);
        expect(rename.edit.paths, ['lib/a.dart', 'lib/b.dart']);
        expect(rename.edit.editCount, 2);
        expect(
          rename.edit.applyTo(path, 'void main() {\n  int x = ERROR;\n}\n'),
          'void entry() {\n  int x = ERROR;\n}\n',
        );
        expect(rename.edit.applyTo('lib/b.dart', 'a\nmain\n'), 'a\nentry\n');

        final actions = await manager.codeActions(path, 0, source);
        expect(actions.error, isEmpty);
        expect(actions.actions.map((a) => a.title), [
          'Convert to var',
          'Organize imports',
        ]);
        final preferred = actions.actions.first;
        expect(preferred.preferred, isTrue);
        expect(preferred.hasEdit, isTrue);
        expect(preferred.kind, 'refactor.rewrite');
        expect(preferred.edit.paths, [path]);
        expect(preferred.edit.applyTo(path, 'int x = 1;\n'), 'var x = 1;\n');
        final command = actions.actions.last;
        expect(command.hasEdit, isFalse);
        expect(command.commandId, 'fake.organize');
        expect(command.commandArguments, isEmpty);
        expect(
          await manager.executeCommand(path, command.commandId, const []),
          isEmpty,
        );

        final formatted = await manager.format(
          path,
          'void main() {\n\treturn;\n}\n',
          tabSize: 4,
        );
        expect(formatted, 'void main() {\n    return;\n}\n');

        await manager.close(path);
        expect(manager.diagnosticsFor(path), isEmpty);
        await manager.dispose();
        // On Windows the fake server process can release its temp-dir handles a
        // few milliseconds after exit; retry briefly instead of flaking.
        for (var attempt = 0; attempt < 10; attempt++) {
          try {
            await dir.delete(recursive: true);
            break;
          } catch (_) {
            if (attempt == 9) rethrow;
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        }
      },
    );

    test(
      'a crashed server restarts once, then stays down until restart',
      () async {
        final dir = await Directory.systemTemp.createTemp('lsp-crash');
        await Directory('${dir.path}/lib').create(recursive: true);
        final manager = LspManager(
          servers: [
            LspServerConfig(
              name: 'crash',
              command: _dartExecutable,
              args: [
                '${Directory.current.path}/test/fixtures/crashing_lsp_server.dart',
              ],
              extensions: ['.dart'],
            ),
          ],
        )..workspace = dir.path;
        final exits = <String>[];
        manager.onServerExit = (server, reason) =>
            exits.add('$server: $reason');

        await manager.open('lib/a.dart', 'int x;\n');
        final first = DateTime.now().add(const Duration(seconds: 20));
        while (DateTime.now().isBefore(first) &&
            manager.crashCountFor('crash') < 1) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(manager.crashCountFor('crash'), 1);
        expect(exits.single, contains('crash:'));
        expect(
          manager.isBlocked('crash'),
          isFalse,
          reason: 'the first crash gets one lazy restart',
        );

        // The next request starts the replacement, which crashes again.
        await manager.change('lib/a.dart', 'int y;\n');
        final second = DateTime.now().add(const Duration(seconds: 20));
        while (DateTime.now().isBefore(second) &&
            manager.crashCountFor('crash') < 2) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(manager.crashCountFor('crash'), 2);
        expect(manager.isBlocked('crash'), isTrue);
        expect(manager.failureFor('crash'), contains('Restart servers'));
        expect(await manager.clientFor('lib/a.dart'), isNull);

        await manager.dispose();
        await dir.delete(recursive: true);
      },
    );

    test('a missing binary is reported instead of throwing', () async {
      final manager = LspManager(
        servers: const [
          LspServerConfig(
            name: 'absent',
            command: 'definitely-not-a-language-server',
            extensions: ['.zz'],
          ),
        ],
      )..workspace = Directory.systemTemp.path;

      expect(await manager.clientFor('a.zz'), isNull);
      expect(manager.failureFor('absent'), contains('Could not start'));
      expect(manager.runningServers, isEmpty);
      await manager.dispose();
    });

    test('files no server claims are left alone', () async {
      final manager = LspManager(
        servers: const [
          LspServerConfig(name: 'dart', command: 'dart', extensions: ['.dart']),
        ],
      )..workspace = Directory.systemTemp.path;
      expect(manager.configFor('notes.txt'), isNull);
      expect(await manager.clientFor('notes.txt'), isNull);
      expect(
        await manager.completions('notes.txt', 0, ''),
        isA<LspCompletionResult>(),
      );
      expect(await manager.format('notes.txt', 'x'), isNull);
      await manager.dispose();
    });
  });
}

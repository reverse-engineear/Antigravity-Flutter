import 'dart:io';

import 'package:antigravity_flutter/core/backend/backend_models.dart';
import 'package:antigravity_flutter/core/backend/backend_providers.dart';
import 'package:antigravity_flutter/core/backend/rust_backend_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeBackend implements AgentBackend {
  bool failSearch = false;

  @override
  Future<RustBackendInfo> info() async => const RustBackendInfo(
    name: 'fake',
    version: '1.2.3',
    protocol: 1,
    platform: 'test',
    arch: 'x64',
    methods: ['fs.search'],
  );

  @override
  Future<String> resolvePath({
    required String root,
    required String path,
  }) async => '$root/$path';

  @override
  Future<BackendReadResult> readFile({
    required String root,
    required String path,
    int? maxBytes,
    int? offset,
  }) async => BackendReadResult(path: path, content: 'fake');

  @override
  Future<BackendWriteResult> writeFile({
    required String root,
    required String path,
    required String content,
  }) async => BackendWriteResult(path: path, bytes: content.length);

  @override
  Future<BackendEditResult> editFile({
    required String root,
    required String path,
    required String oldText,
    required String newText,
    bool replaceAll = false,
  }) async => BackendEditResult(path: path, changed: true, replacements: 1);

  @override
  Future<BackendListResult> listDirectory({
    required String root,
    String path = '',
    int? limit,
  }) async => const BackendListResult();

  @override
  Future<BackendSearchResult> search({
    required String root,
    required String query,
    bool regex = false,
    bool caseSensitive = false,
    List<String>? include,
    int? maxResults,
    String path = '',
  }) async {
    if (failSearch) {
      throw const BackendRpcException(
        code: -32001,
        kind: 'outside_workspace',
        message: 'nope',
      );
    }
    return BackendSearchResult(
      count: 1,
      matches: [
        BackendSearchMatch(
          path: 'lib/a.dart',
          line: 3,
          column: 2,
          preview: query,
        ),
      ],
    );
  }

  @override
  Future<BackendCommandResult> runCommand({
    required String root,
    required String command,
    String cwd = '',
    int timeoutMs = 120000,
    String? shell,
    Map<String, String>? env,
  }) async => const BackendCommandResult(exitCode: 0, stdout: 'ok');

  @override
  Future<void> close() async {}
}

void main() {
  test('Freezed backend models round-trip JSON', () {
    final info = RustBackendInfo.fromJson({
      'name': 'antigravity-backend',
      'version': '0.1.0',
      'protocol': 1,
      'platform': 'windows',
      'arch': 'x86_64',
      'methods': ['fs.read'],
    });
    expect(info.name, 'antigravity-backend');
    expect(info.methods, ['fs.read']);
    final copy = info.copyWith(version: '0.2.0');
    expect(copy.version, '0.2.0');
    expect(info.version, '0.1.0');
  });

  test(
    'Riverpod controllers expose immutable status and search states',
    () async {
      final fake = _FakeBackend();
      final container = ProviderContainer(
        overrides: [
          agentBackendProvider.overrideWithValue(fake),
          rustBackendExecutableProvider.overrideWithValue('fake-backend'),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(backendStatusProvider).phase, BackendPhase.stopped);
      await container.read(backendStatusProvider.notifier).probe();
      final ready = container.read(backendStatusProvider);
      expect(ready.phase, BackendPhase.ready);
      expect(ready.info?.version, '1.2.3');
      expect(ready.executable, 'fake-backend');

      await container
          .read(workspaceSearchProvider.notifier)
          .search(root: '/work', query: 'needle');
      final found = container.read(workspaceSearchProvider);
      expect(found.loading, isFalse);
      expect(found.searched, isTrue);
      expect(found.matches.single.path, 'lib/a.dart');

      fake.failSearch = true;
      await container
          .read(workspaceSearchProvider.notifier)
          .search(root: '/work', query: 'bad');
      expect(container.read(workspaceSearchProvider).error, contains('nope'));
    },
  );

  final executable = RustBackendClient.discoverExecutable();

  test(
    'Rust backend sidecar handles workspace, search, edit and commands',
    () async {
      final dir = Directory.systemTemp.createTempSync('agy-rust-backend-');
      final client = RustBackendClient(executablePath: executable);
      addTearDown(() async {
        await client.close();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final info = await client.info();
      expect(info.name, 'antigravity-backend');
      expect(info.protocol, 1);
      expect(info.methods, contains('fs.search'));

      final written = await client.writeFile(
        root: dir.path,
        path: 'src/main.dart',
        content: 'void main() {\n  print("old");\n}\n',
      );
      expect(written.created, isTrue);
      final read = await client.readFile(root: dir.path, path: 'src/main.dart');
      expect(read.content, contains('print("old")'));

      final edited = await client.editFile(
        root: dir.path,
        path: 'src/main.dart',
        oldText: 'old',
        newText: 'new',
      );
      expect(edited.changed, isTrue);
      expect(edited.replacements, 1);
      expect(edited.diff, contains('+ '));

      final listed = await client.listDirectory(root: dir.path);
      expect(listed.entries.single.name, 'src');
      expect(listed.entries.single.isDir, isTrue);

      final found = await client.search(
        root: dir.path,
        query: 'print',
        regex: true,
      );
      expect(found.matches.single.path, 'src/main.dart');
      expect(found.matches.single.line, 2);

      final command = await client.runCommand(
        root: dir.path,
        command: Platform.isWindows ? 'echo rust-ok' : 'echo rust-ok',
      );
      expect(command.exitCode, 0);
      expect(command.timedOut, isFalse);
      expect(command.stdout, contains('rust-ok'));

      await expectLater(
        () => client.readFile(root: dir.path, path: '../../outside.txt'),
        throwsA(
          isA<BackendRpcException>().having(
            (error) => error.kind,
            'kind',
            anyOf('outside_workspace', 'not_found'),
          ),
        ),
      );
    },
    skip: executable == null ? 'Rust backend binary not built' : false,
  );
}

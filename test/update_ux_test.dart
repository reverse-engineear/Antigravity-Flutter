import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/services/update_installer.dart';
import 'package:antigravity_flutter/core/services/updates.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/hub/hub_settings.dart';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// UX-09: channel selection, a progress-reporting download, and an install that
/// goes through the bundle's own versioned installer so a failed start can be
/// rolled back.
void main() {
  late Directory dir;

  // The in-app updater extracts a release tarball and runs its POSIX
  // `install.sh` with a POSIX prefix; Windows installers are not supported.
  final posixInstallerSkip = Platform.isWindows
      ? 'The in-app updater installs a POSIX install.sh bundle.'
      : null;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-update-');
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  Map<String, dynamic> manifest({
    String version = '9.9.9',
    String url = 'https://example.com/app.tar.gz',
    String sha256 = '',
    String notes = '',
    String? channel,
  }) => {
    'version': version,
    'url': url,
    'sha256': sha256,
    'signature': '',
    'notes': notes,
    if (channel != null) 'channel': channel,
  };

  List<int> bundle({
    String installScript =
        '#!/usr/bin/env bash\n'
        'set -e\n'
        'prefix=""\n'
        'while [ \$# -gt 0 ]; do\n'
        '  case "\$1" in --prefix) prefix="\$2"; shift 2 ;; *) shift ;; esac\n'
        'done\n'
        'mkdir -p "\$prefix"\n'
        'echo installed > "\$prefix/INSTALLED"\n',
    List<String> extra = const [],
  }) {
    final archive = Archive();
    void add(String name, String content, {int mode = 0x1a4}) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes)..mode = mode);
    }

    add('antigravity-1.2.3-linux-x64/install.sh', installScript, mode: 0x1ed);
    add(
      'antigravity-1.2.3-linux-x64/antigravity_flutter',
      '#!/bin/sh\n',
      mode: 0x1ed,
    );
    add('antigravity-1.2.3-linux-x64/VERSION', '1.2.3\n');
    for (final name in extra) {
      add(name, 'x');
    }
    return GZipEncoder().encode(TarEncoder().encode(archive))!;
  }

  group('channels', () {
    test('a channels manifest selects the requested channel', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'channels': {
              'stable': manifest(version: '1.0.0'),
              'beta': manifest(version: '1.1.0-beta', notes: 'preview'),
            },
          }),
          200,
        );
      });
      final service = UpdateService(client: client);
      final stable = await service.check(
        'https://example.com/latest.json',
        '0.9.0',
      );
      final beta = await service.check(
        'https://example.com/latest.json',
        '0.9.0',
        channel: 'beta',
      );
      expect(stable!.version, '1.0.0');
      expect(beta!.version, '1.1.0-beta');
      expect(beta.notes, 'preview');
    });

    test('a missing channel is an error, not "up to date"', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'channels': {'beta': manifest(version: '2.0.0')},
          }),
          200,
        );
      });
      await expectLater(
        UpdateService(
          client: client,
        ).check('https://example.com/latest.json', '0.9.0'),
        throwsA(
          isA<StateError>().having(
            (e) => '$e',
            'message',
            contains('no "stable" channel'),
          ),
        ),
      );
    });

    test('a flat manifest scoped to beta is not offered to stable', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode(manifest(version: '2.0.0', channel: 'beta')),
          200,
        );
      });
      final service = UpdateService(client: client);
      expect(
        await service.check('https://example.com/latest.json', '0.9.0'),
        isNull,
      );
      expect(
        (await service.check(
          'https://example.com/latest.json',
          '0.9.0',
          channel: 'beta',
        ))!.version,
        '2.0.0',
      );
    });
  });

  group('download', () {
    test('reports byte progress and writes every chunk', () async {
      final bytes = List<int>.generate(64 * 1024, (i) => i % 251);
      final client = MockClient.streaming((request, body) async {
        final chunks = <List<int>>[
          bytes.sublist(0, 16 * 1024),
          bytes.sublist(16 * 1024, 48 * 1024),
          bytes.sublist(48 * 1024),
        ];
        return http.StreamedResponse(
          Stream.fromIterable(chunks),
          200,
          contentLength: bytes.length,
        );
      });
      final seen = <UpdateProgress>[];
      final path = await UpdateService(client: client).download(
        UpdateInfo(
          '9.9.9',
          'https://example.com/app.tar.gz',
          sha256: sha256Hex(bytes),
        ),
        '${dir.path}/update/app.tar.gz',
        onProgress: seen.add,
      );
      expect(seen.length, greaterThanOrEqualTo(3));
      expect(seen.first.received, 16 * 1024);
      expect(seen.last.received, bytes.length);
      expect(seen.last.fraction, 1.0);
      expect(seen.last.label, '64 KiB of 64 KiB');
      expect(File(path).readAsBytesSync(), bytes);
    });

    test('cancelling stops the stream and removes the partial file', () async {
      final client = MockClient.streaming((request, body) async {
        return http.StreamedResponse(
          Stream.fromIterable([
            List<int>.filled(1024, 1),
            List<int>.filled(1024, 2),
          ]),
          200,
          contentLength: 2048,
        );
      });
      final cancel = UpdateCancellation();
      final target = '${dir.path}/update/cancel.tar.gz';
      await expectLater(
        UpdateService(client: client).download(
          const UpdateInfo(
            '9.9.9',
            'https://example.com/app.tar.gz',
            sha256: 'x',
          ),
          target,
          cancel: cancel,
          onProgress: (_) => cancel.cancel(),
        ),
        throwsA(isA<UpdateCancelled>()),
      );
      expect(File(target).existsSync(), isFalse);
    });

    test(
      'a manifest without sha256 is refused before any bytes move',
      () async {
        var requests = 0;
        final client = MockClient.streaming((request, body) async {
          requests++;
          return http.StreamedResponse(Stream<List<int>>.empty(), 200);
        });
        await expectLater(
          UpdateService(client: client).download(
            const UpdateInfo('9.9.9', 'https://example.com/app.tar.gz'),
            '${dir.path}/update/no-checksum.tar.gz',
          ),
          throwsA(
            isA<StateError>().having(
              (e) => '$e',
              'message',
              contains('no sha256'),
            ),
          ),
        );
        expect(requests, 0);
      },
    );
  });

  group('installer', () {
    test('extracts the bundle and runs install.sh with the prefix', () async {
      final tarball = '${dir.path}/update.tar.gz';
      File(tarball).writeAsBytesSync(bundle());
      final prefix = '${dir.path}/prefix';
      final result = await UpdateInstaller().install(
        tarball: tarball,
        prefix: prefix,
      );
      expect(result.ok, isTrue, reason: result.detail);
      expect(File('$prefix/INSTALLED').readAsStringSync().trim(), 'installed');
      expect(result.detail, contains('Installed'));
    }, skip: posixInstallerSkip);

    test('an unsafe path aborts without writing outside staging', () async {
      final tarball = '${dir.path}/evil.tar.gz';
      File(tarball).writeAsBytesSync(bundle(extra: ['../escape.txt']));
      final result = await UpdateInstaller().install(
        tarball: tarball,
        prefix: '${dir.path}/prefix',
      );
      expect(result.ok, isFalse);
      expect(result.detail, contains('unsafe path'));
      expect(File('${dir.path}/escape.txt').existsSync(), isFalse);
    }, skip: posixInstallerSkip);

    test('a failing install.sh is reported', () async {
      final tarball = '${dir.path}/fail.tar.gz';
      File(tarball).writeAsBytesSync(
        bundle(installScript: '#!/usr/bin/env bash\nexit 4\n'),
      );
      final result = await UpdateInstaller().install(
        tarball: tarball,
        prefix: '${dir.path}/prefix',
      );
      expect(result.ok, isFalse);
      expect(result.detail, contains('exited 4'));
    }, skip: posixInstallerSkip);

    test('infers the prefix for versioned, legacy and development builds', () {
      final versioned = '${dir.path}/opt/versions/1.2.3';
      Directory(versioned).createSync(recursive: true);
      File('$versioned/antigravity_flutter').writeAsStringSync('');
      expect(
        UpdateInstaller.inferPrefix('$versioned/antigravity_flutter'),
        '${dir.path}/opt',
      );

      final legacy = '${dir.path}/legacy';
      Directory('$legacy/bin').createSync(recursive: true);
      File('$legacy/VERSION').writeAsStringSync('1.0.0\n');
      File('$legacy/antigravity_flutter').writeAsStringSync('');
      expect(
        UpdateInstaller.inferPrefix('$legacy/antigravity_flutter'),
        legacy,
      );

      final dev = '${dir.path}/build/linux/x64/release/bundle';
      Directory(dev).createSync(recursive: true);
      File('$dev/antigravity_flutter').writeAsStringSync('');
      expect(UpdateInstaller.inferPrefix('$dev/antigravity_flutter'), isNull);
    });
  });

  group('AppState lifecycle', () {
    late Storage storage;
    late AppState state;

    AppState makeState({
      UpdateService? service,
      String? Function()? installPrefix,
    }) {
      storage = Storage(directory: dir, enforcePermissions: false);
      return AppState(
        SettingsStore(storage),
        ConversationStore(storage),
        updateService: service,
        installPrefix: installPrefix,
      );
    }

    tearDown(() => state.dispose());

    test(
      'check, download, verify and install move through every phase',
      () async {
        final tarball = bundle();
        final client = MockClient((request) async {
          if (request.url.path.endsWith('.json')) {
            return http.Response(
              jsonEncode(manifest(sha256: sha256Hex(tarball))),
              200,
            );
          }
          return http.Response.bytes(tarball, 200);
        });
        final prefix = '${dir.path}/prefix';
        state = makeState(
          service: UpdateService(client: client),
          installPrefix: () => prefix,
        );
        state.settings.updateManifestUrl = 'https://example.com/latest.json';

        await state.checkForUpdates();
        expect(state.updatePhase, UpdatePhase.available);
        expect(state.availableUpdate!.version, '9.9.9');

        await state.downloadUpdate();
        expect(state.updatePhase, UpdatePhase.ready, reason: state.updateError);
        expect(state.updateProgress.received, tarball.length);

        await state.installUpdate();
        expect(
          state.updatePhase,
          UpdatePhase.restart,
          reason: state.updateError,
        );
        expect(File('$prefix/INSTALLED').existsSync(), isTrue);
        expect(state.updateStatus, contains('Quit and reopen'));

        state.dismissUpdate();
        expect(state.updatePhase, UpdatePhase.idle);
        expect(state.availableUpdate, isNull);
      },
      skip: posixInstallerSkip,
    );

    test(
      'a development build refuses to install instead of guessing',
      () async {
        final tarball = bundle();
        state = makeState(
          service: UpdateService(
            client: MockClient((request) async {
              if (request.url.path.endsWith('.json')) {
                return http.Response(
                  jsonEncode(manifest(sha256: sha256Hex(tarball))),
                  200,
                );
              }
              return http.Response.bytes(tarball, 200);
            }),
          ),
          installPrefix: () => null,
        );
        state.settings.updateManifestUrl = 'https://example.com/latest.json';
        await state.checkForUpdates();
        expect(state.updatePhase, UpdatePhase.available);
        await state.downloadUpdate();
        expect(state.updatePhase, UpdatePhase.ready, reason: state.updateError);
        await state.installUpdate();
        expect(state.updatePhase, UpdatePhase.failed);
        expect(state.updateError, contains('not an installed bundle'));
      },
    );

    test('channel changes are persisted and reset the result', () async {
      state = makeState();
      await state.init();
      state.settings.updateManifestUrl = 'https://example.com/latest.json';
      state.setUpdateChannel('beta');
      expect(state.updateChannel, 'beta');
      expect(state.updatePhase, UpdatePhase.idle);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final reloaded = SettingsStore(storage);
      await reloaded.load();
      expect(reloaded.settings.updateChannel, 'beta');

      state.setUpdateChannel('nonsense');
      expect(state.updateChannel, 'beta');
    });

    test('a missing manifest URL is an actionable failure', () async {
      state = makeState();
      await state.checkForUpdates();
      expect(state.updatePhase, UpdatePhase.failed);
      expect(state.updateError, contains('manifest URL'));
    });
  });

  testWidgets('the Updates card shows the channel, version and Download', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(
      SettingsStore(storage),
      ConversationStore(storage),
      updateService: UpdateService(
        client: MockClient((request) async {
          return http.Response(
            jsonEncode(manifest(version: '9.9.9', notes: 'Preview build')),
            200,
          );
        }),
      ),
    );
    addTearDown(state.dispose);
    state.settings.updateManifestUrl = 'https://example.com/latest.json';
    await tester.runAsync(state.checkForUpdates);
    expect(state.updatePhase, UpdatePhase.available);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HubSettingsModal(state: state, onClose: () {}, initialTab: 1),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Update channel'), findsOneWidget);
    expect(find.text('Stable'), findsOneWidget);
    expect(find.text('Version 9.9.9'), findsOneWidget);
    expect(find.text('Preview build'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
  });

  test('the channel survives a JSON round trip and defaults to stable', () {
    final settings = AppSettings(updateChannel: 'beta');
    final encoded =
        jsonDecode(jsonEncode(settings.toJson())) as Map<String, dynamic>;
    expect(AppSettings.fromJson(encoded).updateChannel, 'beta');
    expect(AppSettings.fromJson(const {}).updateChannel, 'stable');
    expect(
      AppSettings.fromJson(const {'updateChannel': 'weird'}).updateChannel,
      'stable',
    );
  });
}

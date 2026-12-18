import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/updates.dart';

/// UX-09 runtime evidence: a real loopback HTTP server, a real socket and the
/// real streamed download path. Kept out of `update_ux_test.dart` because that
/// suite also has widget tests, and the Flutter test binding makes every
/// HttpClient return 400.
void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-update-http-');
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
  }) => {
    'version': version,
    'url': url,
    'sha256': sha256,
    'signature': '',
    'notes': notes,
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

  test(
    'a real loopback HTTP download streams, verifies and reports progress',
    () async {
      final tarball = bundle();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final response = request.response;
        if (request.uri.path.endsWith('.json')) {
          response.headers.contentType = ContentType.json;
          response.write(
            jsonEncode(
              manifest(
                url: 'http://127.0.0.1:${server.port}/app.tar.gz',
                sha256: sha256Hex(tarball),
              ),
            ),
          );
        } else {
          response.headers.contentLength = tarball.length;
          final half = tarball.length ~/ 2;
          response.add(tarball.sublist(0, half));
          await response.flush();
          response.add(tarball.sublist(half));
        }
        await response.close();
      });
      final service = UpdateService();
      final info = await service.check(
        'http://127.0.0.1:${server.port}/latest.json',
        '0.9.0',
      );
      expect(info, isNotNull);
      final seen = <UpdateProgress>[];
      final path = await service.download(
        info!,
        '${dir.path}/loopback/app.tar.gz',
        onProgress: seen.add,
      );
      expect(seen.length, greaterThanOrEqualTo(2));
      expect(seen.last.received, tarball.length);
      expect(File(path).readAsBytesSync(), tarball);
      await server.close(force: true);
    },
  );
}

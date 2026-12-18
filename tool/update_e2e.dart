/// Drives the real update pipeline for the end-to-end update test:
/// check manifest → streamed download → checksum + signature verification →
/// run the bundle's own install.sh into the prefix.
///
///   dart run tool/update_e2e.dart \
///     --manifest http://127.0.0.1:PORT/manifest.json \
///     --current 0.9.0 --prefix /path/to/prefix --public-key /tmp/public.pem
///
/// Exit codes: 0 installed, 3 verification rejected, 1 other failure, 2 usage.
library;

import 'dart:io';

import 'package:antigravity_flutter/core/services/update_installer.dart';
import 'package:antigravity_flutter/core/services/updates.dart';

Future<void> main(List<String> argv) async {
  exitCode = await _run(argv);
}

Future<int> _run(List<String> argv) async {
  var manifest = '';
  var current = '';
  var prefix = '';
  var publicKeyPath = '';
  for (var i = 0; i < argv.length; i++) {
    String next() => i + 1 < argv.length ? argv[++i] : '';
    switch (argv[i]) {
      case '--manifest':
        manifest = next();
      case '--current':
        current = next();
      case '--prefix':
        prefix = next();
      case '--public-key':
        publicKeyPath = next();
    }
  }
  if (manifest.isEmpty ||
      current.isEmpty ||
      prefix.isEmpty ||
      publicKeyPath.isEmpty) {
    stderr.writeln(
      'usage: dart run tool/update_e2e.dart --manifest URL --current VERSION '
      '--prefix DIR --public-key FILE',
    );
    return 2;
  }
  final publicKey = File(publicKeyPath);
  if (!publicKey.existsSync()) {
    stderr.writeln('No public key file at $publicKeyPath');
    return 2;
  }
  final service = UpdateService();
  stdout.writeln('checking $manifest for $current');
  final info = await service.check(manifest, current);
  if (info == null) {
    stderr.writeln('No update offered for $current.');
    return 1;
  }
  stdout.writeln('offered ${info.version}: ${info.url}');
  final dir = await Directory.systemTemp.createTemp('agy-update-e2e-');
  try {
    String path;
    try {
      path = await service.download(
        info,
        '${dir.path}/artifact.tar.gz',
        publicKeyPem: publicKey.readAsStringSync(),
        onProgress: (progress) {
          if (progress.received == progress.total) {
            stdout.writeln('downloaded ${progress.received} bytes');
          }
        },
      );
    } on StateError catch (error) {
      stdout.writeln('REJECTED: $error');
      return 3;
    }
    stdout.writeln('verified checksum and signature');
    final installed = await UpdateInstaller().install(
      tarball: path,
      prefix: prefix,
    );
    stdout.writeln(installed.detail);
    if (!installed.ok) return 1;
    stdout.writeln('installed ${info.version}');
    return 0;
  } finally {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  }
}

import 'dart:io';

import 'package:antigravity_flutter/core/services/secrets.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Rotation must move every value to the new key without a window where the
/// only copy is unreadable. The backup key is what makes a crash between the
/// two renames recoverable.
Future<bool> _hasOpenssl() async {
  try {
    return (await Process.run('openssl', ['version'])).exitCode == 0;
  } catch (_) {
    return false;
  }
}

void main() {
  late Directory dir;
  late Storage storage;
  late FileSecretBackend backend;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('agy-key-');
    storage = Storage(directory: dir, enforcePermissions: false);
    backend = FileSecretBackend(storage, useOpenssl: true);
  });

  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('values survive a key rotation', () async {
    if (!await _hasOpenssl()) return;
    expect(await backend.write('a', 'first-secret'), isTrue);
    expect(await backend.write('b', 'second-secret'), isTrue);
    final before = File('${dir.path}/secrets.key').readAsStringSync();

    expect(await backend.rotateKey(), isTrue);

    expect(await backend.read('a'), 'first-secret');
    expect(await backend.read('b'), 'second-secret');
    final after = File('${dir.path}/secrets.key').readAsStringSync();
    expect(after, isNot(before));
    expect(File('${dir.path}/secrets.key.bak').existsSync(), isTrue);
    // The raw file must not contain either plaintext value.
    final raw = File('${dir.path}/secrets.json').readAsStringSync();
    expect(raw, isNot(contains('first-secret')));
    expect(raw, isNot(contains('second-secret')));
  });

  test('a crash between the two renames remains recoverable', () async {
    if (!await _hasOpenssl()) return;
    await backend.write('a', 'keep-me');
    final oldKey = File('${dir.path}/secrets.key').readAsStringSync();
    await backend.rotateKey();
    final newKey = File('${dir.path}/secrets.key').readAsStringSync();

    // Simulate: data was renamed (encrypted with the new key), the key rename
    // did not happen. The new key is still sitting in secrets.key.new.
    File('${dir.path}/secrets.key.new').writeAsStringSync(newKey);
    File('${dir.path}/secrets.key').writeAsStringSync(oldKey);

    final recovered = FileSecretBackend(storage, useOpenssl: true);
    expect(await recovered.read('a'), 'keep-me');
  });

  test(
    'a missing key makes rotation fail instead of destroying data',
    () async {
      if (!await _hasOpenssl()) return;
      await backend.write('a', 'x');
      File('${dir.path}/secrets.key').deleteSync();
      expect(await backend.rotateKey(), isFalse);
      // The encrypted value is still on disk for a future recovery attempt.
      expect(File('${dir.path}/secrets.json').existsSync(), isTrue);
    },
  );

  test('plain file backend reports rotation as unsupported', () async {
    final plain = FileSecretBackend(storage, useOpenssl: false);
    await plain.write('a', 'x');
    expect(await plain.rotateKey(), isFalse);
  });
}

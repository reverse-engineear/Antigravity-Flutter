import 'dart:io';

import 'package:antigravity_flutter/core/services/secrets.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Windows DPAPI backend encrypts values per user and round-trips them',
    () async {
      final dir = Directory.systemTemp.createTempSync('agy-dpapi-');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final storage = Storage(directory: dir, enforcePermissions: false);
      final backend = WindowsDpapiBackend(storage);
      expect(await backend.probe(), isTrue);
      expect(await backend.write('token', 'sk-secret-value'), isTrue);
      expect(await backend.read('token'), 'sk-secret-value');

      final raw = File('${dir.path}/secrets.dpapi.json').readAsStringSync();
      expect(raw, isNot(contains('sk-secret-value')));

      // A second instance decrypts from disk.
      final reopened = WindowsDpapiBackend(storage);
      expect(await reopened.read('token'), 'sk-secret-value');

      expect(await reopened.delete('token'), isTrue);
      expect(await reopened.read('token'), isNull);
    },
    skip: !Platform.isWindows ? 'Windows DPAPI only' : false,
  );
}

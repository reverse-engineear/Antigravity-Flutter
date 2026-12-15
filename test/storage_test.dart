import 'dart:io';

import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('round-trips JSON through an explicit directory', () async {
    final dir = await Directory.systemTemp.createTemp('agy_storage');
    addTearDown(() => dir.delete(recursive: true));
    final storage = Storage(directory: dir);
    await storage.writeJson('settings.json', {'geminiApiKey': 'secret'});
    expect(
      await storage.readJson('settings.json'),
      {'geminiApiKey': 'secret'},
    );
  });

  test('API-key files are not world readable on POSIX', () async {
    final dir = await Directory.systemTemp.createTemp('agy_storage_mode');
    addTearDown(() => dir.delete(recursive: true));
    final storage = Storage(directory: dir);
    await storage.writeJson('settings.json', {'geminiApiKey': 'secret'});
    if (Platform.isWindows) return;
    final file = File('${dir.path}/settings.json');
    final mode = (await file.stat()).mode & 0x1FF;
    expect(mode, 0x180, reason: 'expected 0600, got ${mode.toRadixString(8)}');
    final dirMode = (await dir.stat()).mode & 0x1FF;
    expect(dirMode, 0x1C0,
        reason: 'expected 0700, got ${dirMode.toRadixString(8)}');
  });

  test('missing files read as null', () async {
    final dir = await Directory.systemTemp.createTemp('agy_storage_missing');
    addTearDown(() => dir.delete(recursive: true));
    expect(await Storage(directory: dir).readJson('nope.json'), isNull);
  });
}

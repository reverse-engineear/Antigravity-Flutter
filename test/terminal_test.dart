import 'dart:io';

import 'package:antigravity_flutter/core/services/terminal.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('terminal runs commands, keeps cwd and streams lines', () async {
    if (Platform.isWindows) return;
    final dir = await Directory.systemTemp.createTemp('terminal_run');
    addTearDown(() => dir.delete(recursive: true));
    final session = await TerminalSession.start(cwd: dir.path);
    addTearDown(session.close);

    final seen = <String>[];
    final subscription = session.lines.listen(seen.add);
    addTearDown(subscription.cancel);

    await session.run('pwd');
    await session.run('echo hello-terminal');

    // Wait for the shell to flush both commands. The echo of the command itself
    // starts with "$ ", so match the bare output line.
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    bool got(String text) =>
        seen.any((line) => !line.startsWith('\$ ') && line.trim() == text);
    while (DateTime.now().isBefore(deadline) &&
        !(got('hello-terminal') && got(dir.path))) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }

    expect(got('hello-terminal'), isTrue, reason: 'seen: $seen');
    expect(got(dir.path), isTrue, reason: 'seen: $seen');
    expect(session.log, contains('\$ pwd'));
    expect(session.running, isTrue);
  });
}

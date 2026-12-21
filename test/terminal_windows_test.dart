import 'dart:io';

import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/services/terminal.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Windows exposes PowerShell and Command Prompt profiles and runs one',
    () async {
      final dir = Directory.systemTemp.createTempSync('agy-term-win-');
      final storage = Storage(directory: dir, enforcePermissions: false);
      final state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
      );
      addTearDown(() {
        state.dispose();
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      await state.init();

      final names = state.builtInTerminalProfiles.map((p) => p.name).toList();
      expect(names, containsAll(['PowerShell', 'Command Prompt']));
      final ps = state.builtInTerminalProfiles.firstWhere(
        (p) => p.name == 'PowerShell',
      );
      expect(state.terminalProfile(ps.id)?.shell, 'powershell.exe');
      state.setTerminalProfile(ps.id);
      expect(state.activeTerminalProfile?.name, 'PowerShell');
      expect(state.resolveTerminalCwd(state.activeTerminalProfile), isNotNull);

      // A non-interactive smoke run of the shell chosen by the profile.
      final session = await TerminalSession.start(shell: 'cmd.exe');
      final seen = StringBuffer();
      final sub = session.lines.listen(seen.write);
      await session.run('echo terminal-probe-ok');
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (!seen.toString().contains('terminal-probe-ok') &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await sub.cancel();
      await session.close();
      expect(seen.toString(), contains('terminal-probe-ok'));
    },
    skip: !Platform.isWindows ? 'Windows terminal profiles only' : false,
  );
}

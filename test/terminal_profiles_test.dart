import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/terminal/terminal_panel.dart';

void main() {
  group('TerminalProfile', () {
    test('parses KEY=value lines and ignores noise', () {
      final env = TerminalProfile.parseEnv('''
# a comment
FOO=bar
 spaced = value
QUOTED="hello world"
SINGLE='x=y'
broken
=novalue
''');
      expect(env['FOO'], 'bar');
      expect(env['spaced'], 'value');
      expect(env['QUOTED'], 'hello world');
      expect(env['SINGLE'], 'x=y');
      expect(env, hasLength(4));
    });

    test('round-trips through JSON', () {
      final profile = TerminalProfile(
        id: 'p1',
        name: 'Fish',
        shell: '/usr/bin/fish',
        cwd: '~/code',
        env: {'EDITOR': 'nvim'},
      );
      final copy = TerminalProfile.fromJson(
        jsonDecode(jsonEncode(profile.toJson())) as Map<String, dynamic>,
      );
      expect(copy.id, 'p1');
      expect(copy.name, 'Fish');
      expect(copy.shell, '/usr/bin/fish');
      expect(copy.cwd, '~/code');
      expect(copy.env, {'EDITOR': 'nvim'});
      expect(profile.envText, 'EDITOR=nvim');
    });
  });

  group('terminal state', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('agy-term-');
    });

    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    Future<AppState> boot() async {
      final storage = Storage(directory: dir, enforcePermissions: false);
      final state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
      );
      await state.init();
      return state;
    }

    test('a relative cwd resolves against the workspace, ~ against home', () async {
      final state = await boot();
      addTearDown(state.dispose);
      state.updateWorkspace('/work/app');
      TerminalProfile profile({String cwd = ''}) =>
          TerminalProfile(id: 'p', name: 'p', cwd: cwd);

      expect(state.resolveTerminalCwd(null), '/work/app');
      expect(state.resolveTerminalCwd(profile()), '/work/app');
      expect(state.resolveTerminalCwd(profile(cwd: 'packages/ui')),
          '/work/app/packages/ui');
      expect(state.resolveTerminalCwd(profile(cwd: '/tmp')), '/tmp');
      final home = Platform.environment['HOME'] ?? '';
      if (home.isNotEmpty) {
        expect(state.resolveTerminalCwd(profile(cwd: '~')), home);
        expect(state.resolveTerminalCwd(profile(cwd: '~/code')),
            '$home/code');
      }
    });

    test('profiles are saved, selected and deleted', () async {
      final state = await boot();
      addTearDown(state.dispose);
      final profile = TerminalProfile(
        id: 'profile_1',
        name: 'Fish',
        shell: '/usr/bin/fish',
      );
      state.saveTerminalProfile(profile);
      state.setTerminalProfile('profile_1');
      expect(state.activeTerminalProfile?.name, 'Fish');
      expect(state.settings.terminalProfileId, 'profile_1');

      state.deleteTerminalProfile('profile_1');
      expect(state.terminalProfiles, isEmpty);
      expect(state.settings.terminalProfileId, '');
      expect(state.activeTerminalProfile, isNull);
    });

    test('tabs are restored next launch without starting a shell', () async {
      final first = await boot();
      first.settings.terminalTabSnapshots = const [
        TerminalTabSnapshot(title: 'Fish', profileId: 'p1', cwd: '/work/a'),
        TerminalTabSnapshot(title: 'shell 2', cwd: '~/x'),
      ];
      first.settings.terminalProfiles.add(
        TerminalProfile(id: 'p1', name: 'Fish', shell: '/usr/bin/fish'),
      );
      await first.settingsStore.save();
      first.dispose();

      final second = await boot();
      addTearDown(second.dispose);
      expect(second.terminalTabs, hasLength(2));
      expect(second.terminalTabs.first.title, 'Fish');
      expect(second.terminalTabs.first.profileId, 'p1');
      expect(second.terminalTabs.first.cwd, '/work/a');
      expect(second.terminalTabs.first.session, isNull);
      expect(second.terminalOpen, isFalse);
      expect(second.terminalProfiles.single.name, 'Fish');

      // Closing every tab clears the remembered list.
      await second.closeTerminalTab(0);
      await second.closeTerminalTab(0);
      expect(second.settings.terminalTabSnapshots, isEmpty);
      expect(second.terminalOpen, isFalse);
    });

    testWidgets('the panel warns about the bypass and shows the profile menu',
        (tester) async {
      final state = await tester.runAsync(boot);
      addTearDown(() => state!.dispose());
      state!.updateWorkspace(dir.path);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: TerminalPanel(state: state))),
      );
      await tester.pump();
      expect(
        find.textContaining('bypass the agent sandbox'),
        findsOneWidget,
      );
      expect(find.text('Default shell'), findsOneWidget);
      expect(find.byTooltip('Terminal profile'), findsOneWidget);
      expect(find.byTooltip('Share output with the agent'), findsOneWidget);
      // Let the debounced settings save fire so no timer outlives the test.
      await tester.pump(const Duration(milliseconds: 500));
    });

    test('restore can be turned off', () async {
      final first = await boot();
      first.settings.terminalTabSnapshots = const [
        TerminalTabSnapshot(title: 'shell'),
      ];
      first.settings.restoreTerminalTabs = false;
      await first.settingsStore.save();
      first.dispose();

      final second = await boot();
      addTearDown(second.dispose);
      expect(second.terminalTabs, isEmpty);
    });
  });
}

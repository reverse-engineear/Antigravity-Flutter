import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:antigravity_flutter/core/services/git.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/git/git_panel.dart';

/// The git panel is exercised with a synthetic status: no repository is created
/// and no git command runs, so this covers the conflict banner and the action
/// menu layout. Real merge/rebase/stash/tag/worktree behavior is covered by
/// `git_test.dart`.
void main() {
  testWidgets('shows conflicts, the paused operation and the action menu',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('agy-git-ui-');
    addTearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    addTearDown(state.dispose);

    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.runAsync(state.init);
    state.gitStatus = const GitStatus(
      isRepo: true,
      branch: 'main',
      branches: ['main', 'feature'],
      changes: [
        GitChange(path: 'shared.txt', indexStatus: 'U', worktreeStatus: 'U'),
        GitChange(path: 'a.txt', indexStatus: ' ', worktreeStatus: 'M'),
      ],
    );
    state.gitOperation = GitOperation.rebase;

    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: GitSection(state: state))),
    );
    await tester.pump();

    expect(find.text('main'), findsOneWidget);
    expect(find.text('Conflicts (1)'), findsOneWidget);
    expect(find.text('shared.txt'), findsOneWidget);
    expect(find.textContaining('Rebasing'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Abort rebase'), findsOneWidget);
    // The conflicted path is not duplicated in the ordinary change list.
    expect(find.text('a.txt'), findsOneWidget);

    await tester.tap(find.byTooltip('More git actions'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Merge a branch…'), findsOneWidget);
    expect(find.text('Rebase onto a branch…'), findsOneWidget);
    expect(find.text('Stashes…'), findsOneWidget);
    expect(find.text('Tags…'), findsOneWidget);
    expect(find.text('Worktrees…'), findsOneWidget);
    expect(find.text('Submodules…'), findsOneWidget);
    expect(find.text('Credentials…'), findsOneWidget);
  });
}

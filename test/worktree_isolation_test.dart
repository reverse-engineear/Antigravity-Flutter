import 'dart:async';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/llm.dart';
import 'package:antigravity_flutter/core/services/sandbox.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/services/worktrees.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

class ScriptedClient implements LlmClient {
  final List<List<LlmEvent>> turns;
  int calls = 0;

  ScriptedClient(this.turns);

  @override
  Stream<LlmEvent> stream({
    required ModelInfo model,
    required List<ChatMessage> history,
    required String systemPrompt,
    required List<ToolSpec> tools,
  }) async* {
    final index = calls < turns.length ? calls : turns.length - 1;
    calls++;
    for (final event in turns[index]) {
      yield event;
    }
  }

  @override
  Future<List<ModelInfo>> listModels(ModelInfo model) async => const [];
}

Future<void> _git(String cwd, List<String> args) async {
  final result = await Process.run('git', args, workingDirectory: cwd);
  if (result.exitCode != 0) {
    throw StateError('git ${args.join(' ')} failed: ${result.stderr}');
  }
}

Future<Directory> _gitRepo() async {
  final dir = Directory.systemTemp.createTempSync('agy-wtrepo-');
  await _git(dir.path, ['init', '-q']);
  await _git(dir.path, ['config', 'user.email', 'test@example.com']);
  await _git(dir.path, ['config', 'user.name', 'Test']);
  await _git(dir.path, ['config', 'core.autocrlf', 'false']);
  File('${dir.path}/README.md').writeAsStringSync('root\n');
  await _git(dir.path, ['add', '-A']);
  await _git(dir.path, ['commit', '-q', '-m', 'init']);
  return dir;
}

void main() {
  test('a worktree isolates edits and merges cleanly', () async {
    final repo = await _gitRepo();
    addTearDown(() {
      try {
        repo.deleteSync(recursive: true);
      } catch (_) {}
    });
    final wt = await createSubagentWorktree(
      workspace: repo.path,
      runId: 'run-1',
      title: 'Add feature',
    );
    expect(wt, isNotNull);
    expect(Directory(wt!.path).existsSync(), isTrue);
    expect(wt.branch, 'antigravity/subagent/run-1');

    File('${wt.path}/feature.txt').writeAsStringSync('child work\n');
    File('${wt.path}/README.md').writeAsStringSync('root\nchanged\n');
    expect(await worktreeHasChanges(wt), isTrue);
    final changed = await worktreeChangedFiles(wt);
    expect(changed, containsAll(['feature.txt', 'README.md']));
    final diff = await worktreeDiff(wt);
    expect(diff, contains('+changed'));
    expect(diff, contains('feature.txt'));

    // Main workspace is untouched before merging.
    expect(File('${repo.path}/feature.txt').existsSync(), isFalse);

    final merged = await mergeSubagentWorktree(repo.path, wt);
    expect(merged.ok, isTrue, reason: merged.output);
    expect(File('${repo.path}/feature.txt').readAsStringSync(), 'child work\n');
    expect(
      File('${repo.path}/README.md').readAsStringSync(),
      'root\nchanged\n',
    );
    expect(Directory(wt.path).existsSync(), isFalse);
    final status = await Process.run('git', [
      'status',
      '--porcelain',
    ], workingDirectory: repo.path);
    expect(status.stdout.toString().trim(), isEmpty);
  });

  test('a merge conflict can be resolved or aborted', () async {
    final repo = await _gitRepo();
    addTearDown(() {
      try {
        repo.deleteSync(recursive: true);
      } catch (_) {}
    });
    final wt = await createSubagentWorktree(
      workspace: repo.path,
      runId: 'run-conflict',
      title: 'Conflict',
    );
    expect(wt, isNotNull);
    // Diverge both sides on README.md.
    File('${wt!.path}/README.md').writeAsStringSync('root\nchild\n');
    File('${repo.path}/README.md').writeAsStringSync('root\nmain\n');
    await _git(repo.path, ['add', '-A']);
    await _git(repo.path, ['commit', '-q', '-m', 'main edit']);

    final conflict = await mergeSubagentWorktree(repo.path, wt);
    expect(conflict.conflict, isTrue);
    expect(conflict.files, contains('README.md'));
    expect(wt.conflictFiles, contains('README.md'));

    // Aborting restores a clean workspace and keeps the worktree for retry.
    await abortSubagentMerge(repo.path, wt);
    expect(wt.conflictFiles, isEmpty);
    expect(File(wt.path).existsSync(), isFalse);
    expect(Directory(wt.path).existsSync(), isTrue);

    // Merge again, resolve in the workspace, continue.
    final again = await mergeSubagentWorktree(repo.path, wt);
    expect(again.conflict, isTrue);
    File('${repo.path}/README.md').writeAsStringSync('root\nresolved\n');
    final continued = await continueSubagentMerge(repo.path, wt);
    expect(continued.ok, isTrue, reason: continued.output);
    expect(
      File('${repo.path}/README.md').readAsStringSync(),
      'root\nresolved\n',
    );
    expect(Directory(wt.path).existsSync(), isFalse);
  });

  test(
    'an uncommitted workspace refuses the merge; discard removes cleanup',
    () async {
      final repo = await _gitRepo();
      addTearDown(() {
        try {
          repo.deleteSync(recursive: true);
        } catch (_) {}
      });
      final wt = await createSubagentWorktree(
        workspace: repo.path,
        runId: 'run-dirty',
        title: 'Dirty main',
      );
      File('${wt!.path}/x.txt').writeAsStringSync('x');
      File('${repo.path}/README.md').writeAsStringSync('dirty\n');
      final refused = await mergeSubagentWorktree(repo.path, wt);
      expect(refused.ok, isFalse);
      expect(refused.output, contains('uncommitted changes'));
      expect(await discardSubagentWorktree(repo.path, wt), isTrue);
      expect(Directory(wt.path).existsSync(), isFalse);
      final branches = await Process.run('git', [
        'branch',
        '--list',
        'antigravity/*',
      ], workingDirectory: repo.path);
      expect(branches.stdout.toString().trim(), isEmpty);
    },
  );

  test(
    'spawn_subagent isolates the child in a worktree via AppState',
    () async {
      final repo = await _gitRepo();
      addTearDown(() {
        try {
          repo.deleteSync(recursive: true);
        } catch (_) {}
      });
      final scripted = ScriptedClient([
        [
          const LlmToolCall('s1', 'spawn_subagent', {
            'tasks': [
              {'title': 'Write hello', 'prompt': 'create hello.txt'},
            ],
          }),
          const LlmDone('tool_calls'),
        ],
        [
          const LlmToolCall('c1', 'write_file', {
            'path': 'hello.txt',
            'content': 'from the child\n',
          }),
          const LlmDone('tool_calls'),
        ],
        [const LlmText('Child finished.'), const LlmDone('stop')],
        [const LlmText('Parent finished.'), const LlmDone('stop')],
      ]);
      final dataDir = Directory.systemTemp.createTempSync('agy-wtdata-');
      addTearDown(() {
        try {
          dataDir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final storage = Storage(directory: dataDir, enforcePermissions: false);
      final state = AppState(
        SettingsStore(storage),
        ConversationStore(storage),
        clientOverride: () => scripted,
      );
      addTearDown(state.dispose);
      await state.init();
      state.settings
        ..workspacePath = repo.path
        ..autoApproveTools = true
        ..requireApprovalForDangerous = false
        ..resumeInterruptedRuns = false
        ..selfCheckOnFinish = false
        ..subagentWorktrees = true;
      state.sandboxMode = SandboxMode.off;

      await state.send('delegate this');

      expect(state.subagentRuns, hasLength(1));
      final run = state.subagentRuns.single;
      expect(run.worktree, isNotNull);
      expect(state.subagentWorktrees, hasLength(1));
      expect(File('${repo.path}/hello.txt').existsSync(), isFalse);
      expect(
        File('${run.worktree!.path}/hello.txt').readAsStringSync(),
        'from the child\n',
      );
      // The parent transcript mentions the worktree.
      final toolMessage = state.current!.messages.firstWhere(
        (m) => m.role == ChatRole.tool,
      );
      expect(toolMessage.text, contains('Worktree:'));

      final merged = await state.mergeSubagentWorktree(run.worktree!);
      expect(merged.ok, isTrue, reason: merged.output);
      expect(state.subagentWorktrees, isEmpty);
      expect(File('${repo.path}/hello.txt').existsSync(), isTrue);
    },
  );
}

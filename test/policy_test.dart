import 'package:antigravity_flutter/core/services/policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mutating tools are writes, commands, MCP and spawning', () {
    expect(isMutatingTool('write_file'), isTrue);
    expect(isMutatingTool('edit_file'), isTrue);
    expect(isMutatingTool('run_command'), isTrue);
    expect(isMutatingTool('spawn_subagent'), isTrue);
    expect(isMutatingTool('mcp__github__create_issue'), isTrue);

    expect(isMutatingTool('read_file'), isFalse);
    expect(isMutatingTool('list_dir'), isFalse);
    expect(isMutatingTool('grep'), isFalse);
    expect(isMutatingTool('web_fetch'), isFalse);
    expect(isMutatingTool('update_tasks'), isFalse);
    expect(isMutatingTool('browser_click'), isFalse);
  });

  test('plan mode blocks mutations but allows investigation', () {
    expect(planModeBlocks('write_file'), isTrue);
    expect(planModeBlocks('run_command'), isTrue);
    expect(planModeBlocks('mcp__x__y'), isTrue);
    expect(planModeBlocks('read_file'), isFalse);
    expect(planModeBlocks('update_tasks'), isFalse);
  });

  test('approval follows mode and the auto-approve setting', () {
    bool ask(String mode, String tool, {bool auto = false}) =>
        needsApproval(mode: mode, autoApprove: auto, toolName: tool);

    expect(ask('Agent', 'read_file'), isFalse);
    expect(ask('Agent', 'write_file'), isTrue);
    expect(ask('Agent', 'run_command'), isTrue);
    expect(ask('Agent', 'mcp__a__b'), isTrue);

    expect(ask('Accept-edits', 'write_file'), isFalse);
    expect(ask('Accept-edits', 'edit_file'), isFalse);
    expect(ask('Accept-edits', 'run_command'), isTrue);
    expect(ask('Accept-edits', 'mcp__a__b'), isTrue);

    expect(ask('Agent', 'write_file', auto: true), isFalse);
    expect(ask('Agent', 'run_command', auto: true), isFalse);

    // Deploying workers is part of running the task, not a destructive edit:
    // it is auto-approved even with prompts on, while Plan mode still refuses
    // it and checkpoints still snapshot first.
    expect(ask('Agent', 'spawn_subagent'), isFalse);
    expect(ask('Accept-edits', 'spawn_subagent'), isFalse);
    expect(planModeBlocks('spawn_subagent'), isTrue);
  });
}

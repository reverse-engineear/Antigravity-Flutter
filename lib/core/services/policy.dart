/// Tool policy shared by the agent loop and the composer modes. Pure functions
/// so the approval rules are testable without Flutter.
library;

const Set<String> _mutatingTools = {
  'write_file',
  'edit_file',
  'run_command',
  'spawn_subagent',
  'run_dev_pipeline',
  'lsp_rename',
};

/// Whether a tool can change the workspace or consume external side effects.
/// MCP tools are treated as mutating because their annotations are unknown.
bool isMutatingTool(String name) =>
    _mutatingTools.contains(name) ||
    name.startsWith('mcp__') ||
    (name.startsWith('computer_') &&
        name != 'computer_status' &&
        name != 'computer_screenshot');

/// In Plan mode every mutating tool is refused; reads and `update_tasks` are
/// still allowed so the agent can investigate and record a plan.
bool planModeBlocks(String name) => isMutatingTool(name);

/// Reads never prompt. Accept-edits auto-approves direct file writes. Every
/// other mutating tool asks unless the global auto-approve setting is on.
///
/// Delegation is the exception: deploying subagents always runs without a
/// prompt, so a multi-agent run never stalls waiting for a deploy click. The
/// workers still start from the parent's own plan, and Plan mode continues to
/// refuse `spawn_subagent` because it stays a mutating tool.
bool needsApproval({
  required String mode,
  required bool autoApprove,
  required String toolName,
}) {
  if (autoApprove) return false;
  if (toolName == 'spawn_subagent') return false;
  if (!isMutatingTool(toolName)) return false;
  if (mode == 'Accept-edits' &&
      (toolName == 'write_file' || toolName == 'edit_file')) {
    return false;
  }
  return true;
}

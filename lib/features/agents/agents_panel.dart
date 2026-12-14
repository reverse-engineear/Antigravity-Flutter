import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/services/mcp.dart';
import '../../core/services/subagent.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

// ---------------------------------------------------------------------------
// Subagents
// ---------------------------------------------------------------------------

class SubagentsSection extends StatelessWidget {
  final AppState state;

  const SubagentsSection({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final conversationId = state.current?.id;
    final runs = state.subagentRuns
        .where((run) => run.conversationId == conversationId)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: SectionLabel('Subagents')),
            if (runs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Text(
                  '${runs.where((r) => r.status == SubagentStatus.running).length} active',
                  style: const TextStyle(
                    fontSize: 10,
                    color: AgColors.textFaint,
                  ),
                ),
              ),
          ],
        ),
        if (runs.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              'Delegated investigations appear here. The agent spawns them '
              'with the spawn_subagent tool.',
              style: TextStyle(
                fontSize: 11.5,
                color: AgColors.textFaint,
                height: 1.5,
              ),
            ),
          ),
        for (final run in runs.reversed.take(12))
          _SubagentRow(run: run, onTap: () => showSubagentDialog(context, run)),
      ],
    );
  }
}

class _SubagentRow extends StatelessWidget {
  final SubagentRun run;
  final VoidCallback onTap;

  const _SubagentRow({required this.run, required this.onTap});

  Color get _color => switch (run.status) {
        SubagentStatus.running => AgColors.accent,
        SubagentStatus.done => AgColors.green,
        SubagentStatus.failed => AgColors.red,
        SubagentStatus.cancelled => AgColors.textFaint,
      };

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Container(
                width: 6,
                height: 6,
                decoration:
                    BoxDecoration(color: _color, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (run.kind == SubagentKind.browser) ...[
                        const Icon(
                          Icons.language,
                          size: 11,
                          color: AgColors.accent,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          run.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${run.kind == SubagentKind.browser ? 'browser · ' : ''}'
                    '${run.statusLabel} · ${run.elapsed.inSeconds}s · '
                    '${run.steps} steps',
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AgColors.textFaint,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right,
              size: 14,
              color: AgColors.textFaint,
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showSubagentDialog(BuildContext context, SubagentRun run) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (context) => Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AgColors.border),
      ),
      child: SizedBox(
        width: 680,
        height: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          run.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${run.modelLabel} · ${run.statusLabel} · '
                          '${run.steps} steps',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AgColors.textFaint,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 1, color: AgColors.border),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  const Text(
                    'Task',
                    style: TextStyle(
                      fontSize: 11,
                      color: AgColors.textFaint,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    run.prompt,
                    style: const TextStyle(fontSize: 12, height: 1.5),
                  ),
                  const SizedBox(height: 16),
                  if (run.error != null) ...[
                    Text(
                      run.error!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AgColors.red,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  for (final message in run.transcript)
                    _TranscriptMessage(message: message),
                  if (run.output.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    const Text(
                      'Report',
                      style: TextStyle(
                        fontSize: 11,
                        color: AgColors.textFaint,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      run.output,
                      style: const TextStyle(fontSize: 12, height: 1.55),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _TranscriptMessage extends StatelessWidget {
  final ChatMessage message;

  const _TranscriptMessage({required this.message});

  @override
  Widget build(BuildContext context) {
    if (message.role == ChatRole.assistant && message.text.trim().isEmpty) {
      return const SizedBox.shrink();
    }
    final label = switch (message.role) {
      ChatRole.user => 'task',
      ChatRole.assistant => 'subagent',
      ChatRole.tool => 'tool result',
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AgColors.canvas,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AgColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: message.role == ChatRole.assistant
                  ? AgColors.violet
                  : AgColors.textFaint,
            ),
          ),
          if (message.text.trim().isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              message.text,
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.5,
                fontFamily: 'monospace',
              ),
            ),
          ],
          for (final call in message.toolCalls)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${call.status.name} · ${call.name} ${call.summary}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AgColors.textDim,
                  fontFamily: 'monospace',
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Checkpoints
// ---------------------------------------------------------------------------

class CheckpointsSection extends StatelessWidget {
  final AppState state;

  const CheckpointsSection({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final checkpoints = state.checkpoints.reversed.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel('Checkpoints'),
        if (!state.settings.checkpointsEnabled)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              'Checkpoints are off. Enable them in Settings to snapshot files '
              'before tool calls.',
              style: TextStyle(
                fontSize: 11.5,
                color: AgColors.textFaint,
                height: 1.5,
              ),
            ),
          )
        else if (checkpoints.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              'A snapshot is taken before file edits and shell commands, so a '
              'turn can be undone.',
              style: TextStyle(
                fontSize: 11.5,
                color: AgColors.textFaint,
                height: 1.5,
              ),
            ),
          ),
        for (final checkpoint in checkpoints.take(12))
          _CheckpointRow(state: state, checkpoint: checkpoint),
      ],
    );
  }
}

class _CheckpointRow extends StatelessWidget {
  final AppState state;
  final Checkpoint checkpoint;

  const _CheckpointRow({required this.state, required this.checkpoint});

  Future<void> _restore(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AgColors.surface,
        title:
            const Text('Restore checkpoint?', style: TextStyle(fontSize: 15)),
        content: Text(
          'The conversation will rewind to this point, and '
          '${checkpoint.files.length} tracked file(s) will be reverted. '
          'Changes made by tools outside the capture scope may remain.',
          style: const TextStyle(fontSize: 12.5, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AgColors.accent),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed == true) await state.restoreCheckpoint(checkpoint);
  }

  String get _time {
    final difference = DateTime.now().difference(checkpoint.createdAt);
    if (difference.inMinutes < 1) return '${difference.inSeconds}s ago';
    if (difference.inHours < 1) return '${difference.inMinutes}m ago';
    return '${difference.inHours}h ago';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      child: Row(
        children: [
          const Icon(Icons.history, size: 13, color: AgColors.textDim),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  checkpoint.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5),
                ),
                Text(
                  '$_time · ${checkpoint.files.length} files'
                  '${checkpoint.workspaceSnapshot ? ' · workspace' : ''}',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AgColors.textFaint,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Restore',
            onPressed: state.streaming ? null : () => _restore(context),
            visualDensity: VisualDensity.compact,
            iconSize: 15,
            color: AgColors.textDim,
            icon: const Icon(Icons.settings_backup_restore),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// MCP
// ---------------------------------------------------------------------------

class McpSection extends StatelessWidget {
  final AppState state;

  const McpSection({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final servers = state.mcp.servers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: SectionLabel('MCP servers')),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: IconSquareButton(
                icon: Icons.refresh,
                tooltip: 'Reconnect MCP servers',
                onPressed: state.refreshMcp,
              ),
            ),
          ],
        ),
        if (servers.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              'No MCP servers configured. Add one in Settings to expose its '
              'tools to the agent.',
              style: TextStyle(
                fontSize: 11.5,
                color: AgColors.textFaint,
                height: 1.5,
              ),
            ),
          ),
        for (final server in servers)
          _McpRow(server: server, onReconnect: state.refreshMcp),
      ],
    );
  }
}

class _McpRow extends StatelessWidget {
  final McpServerState server;
  final Future<void> Function() onReconnect;

  const _McpRow({required this.server, required this.onReconnect});

  Color get _color => switch (server.status) {
        'ready' => AgColors.green,
        'connecting' => AgColors.amber,
        'error' => AgColors.red,
        'invalid' => AgColors.red,
        _ => AgColors.textFaint,
      };

  String get _detail => switch (server.status) {
        'ready' => '${server.tools.length} tools',
        'connecting' => 'connecting…',
        'error' => server.error ?? 'failed',
        'invalid' => server.error ?? 'invalid config',
        _ => server.config.transport,
      };

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: server.log.isEmpty ? server.config.name : server.log.last,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Row(
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: _color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    server.config.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  Text(
                    _detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AgColors.textFaint,
                    ),
                  ),
                ],
              ),
            ),
            if (server.status == 'error')
              IconButton(
                tooltip: 'Retry connection',
                onPressed: onReconnect,
                visualDensity: VisualDensity.compact,
                iconSize: 14,
                color: AgColors.textDim,
                icon: const Icon(Icons.refresh),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------

class AgentsSummaryPills extends StatelessWidget {
  final AppState state;

  const AgentsSummaryPills({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final runs = state.subagentRuns
        .where((r) => r.conversationId == state.current?.id)
        .toList();
    final active = runs.where((r) => r.status == SubagentStatus.running).length;
    final ready = state.mcp.readyCount;
    return Wrap(
      spacing: 5,
      runSpacing: 4,
      children: [
        if (active > 0) StatusPill('$active subagents', AgColors.accent),
        if (ready > 0) StatusPill('$ready mcp', AgColors.green),
        if (state.checkpoints.isNotEmpty)
          StatusPill(
              '${state.checkpoints.length} checkpoints', AgColors.textDim),
      ],
    );
  }
}

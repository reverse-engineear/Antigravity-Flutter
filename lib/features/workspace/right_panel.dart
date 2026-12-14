import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../agents/agents_panel.dart';
import '../artifacts/artifacts_panel.dart';
import '../../core/ui/common.dart';
import '../automation/automation_panels.dart';
import '../chat/context_panel.dart';
import '../git/git_panel.dart';

class RightPanel extends StatelessWidget {
  final AppState state;

  const RightPanel({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final conversation = state.current;
    final calls = <ToolCallRecord>[];
    if (conversation != null) {
      for (final message in conversation.messages) {
        calls.addAll(message.toolCalls);
      }
    }
    final percent =
        ((state.estimatedTokens / state.selectedModel.contextTokens) * 100)
            .clamp(0, 100)
            .toDouble();

    return Container(
      width: 300,
      color: AgColors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                const Text(
                  'Agent',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 8),
                StatusPill(
                  state.streaming ? state.runStatus : 'idle',
                  state.streaming ? AgColors.amber : AgColors.textFaint,
                ),
                const Spacer(),
                IconSquareButton(
                  icon: Icons.close,
                  tooltip: 'Hide panel',
                  onPressed: state.toggleRightPanel,
                ),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: AgColors.border),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                const SectionLabel('Activity'),
                if (calls.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14),
                    child: Text(
                      'Tool calls and file edits from this conversation appear here.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AgColors.textFaint,
                        height: 1.5,
                      ),
                    ),
                  ),
                for (final call in calls.reversed.take(24))
                  _ActivityRow(call: call),
                TasksSection(state: state),
                SubagentsSection(state: state),
                ArtifactsSection(state: state),
                GitSection(state: state),
                CheckpointsSection(state: state),
                McpSection(state: state),
                RulesSection(state: state),
                AutomationSection(state: state),
                const SectionLabel('Context'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: percent / 100,
                                minHeight: 4,
                                backgroundColor: AgColors.surfaceHi,
                                color: percent > 80
                                    ? AgColors.red
                                    : AgColors.accent,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${percent.toStringAsFixed(0)}%',
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: AgColors.textDim,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '~${state.estimatedTokens} / ${state.selectedModel.contextTokens} tokens',
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AgColors.textFaint,
                        ),
                      ),
                      if (state.selectedModel.maxTokensUntilCompaction > 0)
                        Text(
                          'compacts at ${state.selectedModel.maxTokensUntilCompaction}'
                          '${state.compactedCount > 0 ? " · ${state.compactedCount} compacted" : ""}',
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AgColors.textFaint,
                          ),
                        ),
                    ],
                  ),
                ),
                const SectionLabel('Model'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.auto_awesome,
                            size: 13,
                            color: AgColors.violet,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              state.selectedModel.label,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        state.selectedModel.modelId,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          color: AgColors.textFaint,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 5,
                        runSpacing: 4,
                        children: [
                          if (state.selectedModel.features.images)
                            const StatusPill('images', AgColors.accent),
                          if (state.selectedModel.features.toolCalls)
                            const StatusPill('tools', AgColors.green),
                          if (state.selectedModel.features.thinking)
                            const StatusPill('thinking', AgColors.violet),
                          if (state.selectedModel.isCustom)
                            const StatusPill('custom', AgColors.amber),
                        ],
                      ),
                      if (state.settings.autoApproveTools) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Auto-approve is enabled: tool calls run without asking.',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: AgColors.amber.withValues(alpha: 0.9),
                            height: 1.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  final ToolCallRecord call;

  const _ActivityRow({required this.call});

  @override
  Widget build(BuildContext context) {
    final color = switch (call.status) {
      ToolStatus.proposed => AgColors.amber,
      ToolStatus.running => AgColors.accent,
      ToolStatus.done => AgColors.green,
      ToolStatus.denied => AgColors.textFaint,
      ToolStatus.failed => AgColors.red,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  call.name,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                  ),
                ),
                Text(
                  call.summary,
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
        ],
      ),
    );
  }
}

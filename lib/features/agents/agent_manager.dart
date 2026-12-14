import 'package:flutter/material.dart';

import '../../core/services/subagent.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

Future<void> showAgentManager(BuildContext context, AppState state) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (context) => _AgentManager(state: state),
  );
}

class _AgentManager extends StatefulWidget {
  final AppState state;

  const _AgentManager({required this.state});

  @override
  State<_AgentManager> createState() => _AgentManagerState();
}

class _AgentManagerState extends State<_AgentManager> {
  String? _selected;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    super.dispose();
  }

  void _onState() {
    if (mounted) setState(() {});
  }

  SubagentRun? get _run {
    final runs = widget.state.subagentRuns;
    if (runs.isEmpty) return null;
    for (final run in runs) {
      if (run.id == _selected) return run;
    }
    return runs.last;
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final runs = state.subagentRuns.reversed.toList();
    final running =
        runs.where((run) => run.status == SubagentStatus.running).length;
    final selected = _run;
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AgColors.border),
      ),
      child: SizedBox(
        width: 920,
        height: 620,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.hub_outlined,
                    size: 16,
                    color: AgColors.textDim,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Agent manager',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 10),
                  StatusPill(
                    running > 0 ? '$running running' : '${runs.length} runs',
                    running > 0 ? AgColors.amber : AgColors.textFaint,
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(context).pop();
                      state.newConversation();
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: AgColors.accent,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.add, size: 14),
                    label: const Text(
                      'New agent',
                      style: TextStyle(fontSize: 11.5),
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
              child: runs.isEmpty
                  ? const _EmptyManager()
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 340,
                          child: ListView.builder(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            itemCount: runs.length,
                            itemBuilder: (context, index) {
                              final run = runs[index];
                              final active = run.id == selected?.id;
                              return _RunRow(
                                run: run,
                                active: active,
                                conversation:
                                    state.conversationTitle(run.conversationId),
                                onTap: () => setState(() => _selected = run.id),
                              );
                            },
                          ),
                        ),
                        const VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: AgColors.border,
                        ),
                        Expanded(
                          child: selected == null
                              ? const SizedBox.shrink()
                              : _RunDetail(
                                  run: selected,
                                  conversation: state.conversationTitle(
                                    selected.conversationId,
                                  ),
                                  onOpen: () {
                                    final id = selected.conversationId;
                                    if (id == null) return;
                                    Navigator.of(context).pop();
                                    state.selectConversation(id);
                                  },
                                ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyManager extends StatelessWidget {
  const _EmptyManager();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.hub_outlined, size: 28, color: AgColors.textFaint),
          const SizedBox(height: 10),
          Text(
            'No background agents yet',
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'The main agent can call spawn_subagent to run parallel or browser '
            'agents. Their runs appear here and in the Agent panel.',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 11.5,
              color: AgColors.textFaint,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _RunRow extends StatelessWidget {
  final SubagentRun run;
  final bool active;
  final String conversation;
  final VoidCallback onTap;

  const _RunRow({
    required this.run,
    required this.active,
    required this.conversation,
    required this.onTap,
  });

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
      child: Container(
        color: active ? AgColors.surfaceHi : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 4),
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
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${run.statusLabel} · ${run.elapsed.inSeconds}s · '
                    '${run.steps} steps',
                    style: const TextStyle(
                      fontSize: 10,
                      color: AgColors.textFaint,
                    ),
                  ),
                  if (conversation.isNotEmpty)
                    Text(
                      conversation,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        color: AgColors.textFaint,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RunDetail extends StatelessWidget {
  final SubagentRun run;
  final String conversation;
  final VoidCallback onOpen;

  const _RunDetail({
    required this.run,
    required this.conversation,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
          child: Row(
            children: [
              Icon(
                run.kind == SubagentKind.browser
                    ? Icons.language
                    : Icons.account_tree_outlined,
                size: 15,
                color: AgColors.textDim,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      run.title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${run.kind.name} · ${run.modelLabel}'
                      '${conversation.isEmpty ? '' : ' · $conversation'}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AgColors.textFaint,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: run.conversationId == null ? null : onOpen,
                style: TextButton.styleFrom(
                  foregroundColor: AgColors.accent,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text(
                  'Open conversation',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, thickness: 1, color: AgColors.border),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const _DetailLabel('Prompt'),
              Text(
                run.prompt,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.55,
                  color: AgColors.textDim,
                ),
              ),
              if (run.error != null) ...[
                const SizedBox(height: 12),
                const _DetailLabel('Error'),
                Text(
                  run.error!,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: AgColors.red,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              const _DetailLabel('Result'),
              SelectableText(
                run.output.trim().isEmpty
                    ? (run.status == SubagentStatus.running
                        ? 'Still running…'
                        : 'No output.')
                    : run.output,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.55,
                  color: AgColors.text,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DetailLabel extends StatelessWidget {
  final String text;

  const _DetailLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.7,
          color: AgColors.textFaint,
        ),
      ),
    );
  }
}

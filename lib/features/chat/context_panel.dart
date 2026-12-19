import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/services/rules.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

class TasksSection extends StatelessWidget {
  final AppState state;

  const TasksSection({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final tasks = state.tasks;
    if (tasks.isEmpty) return const SizedBox.shrink();
    final done = tasks
        .where((task) => task.status == TaskStatus.completed)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 6),
          child: Row(
            children: [
              const Text(
                'Tasks',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.7,
                  color: AgColors.textFaint,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$done/${tasks.length}',
                style: TextStyle(fontSize: 10, color: AgColors.textFaint),
              ),
            ],
          ),
        ),
        for (final task in tasks) _TaskRow(task: task, state: state),
      ],
    );
  }
}

class _TaskRow extends StatelessWidget {
  final TaskItem task;
  final AppState state;

  const _TaskRow({required this.task, required this.state});

  @override
  Widget build(BuildContext context) {
    final icon = switch (task.status) {
      TaskStatus.completed => Icons.check_circle_outline,
      TaskStatus.inProgress => Icons.play_circle_outline,
      TaskStatus.pending => Icons.radio_button_unchecked,
    };
    final color = switch (task.status) {
      TaskStatus.completed => AgColors.green,
      TaskStatus.inProgress => AgColors.accent,
      TaskStatus.pending => AgColors.textFaint,
    };
    return InkWell(
      onTap: () => state.toggleTask(task),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 13, color: color),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                task.title,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: task.status == TaskStatus.completed
                      ? AgColors.textFaint
                      : AgColors.textDim,
                  decoration: task.status == TaskStatus.completed
                      ? TextDecoration.lineThrough
                      : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RulesSection extends StatelessWidget {
  final AppState state;

  const RulesSection({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final rules = state.rules;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 6),
          child: Row(
            children: [
              const Text(
                'Rules & context',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.7,
                  color: AgColors.textFaint,
                ),
              ),
              const Spacer(),
              if (state.packProbeRunning)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 1.4),
                  ),
                )
              else if (rules.activeFile?.probe.trim().isNotEmpty ?? false)
                IconSquareButton(
                  icon: Icons.science_outlined,
                  tooltip: 'Test the active pack against its model',
                  onPressed: () => _probe(context),
                ),
              IconSquareButton(
                icon: Icons.refresh,
                tooltip: 'Reload rules',
                onPressed: state.reloadRules,
              ),
            ],
          ),
        ),
        if (rules.global.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
            child: Row(
              children: [
                const Icon(Icons.public, size: 12, color: AgColors.amber),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'Global rules (Settings)',
                    style: TextStyle(
                      fontSize: 11,
                      color: AgColors.textDim,
                    ),
                  ),
                ),
              ],
            ),
          ),
        for (final file in rules.files)
          InkWell(
            onTap: file.builtin
                ? () => _showBuiltinInfo(context, file)
                : file.rootPath.isNotEmpty
                ? () => _showRootRuleInfo(context, file)
                : () => state.openInEditor(file.path),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
              child: Row(
                children: [
                  Icon(
                    file.isPack && file.path == state.settings.activeRulePack
                        ? Icons.play_circle
                        : Icons.rule,
                    size: 12,
                    color: AgColors.accent,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      file.label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: AgColors.textDim,
                      ),
                    ),
                  ),
                  if (file.isPack)
                    _rulePackChip(
                      file,
                      state,
                      active: file.path == state.settings.activeRulePack,
                    ),
                  const SizedBox(width: 4),
                  Icon(
                    file.builtin ? Icons.lock_outline : Icons.open_in_new,
                    size: 10,
                    color: AgColors.textFaint,
                  ),
                ],
              ),
            ),
          ),
        if (rules.files.isEmpty && rules.global.trim().isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: Text(
              'Add AGENTS.md, .antigravity/rules.md or a model-tagged pack in '
              'rules/ to the workspace, or global rules in Settings. They are '
              'injected into every turn.',
              style: TextStyle(
                fontSize: 11,
                color: AgColors.textFaint,
                height: 1.45,
              ),
            ),
          ),
      ],
    );
  }

  /// Rule files from extra workspace roots live outside the primary root, so
  /// the single-root editor cannot open them; preview their contents instead.
  Future<void> _showRootRuleInfo(BuildContext context, RuleFile file) {
    return showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: AgColors.surface,
        title: Text(
          file.label,
          style: TextStyle(fontSize: 14, color: AgColors.text),
        ),
        content: SizedBox(
          width: 560,
          height: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                file.rootPath,
                style: TextStyle(fontSize: 11, color: AgColors.textFaint),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: SingleChildScrollView(
                  child: SelectableText(
                    file.content.trim(),
                    style: const TextStyle(fontSize: 12, height: 1.45),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  /// Built-in packs live in the app binary, so there is no file to open in the
  /// editor; show a read-only preview of what is injected instead.
  Future<void> _showBuiltinInfo(BuildContext context, RuleFile file) {
    return showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: AgColors.surface,
        title: Text(
          file.label,
          style: TextStyle(fontSize: 14, color: AgColors.text),
        ),
        content: SizedBox(
          width: 560,
          height: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Compiled into the app. Model: ${file.model.isEmpty ? 'any' : file.model}'
                '${file.probe.isEmpty ? '' : ' · probe: ${file.probe}'}',
                style: TextStyle(fontSize: 11, color: AgColors.textFaint),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: SingleChildScrollView(
                  child: SelectableText(
                    file.content.trim(),
                    style: const TextStyle(fontSize: 12, height: 1.45),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  /// Runs the active pack's own probe prompt against its model and shows the
  /// reply plus which expected words appeared. The result is stored on the
  /// state as `lastPackProbe`, so it can be inspected after the dialog closes.
  Future<void> _probe(BuildContext context) async {
    final result = await state.testActiveRulePack();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: AgColors.surface,
        title: Text(
          result.ok ? 'Pack test passed' : 'Pack test failed',
          style: TextStyle(
            fontSize: 14,
            color: result.ok ? AgColors.green : AgColors.red,
          ),
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  result.summary,
                  style: TextStyle(fontSize: 12, color: AgColors.text),
                ),
                if (result.reply.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Reply',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: AgColors.textFaint,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    result.reply.trim(),
                    style: const TextStyle(fontSize: 12, height: 1.45),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  /// A pack's model binding. Tapping the chip activates (or clears) the pack,
  /// which also selects that model for the next run.
  Widget _rulePackChip(RuleFile file, AppState state, {required bool active}) {
    return Tooltip(
      message: active
          ? 'Active pack — runs use ${file.model}'
          : 'Run this pack with ${file.model}',
      child: InkWell(
        onTap: () => state.setActiveRulePack(active ? '' : file.path),
        borderRadius: BorderRadius.circular(4),
        child: Container(
          margin: const EdgeInsets.only(right: 4),
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: active
                ? AgColors.accent.withValues(alpha: 0.16)
                : Colors.transparent,
            border: Border.all(
              color: active ? AgColors.accent : AgColors.border,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            file.model,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 9.5,
              color: active ? AgColors.accent : AgColors.textFaint,
            ),
          ),
        ),
      ),
    );
  }
}

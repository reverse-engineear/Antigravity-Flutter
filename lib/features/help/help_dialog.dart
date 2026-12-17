import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/services/commands.dart';
import '../../core/theme.dart';

/// In-app reference for slash commands, the agent's tools and the permission
/// rules. Content is generated from the same specs the loop uses, so a new tool
/// or command cannot silently go undocumented.
Future<void> showHelpDialog(BuildContext context, {int initialTab = 0}) {
  return showDialog<void>(
    context: context,
    builder: (context) => HelpDialog(initialTab: initialTab),
  );
}

class HelpDialog extends StatefulWidget {
  final int initialTab;

  const HelpDialog({super.key, this.initialTab = 0});

  @override
  State<HelpDialog> createState() => _HelpDialogState();
}

class _HelpDialogState extends State<HelpDialog> {
  late int _tab = widget.initialTab.clamp(0, 2);
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AgColors.border),
      ),
      child: SizedBox(
        width: 720,
        height: 540,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 10, 6),
              child: Row(
                children: [
                  const Icon(Icons.help_outline,
                      size: 16, color: AgColors.textDim),
                  const SizedBox(width: 8),
                  const Text(
                    'Help',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Close',
                    iconSize: 16,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Row(
                children: [
                  for (final (index, label) in const [
                    (0, 'Commands'),
                    (1, 'Tools'),
                    (2, 'Permissions'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: TextButton(
                        onPressed: () => setState(() => _tab = index),
                        style: TextButton.styleFrom(
                          backgroundColor: _tab == index
                              ? AgColors.surfaceHi
                              : Colors.transparent,
                          foregroundColor: _tab == index
                              ? AgColors.text
                              : AgColors.textDim,
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(label, style: const TextStyle(fontSize: 12)),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 16, color: AgColors.border),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                child: switch (_tab) {
                  0 => _commands(),
                  1 => _tools(),
                  _ => _permissions(),
                },
              ),
            ),
            const Divider(height: 1, color: AgColors.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Everything here runs locally. Prompts and included file '
                      'output go to the model provider you configured.',
                      style: TextStyle(
                        fontSize: 10.5,
                        color: AgColors.textFaint,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(List<Widget> children) =>
      ListView(padding: EdgeInsets.zero, children: children);

  Widget _row(String title, String body, {String? mono}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontFamily: mono,
                fontWeight: FontWeight.w600,
                color: mono == null ? AgColors.text : AgColors.accent,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              body,
              style: const TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: AgColors.textDim,
              ),
            ),
          ],
        ),
      );

  Widget _commands() => _list([
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text(
            'Type a slash command in the composer. Unknown commands are '
            'reported instead of being sent to the model.',
            style: TextStyle(fontSize: 11.5, color: AgColors.textDim),
          ),
        ),
        for (final command in kSlashCommands)
          _row('/${command.name}', command.hint, mono: 'monospace'),
      ]);

  Widget _tools() {
    final query = _search.text.trim().toLowerCase();
    final tools = [
      for (final tool in kToolSpecs)
        if (query.isEmpty ||
            tool.name.toLowerCase().contains(query) ||
            tool.description.toLowerCase().contains(query))
          tool,
    ];
    return Column(
      children: [
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          style: const TextStyle(fontSize: 12),
          decoration: const InputDecoration(
            isDense: true,
            hintText: 'Filter tools…',
            prefixIcon: Icon(Icons.search, size: 15),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: _list([
            if (tools.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'No tool matches that filter.',
                  style: TextStyle(fontSize: 12, color: AgColors.textDim),
                ),
              ),
            for (final tool in tools)
              _row(tool.name, tool.description, mono: 'monospace'),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'MCP servers add their own tools under mcp__<server>__<tool>; '
                'they appear in the model’s tool list only while connected.',
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.4,
                  color: AgColors.textFaint,
                ),
              ),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _permissions() => _list([
        _row(
          'Agent mode',
          'The agent inspects and acts. Mutating tools ask for approval unless '
          '*Auto-approve tools* is on; destructive commands ask separately '
          'when *Always ask for destructive commands* is on.',
        ),
        _row(
          'Plan mode',
          'Read-only. File writes, commands and other state-changing tools are '
          'refused before they reach the runner, and the model is asked to '
          'present the change as a plan.',
        ),
        _row(
          'Accept-edits mode',
          'File writes and edits apply without prompting; commands and MCP '
          'tools still follow the approval rules.',
        ),
        _row(
          'Where approval is enforced',
          'The agent loop prompts, and ToolRunner re-checks destructive '
          'commands at execution time. A runner without a confirmation '
          'callback denies rather than inheriting a blanket approval.',
        ),
        _row(
          'Sandbox',
          'bwrap (when the host enforces it) isolates mounts and can block '
          'network; rlimit only caps resources and is labelled as a '
          'limitation; off runs unsandboxed. Terminal tabs always run directly '
          'in your shell and bypass all of this.',
        ),
        _row(
          'Secrets',
          'Output is redacted before it is shown or journaled. Files the agent '
          'reads are scanned for credential-shaped values and masked before '
          'they enter the model context; the file on disk is untouched.',
        ),
        _row(
          'Crash reports',
          'An unexpected close writes a scrubbed report locally. It is never '
          'uploaded; review it to copy or bundle it.',
        ),
      ]);
}

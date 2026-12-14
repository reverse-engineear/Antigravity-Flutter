import 'package:flutter/material.dart';

import '../../core/services/ssh.dart';
import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

/// Remote development panel: lists the hosts from the user's OpenSSH config and
/// runs commands over the real `ssh` client, so keys, agent forwarding and
/// known_hosts behave natively.
Future<void> showSshPanel(BuildContext context, AppState state) {
  return showDialog<void>(
    context: context,
    builder: (context) => SshPanel(state: state),
  );
}

class SshPanel extends StatefulWidget {
  final AppState state;
  const SshPanel({super.key, required this.state});

  @override
  State<SshPanel> createState() => _SshPanelState();
}

class _SshPanelState extends State<SshPanel> {
  final SshManager _manager = SshManager();
  final TextEditingController _command = TextEditingController(
    text: 'uname -a && pwd',
  );
  final List<String> _output = [];
  SshHost? _selected;
  bool _loading = true;
  bool _running = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _manager.load();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _selected = _manager.hosts.isEmpty ? null : _manager.hosts.first;
    });
  }

  @override
  void dispose() {
    _command.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final host = _selected;
    if (host == null || _command.text.trim().isEmpty) return;
    setState(() {
      _running = true;
      _output.add('\$ ssh ${host.alias} ${_command.text.trim()}');
    });
    final result = await _manager.run(host, _command.text.trim());
    if (!mounted) return;
    setState(() {
      _running = false;
      _output.add(result.output.isEmpty ? '(no output)' : result.output);
      _output.add('[exit ${result.exitCode}]');
    });
  }

  @override
  Widget build(BuildContext context) {
    final hosts = _manager.hosts;
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: SizedBox(
        width: 720,
        height: 540,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 8, 12),
              child: Row(
                children: [
                  const Text(
                    'Remote (SSH)',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _load,
                    style: TextButton.styleFrom(
                      foregroundColor: AgColors.textDim,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text(
                      'Reload config',
                      style: TextStyle(fontSize: 11.5),
                    ),
                  ),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AgColors.border),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (hosts.isEmpty)
              const Expanded(
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'No hosts found. Add a Host block to ~/.ssh/config; '
                      'wildcard-only defaults are skipped.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: AgColors.textFaint),
                    ),
                  ),
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                child: Row(
                  children: [
                    const Text(
                      'Host',
                      style: TextStyle(fontSize: 11.5, color: AgColors.textDim),
                    ),
                    const SizedBox(width: 10),
                    DropdownButton<String>(
                      value: _selected?.alias,
                      dropdownColor: AgColors.surfaceHi,
                      items: [
                        for (final host in hosts)
                          DropdownMenuItem(
                            value: host.alias,
                            child: Text(
                              host.label,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                      onChanged: (value) => setState(() {
                        _selected = hosts.firstWhere((h) => h.alias == value);
                      }),
                    ),
                    const Spacer(),
                    Text(
                      '${hosts.length} host${hosts.length == 1 ? '' : 's'}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AgColors.textFaint,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _command,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          border: OutlineInputBorder(),
                          hintText: 'Command to run remotely',
                        ),
                        onSubmitted: (_) => _run(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _running ? null : _run,
                      style: FilledButton.styleFrom(
                        backgroundColor: AgColors.accent,
                      ),
                      child: Text(_running ? 'Running…' : 'Run'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Container(
                  margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AgColors.canvas,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AgColors.border),
                  ),
                  child: ListView(
                    reverse: true,
                    children: [
                      SelectableText(
                        _output.reversed.join('\n\n'),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

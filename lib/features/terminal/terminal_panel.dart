import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/state/app_state.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

class TerminalPanel extends StatefulWidget {
  final AppState state;

  const TerminalPanel({super.key, required this.state});

  @override
  State<TerminalPanel> createState() => _TerminalPanelState();
}

class _TerminalPanelState extends State<TerminalPanel> {
  final TextEditingController _input = TextEditingController();
  final FocusNode _focus = FocusNode();
  final ScrollController _scroll = ScrollController();
  final List<String> _history = [];
  int _historyIndex = 0;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
    _input.addListener(_onInput);
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  int _lastLength = 0;

  void _onState() {
    final length = widget.state.terminalLog.length;
    if (length == _lastLength) return;
    _lastLength = length;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  void _onInput() {
    if (mounted) setState(() {});
  }

  void _submit() {
    final command = _input.text;
    if (command.trim().isEmpty) return;
    _input.clear();
    _history.add(command);
    _historyIndex = _history.length;
    widget.state.runTerminal(command);
  }

  void _recall(int delta) {
    if (_history.isEmpty) return;
    _historyIndex = (_historyIndex + delta).clamp(0, _history.length);
    _input.text =
        _historyIndex < _history.length ? _history[_historyIndex] : '';
    _input.selection = TextSelection.collapsed(offset: _input.text.length);
  }

  Widget _tabStrip() {
    final tabs = widget.state.terminalTabs;
    if (tabs.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 28,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          for (var index = 0; index < tabs.length; index++)
            _TerminalTabChip(
              label: tabs[index].title,
              active: index == widget.state.activeTerminal,
              onTap: () => widget.state.selectTerminal(index),
              onClose: tabs.length > 1
                  ? () => widget.state.closeTerminalTab(index)
                  : null,
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 280,
      color: AgColors.canvas,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 50,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.terminal,
                    size: 15,
                    color: AgColors.textDim,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Terminal',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  IconSquareButton(
                    icon: Icons.add,
                    tooltip: 'New terminal',
                    onPressed: widget.state.newTerminal,
                  ),
                  IconSquareButton(
                    icon: Icons.delete_sweep_outlined,
                    tooltip: 'Clear terminal',
                    onPressed: widget.state.clearTerminal,
                  ),
                  IconSquareButton(
                    icon: Icons.close,
                    tooltip: 'Close terminal',
                    onPressed: widget.state.closeTerminal,
                  ),
                ],
              ),
            ),
          ),
          _tabStrip(),
          const Divider(height: 1, thickness: 1, color: AgColors.border),
          Expanded(
            child: Container(
              color: AgColors.surface,
              child: ListView.builder(
                controller: _scroll,
                padding: const EdgeInsets.all(12),
                itemCount: widget.state.terminalLog.length,
                itemBuilder: (context, index) {
                  final line = widget.state.terminalLog[index];
                  final command = line.startsWith(r'$ ');
                  final exited = line.startsWith('[process exited');
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: SelectableText(
                      line,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        height: 1.45,
                        color: command
                            ? AgColors.accent
                            : exited
                                ? AgColors.amber
                                : AgColors.textDim,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const Divider(height: 1, thickness: 1, color: AgColors.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
            child: Row(
              children: [
                const Text(
                  '\$',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: AgColors.accent,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                          _recall(-1),
                      const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                          _recall(1),
                    },
                    child: TextField(
                      controller: _input,
                      focusNode: _focus,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        isDense: true,
                        hintText: 'Run a command…',
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                  ),
                ),
                IconButton(
                  onPressed: _submit,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.keyboard_return,
                    size: 15,
                    color: AgColors.textDim,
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

class _TerminalTabChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback? onClose;

  const _TerminalTabChip({
    required this.label,
    required this.active,
    required this.onTap,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        margin: const EdgeInsets.only(right: 4),
        padding: const EdgeInsets.only(left: 9, right: 3),
        decoration: BoxDecoration(
          color: active ? AgColors.surfaceHi : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: active ? AgColors.text : AgColors.textFaint,
              ),
            ),
            if (onClose != null)
              IconButton(
                onPressed: onClose,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 18, height: 18),
                icon: const Icon(
                  Icons.close,
                  size: 11,
                  color: AgColors.textFaint,
                ),
              )
            else
              const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}

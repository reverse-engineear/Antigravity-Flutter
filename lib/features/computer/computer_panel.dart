import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/services/computer.dart';
import '../../core/state/app_state.dart';
import '../../core/services/startup.dart';
import '../../core/theme.dart';
import '../../core/ui/common.dart';

/// Live desktop view for computer use: the newest screen capture with a ring
/// where the agent last clicked, click-to-click input, and a small keyboard.
Future<void> showComputerPanel(BuildContext context, AppState state) {
  return showDialog<void>(
    context: context,
    builder: (context) => ComputerPanel(state: state),
  );
}

class ComputerPanel extends StatefulWidget {
  final AppState state;
  const ComputerPanel({super.key, required this.state});

  @override
  State<ComputerPanel> createState() => _ComputerPanelState();
}

class _ComputerPanelState extends State<ComputerPanel> {
  final TextEditingController _text = TextEditingController();
  final TextEditingController _keys = TextEditingController(text: 'ctrl+s');

  Uint8List? _preview;
  ({int width, int height}) _screen = (width: 0, height: 0);
  String? _error;
  Timer? _timer;
  bool _live = true;
  bool _busy = false;
  bool _loading = true;

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onState);
    _refresh();
    _timer = Timer.periodic(const Duration(milliseconds: 2500), (_) => _tick());
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    _timer?.cancel();
    _text.dispose();
    _keys.dispose();
    super.dispose();
  }

  void _onState() {
    if (mounted) setState(() {});
  }

  String get _framePath =>
      '${Directory.systemTemp.path}/agy-desktop-preview.png';

  Future<void> _tick() async {
    if (!AppActivity.active) return;
    if (!mounted || _busy || !_live) return;
    await _capture(quiet: true);
  }

  Future<void> _refresh() async {
    final available = await state.hub.computer.available();
    if (!mounted) return;
    if (!available) {
      setState(() {
        _loading = false;
        _error =
            'Computer use is unavailable. On Linux install xdotool and '
            'scrot; on macOS grant accessibility permission.';
      });
      return;
    }
    try {
      final size = await state.hub.computer.screenSize();
      if (!mounted) return;
      setState(() => _screen = size);
    } catch (_) {
      // Keep the last known size; capture is still worth attempting.
    }
    await _capture();
  }

  Future<void> _capture({bool quiet = false}) async {
    if (_busy) return;
    _busy = true;
    try {
      final path = await state.hub.computer.screenshot(_framePath);
      final bytes = await File(path).readAsBytes();
      if (!mounted) return;
      setState(() {
        _preview = bytes;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      if (!quiet) {
        setState(() {
          _loading = false;
          _error = '$error';
        });
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) setState(() => _error = null);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await _capture(quiet: true);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Copies the current frame into the workspace artifacts folder and lists it
  /// in the conversation, like the agent's own `computer_screenshot` tool.
  Future<void> _saveArtifact() async {
    final dir = state.hub.artifactsDir;
    if (dir.isEmpty) {
      setState(() => _error = 'Set a workspace before saving screenshots.');
      return;
    }
    await _run(() async {
      await Directory(dir).create(recursive: true);
      final stamp = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceAll(RegExp(r'[:.]'), '-')
          .substring(0, 19);
      final shot = '$dir/$stamp-screen.png';
      await state.hub.computer.screenshot(shot);
      final bytes = await File(shot).readAsBytes();
      await state.registerWorkspaceArtifact(shot);
      if (mounted) setState(() => _preview = bytes);
    });
  }

  Future<void> _clickAt(Offset local, Size box) async {
    if (_screen.width <= 0 || _screen.height <= 0) return;
    final point = ScreenGeometry.toScreen(
      (x: local.dx, y: local.dy),
      (width: box.width, height: box.height),
      _screen,
    );
    await _run(() => state.hub.computer.click(point.x, point.y));
    state.hub.lastCursorPoint = (x: point.x, y: point.y);
    state.hub.lastCursorAt = DateTime.now();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AgColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: SizedBox(
        width: 960,
        height: 660,
        child: Column(
          children: [
            _header(),
            Divider(height: 1, color: AgColors.border),
            Expanded(child: _body()),
            Divider(height: 1, color: AgColors.border),
            _controls(),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final size = _screen.width > 0 ? '${_screen.width}×${_screen.height}' : '—';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      child: Row(
        children: [
          Icon(Icons.mouse_outlined, size: 16, color: AgColors.accent),
          const SizedBox(width: 8),
          const Text(
            'Computer use',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 10),
          Text(
            '${state.hub.computer.platformName} · $size',
            style: TextStyle(fontSize: 11, color: AgColors.textFaint),
          ),
          const Spacer(),
          IconSquareButton(
            icon: _live
                ? Icons.pause_circle_outline
                : Icons.play_circle_outline,
            tooltip: _live ? 'Pause live view' : 'Resume live view',
            onPressed: () => setState(() => _live = !_live),
          ),
          IconSquareButton(
            icon: Icons.camera_alt_outlined,
            tooltip: 'Save screenshot to artifacts',
            onPressed: _busy ? null : _saveArtifact,
          ),
          IconSquareButton(
            icon: Icons.refresh,
            tooltip: 'Refresh now',
            onPressed: _loading ? null : _refresh,
          ),
          IconSquareButton(
            icon: Icons.close,
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_error != null && _preview == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: AgColors.textDim),
          ),
        ),
      );
    }
    final preview = _preview;
    if (preview == null) {
      return const Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }
    final cursor = state.hub.lastCursorPoint;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final box = _fit(
            Size(constraints.maxWidth, constraints.maxHeight),
            _screen,
          );
          return Center(
            child: SizedBox(
              width: box.width,
              height: box.height,
              child: GestureDetector(
                onTapDown: (details) => _clickAt(details.localPosition, box),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Image.memory(
                        preview,
                        fit: BoxFit.fill,
                        gaplessPlayback: true,
                      ),
                    ),
                    if (cursor != null && _screen.width > 0)
                      _cursorMarker(cursor, box),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Aspect-preserving box for the screen inside the available space.
  Size _fit(Size available, ({int width, int height}) screen) {
    if (screen.width <= 0 || screen.height <= 0) return available;
    final ratio = screen.width / screen.height;
    var width = available.width;
    var height = width / ratio;
    if (height > available.height) {
      height = available.height;
      width = height * ratio;
    }
    return Size(width, height);
  }

  Widget _cursorMarker(({int x, int y}) cursor, Size box) {
    final left = cursor.x / _screen.width * box.width;
    final top = cursor.y / _screen.height * box.height;
    final recent =
        state.hub.lastCursorAt != null &&
        DateTime.now().difference(state.hub.lastCursorAt!).inSeconds < 6;
    return Positioned(
      left: left - 11,
      top: top - 11,
      child: IgnorePointer(
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: recent ? AgColors.accent : AgColors.textFaint,
              width: 2,
            ),
            color: AgColors.accent.withValues(alpha: 0.18),
          ),
          child: Center(
            child: Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AgColors.accent,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _controls() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _text,
              style: const TextStyle(fontSize: 12),
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Type into the active window…',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (value) {
                if (value.isEmpty) return;
                _run(() => state.hub.computer.typeText(value));
                _text.clear();
              },
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 110,
            child: TextField(
              controller: _keys,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
              decoration: const InputDecoration(
                isDense: true,
                labelText: 'Keys',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (value) {
                if (value.trim().isEmpty) return;
                _run(() => state.hub.computer.key(value.trim()));
              },
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () => _run(() => state.hub.computer.key(_keys.text.trim())),
            style: FilledButton.styleFrom(
              backgroundColor: AgColors.accent,
              visualDensity: VisualDensity.compact,
            ),
            icon: const Icon(Icons.keyboard_outlined, size: 15),
            label: const Text('Send', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

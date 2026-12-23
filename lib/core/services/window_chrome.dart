import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Native window controls for the frameless desktop window.
///
/// The real Antigravity desktop window has no native caption: the app draws a
/// single 44px top bar with its own minimize / restore / close buttons. The
/// Windows runner answers these calls on the `antigravity/window` channel.
/// Every method is a safe no-op when the channel is missing (tests, other
/// platforms), so widgets can call it unconditionally.
class WindowChrome {
  WindowChrome._();

  static const MethodChannel _channel = MethodChannel('antigravity/window');

  /// Whether the native window is maximized. Updated by the runner's
  /// `maximizedChanged` callback so the restore/maximize glyph stays in sync
  /// even when the OS maximizes the window (snap, double-click, Win+Up).
  static final ValueNotifier<bool> maximized = ValueNotifier<bool>(false);

  static bool _listening = false;

  static bool get supported =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  static void _ensureListener() {
    if (_listening || !supported) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'maximizedChanged') {
        maximized.value = call.arguments == true;
      }
      return null;
    });
  }

  static Future<T?> _invoke<T>(String method, [dynamic arguments]) async {
    if (!supported) return null;
    _ensureListener();
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<void> minimize() => _invoke<void>('minimize');

  static Future<void> toggleMaximize() async {
    final value = await _invoke<bool>('toggleMaximize');
    if (value != null) maximized.value = value;
  }

  static Future<void> close() => _invoke<void>('close');

  /// Starts the native move loop from a pointer-down on the custom top bar.
  static Future<void> startDrag() => _invoke<void>('startDrag');

  /// Starts the native resize loop for an edge: left, right, top, bottom,
  /// topLeft, topRight, bottomLeft or bottomRight.
  static Future<void> startResize(String edge) => _invoke<void>('resize_$edge');

  static Future<bool> isMaximized() async =>
      await _invoke<bool>('isMaximized') ?? false;

  static Future<void> refreshMaximized() async {
    if (!supported) return;
    final value = await isMaximized();
    maximized.value = value;
  }
}

/// True while the visible page draws its own full-width top bar (HubShell).
/// Other first-run screens (onboarding, telemetry consent) get a slim draggable
/// strip with window controls from [WindowChromeFrame] instead.
final ValueNotifier<bool> windowOwnsTopBar = ValueNotifier<bool>(false);

/// Wraps the whole app on desktop: invisible resize edges and, for screens
/// that do not draw their own chrome, a slim draggable title strip.
class WindowChromeFrame extends StatefulWidget {
  final Widget child;

  const WindowChromeFrame({super.key, required this.child});

  @override
  State<WindowChromeFrame> createState() => _WindowChromeFrameState();
}

class _WindowChromeFrameState extends State<WindowChromeFrame> {
  @override
  void initState() {
    super.initState();
    if (WindowChrome.supported) {
      WindowChrome._ensureListener();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        WindowChrome.refreshMaximized();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!WindowChrome.supported) return widget.child;
    return ValueListenableBuilder<bool>(
      valueListenable: windowOwnsTopBar,
      builder: (context, owns, _) {
        final content = owns
            ? widget.child
            : Column(
                children: [
                  const _WindowTitleStrip(),
                  Expanded(child: widget.child),
                ],
              );
        return Stack(
          fit: StackFit.expand,
          children: [content, const _ResizeEdges()],
        );
      },
    );
  }
}

class _ResizeEdges extends StatelessWidget {
  const _ResizeEdges();

  Widget _edge({
    double? left,
    double? top,
    double? right,
    double? bottom,
    double? width,
    double? height,
    required MouseCursor cursor,
    required String edge,
  }) {
    return Positioned(
      left: left,
      top: top,
      right: right,
      bottom: bottom,
      width: width,
      height: height,
      child: MouseRegion(
        cursor: cursor,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) => WindowChrome.startResize(edge),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const edge = 4.0;
    const corner = 10.0;
    return IgnorePointer(
      ignoring: !WindowChrome.supported,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _edge(
            left: 0,
            top: corner,
            bottom: corner,
            width: edge,
            cursor: SystemMouseCursors.resizeLeftRight,
            edge: 'left',
          ),
          _edge(
            right: 0,
            top: corner,
            bottom: corner,
            width: edge,
            cursor: SystemMouseCursors.resizeLeftRight,
            edge: 'right',
          ),
          _edge(
            top: 0,
            left: corner,
            right: corner,
            height: edge,
            cursor: SystemMouseCursors.resizeUpDown,
            edge: 'top',
          ),
          _edge(
            bottom: 0,
            left: corner,
            right: corner,
            height: edge,
            cursor: SystemMouseCursors.resizeUpDown,
            edge: 'bottom',
          ),
          _edge(
            top: 0,
            left: 0,
            width: corner,
            height: corner,
            cursor: SystemMouseCursors.resizeUpLeftDownRight,
            edge: 'topLeft',
          ),
          _edge(
            top: 0,
            right: 0,
            width: corner,
            height: corner,
            cursor: SystemMouseCursors.resizeUpRightDownLeft,
            edge: 'topRight',
          ),
          _edge(
            bottom: 0,
            left: 0,
            width: corner,
            height: corner,
            cursor: SystemMouseCursors.resizeUpRightDownLeft,
            edge: 'bottomLeft',
          ),
          _edge(
            bottom: 0,
            right: 0,
            width: corner,
            height: corner,
            cursor: SystemMouseCursors.resizeUpLeftDownRight,
            edge: 'bottomRight',
          ),
        ],
      ),
    );
  }
}

/// Slim draggable strip used by screens that do not render the hub shell
/// (first-run onboarding and the telemetry choice).
class _WindowTitleStrip extends StatelessWidget {
  const _WindowTitleStrip();

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF111114);
    const fg = Color(0xFF9A9AA3);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => WindowChrome.startDrag(),
      onDoubleTap: () => WindowChrome.toggleMaximize(),
      child: Container(
        height: 36,
        color: bg,
        padding: const EdgeInsets.only(left: 14, right: 4),
        child: Row(
          children: [
            const Icon(Icons.auto_awesome, size: 14, color: fg),
            const SizedBox(width: 8),
            const Text(
              'Antigravity',
              style: TextStyle(
                fontSize: 12.5,
                color: fg,
                decoration: TextDecoration.none,
                fontWeight: FontWeight.w500,
              ),
            ),
            const Spacer(),
            _StripControl(
              icon: Icons.remove,
              tooltip: 'Minimize',
              onTap: WindowChrome.minimize,
            ),
            ValueListenableBuilder<bool>(
              valueListenable: WindowChrome.maximized,
              builder: (context, max, _) => _StripControl(
                icon: max ? Icons.filter_none : Icons.crop_square,
                iconSize: max ? 12 : 10,
                tooltip: max ? 'Restore' : 'Maximize',
                onTap: WindowChrome.toggleMaximize,
              ),
            ),
            _StripControl(
              icon: Icons.close,
              iconSize: 15,
              tooltip: 'Close',
              danger: true,
              onTap: WindowChrome.close,
            ),
          ],
        ),
      ),
    );
  }
}

class _StripControl extends StatefulWidget {
  final IconData icon;
  final double iconSize;
  final String tooltip;
  final bool danger;
  final VoidCallback onTap;

  const _StripControl({
    required this.icon,
    this.iconSize = 14,
    required this.tooltip,
    this.danger = false,
    required this.onTap,
  });

  @override
  State<_StripControl> createState() => _StripControlState();
}

class _StripControlState extends State<_StripControl> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            width: 38,
            height: 28,
            decoration: BoxDecoration(
              color: _hover
                  ? (widget.danger
                        ? const Color(0xFFE5484D)
                        : const Color(0x14FFFFFF))
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: widget.iconSize,
              color: const Color(0xFFC9C9CF),
            ),
          ),
        ),
      ),
    );
  }
}

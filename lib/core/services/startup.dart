import 'dart:convert';
import 'dart:io';

/// Process-local startup timing used by the cold-start probe (PERF-01).
/// A marker file is only written when `ANTIGRAVITY_STARTUP_MARKER` is set, so
/// normal runs do no extra work.
class StartupTrace {
  static final Stopwatch elapsed = Stopwatch();
  static int? firstFrameEpochMs;
  static int? mainElapsedMs;
  static bool _recorded = false;

  static void start() {
    elapsed
      ..reset()
      ..start();
  }

  static void recordFirstFrame() {
    if (_recorded) return;
    _recorded = true;
    firstFrameEpochMs = DateTime.now().millisecondsSinceEpoch;
    mainElapsedMs = elapsed.elapsedMilliseconds;
    final marker = Platform.environment['ANTIGRAVITY_STARTUP_MARKER'];
    if (marker == null || marker.trim().isEmpty) return;
    try {
      File(marker).writeAsStringSync(
        jsonEncode({
          'firstFrameEpochMs': firstFrameEpochMs,
          'mainElapsedMs': mainElapsedMs,
        }),
      );
    } catch (_) {
      // Diagnostics must never break startup.
    }
  }
}

/// Whether the app window is currently active/resumed. Background polling
/// timers check this so an unfocused or minimized window does not keep
/// capturing screenshots or firing due schedules (PERF-02).
class AppActivity {
  static bool active = true;

  static void set(bool value) {
    active = value;
  }
}

import 'dart:math' as math;

/// Tracks output token throughput for the title-bar speed readout and graph.
///
/// Each model call begins a fresh measurement; [addTokens] updates the running
/// average as chunks arrive and [setReportedOutput] refines it when the provider
/// reports exact usage. [history] keeps a bounded list of samples for the
/// sparkline. The clock is injectable so tests are deterministic.
class TokenSpeedTracker {
  final int maxSamples;
  final int sampleIntervalMs;
  final int Function()? _nowMs;

  int _startMs = 0;
  int _lastSampleMs = 0;
  int _estimatedTokens = 0;
  int? _reportedTokens;
  bool _running = false;

  double tokensPerSecond = 0;
  double peakTokensPerSecond = 0;
  final List<double> _history = [];

  TokenSpeedTracker({
    this.maxSamples = 60,
    this.sampleIntervalMs = 150,
    int Function()? nowMs,
  }) : _nowMs = nowMs;

  List<double> get history => List.unmodifiable(_history);

  bool get running => _running;

  int _now() => _nowMs?.call() ?? DateTime.now().millisecondsSinceEpoch;

  void begin() {
    _startMs = _now();
    _lastSampleMs = 0;
    _estimatedTokens = 0;
    _reportedTokens = null;
    tokensPerSecond = 0;
    peakTokensPerSecond = 0;
    _history.clear();
    _running = true;
  }

  void addTokens(int tokens) {
    if (!_running || tokens <= 0) return;
    _estimatedTokens += tokens;
    _refresh(force: false);
  }

  void setReportedOutput(int tokens) {
    if (!_running || tokens <= 0) return;
    _reportedTokens = tokens;
    _refresh(force: false);
  }

  void finish() {
    if (!_running) return;
    _refresh(force: true);
    _running = false;
  }

  void reset() {
    _running = false;
    _estimatedTokens = 0;
    _reportedTokens = null;
    tokensPerSecond = 0;
    peakTokensPerSecond = 0;
    _history.clear();
  }

  void _refresh({required bool force}) {
    final total = _reportedTokens ?? _estimatedTokens;
    if (total <= 0) return;
    final rawMs = _now() - _startMs;
    final elapsedMs = rawMs < 1 ? 1 : rawMs;
    final speed = total / (elapsedMs / 1000.0);
    tokensPerSecond = speed;
    peakTokensPerSecond = math.max(peakTokensPerSecond, speed);
    if (force ||
        _history.isEmpty ||
        rawMs - _lastSampleMs >= sampleIntervalMs) {
      _history.add(speed);
      if (_history.length > maxSamples) _history.removeAt(0);
      _lastSampleMs = rawMs < 0 ? 0 : rawMs;
    }
  }
}

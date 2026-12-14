/// Client-side feature flags. The shipped hub gets these from a server (Mendel)
/// and caches them; override here through Settings or the `AGY_FLAG_*` env.
class FeatureFlags {
  final Map<String, bool> overrides;

  FeatureFlags([Map<String, bool>? overrides]) : overrides = overrides ?? {};

  static const Map<String, bool> defaults = {
    'web_search': true,
    'image_generation': false,
    'notebook': true,
    'workflow': true,
    'schedules': true,
    'memory': true,
    'skills': true,
    'inbox': true,
    'computer_use': false,
    'ssh_remote': true,
    'browser_stream': false,
    'battle_mode': true,
    'auto_update': true,
    'telemetry': false,
    'mcp_app_views': false,
  };

  bool isEnabled(String key) {
    final override = overrides[key];
    if (override != null) return override;
    return defaults[key] ?? false;
  }

  void set(String key, bool value) => overrides[key] = value;

  void clear(String key) => overrides.remove(key);

  String describe() {
    final buffer = StringBuffer();
    for (final key in defaults.keys) {
      buffer.writeln('- $key: ${isEnabled(key) ? 'on' : 'off'}');
    }
    return buffer.toString().trimRight();
  }

  Map<String, dynamic> toJson() => {'overrides': overrides};

  factory FeatureFlags.fromJson(Map<String, dynamic>? json) {
    final raw = json?['overrides'];
    final values = <String, bool>{};
    if (raw is Map) {
      for (final entry in raw.entries) {
        if (entry.value is bool) values[entry.key.toString()] = entry.value as bool;
      }
    }
    return FeatureFlags(values);
  }
}

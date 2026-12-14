/// Minimal YAML front-matter reader for skill and agent definition files.
/// Supports the subset the Antigravity formats use: `key: value`, quoted
/// strings, booleans and comma or bracket lists. It is deliberately not a
/// general YAML parser.
class FrontMatter {
  final Map<String, String> fields;
  final String body;

  const FrontMatter(this.fields, this.body);

  static FrontMatter parse(String source) {
    final normalized = source.replaceAll('\r\n', '\n');
    if (!normalized.startsWith('---\n')) {
      return FrontMatter(const {}, normalized);
    }
    final end = normalized.indexOf('\n---', 3);
    if (end < 0) return FrontMatter(const {}, normalized);
    final header = normalized.substring(4, end);
    final body = normalized.substring(end + 4).replaceFirst(RegExp(r'^\n'), '');
    final fields = <String, String>{};
    for (final line in header.split('\n')) {
      final match = RegExp(r'^([A-Za-z0-9_-]+)\s*:\s*(.*)$').firstMatch(line);
      if (match == null) continue;
      fields[match.group(1)!.toLowerCase()] = _clean(match.group(2)!);
    }
    return FrontMatter(fields, body);
  }

  static String _clean(String raw) {
    var value = raw.trim();
    if (value.length >= 2) {
      final first = value[0];
      final last = value[value.length - 1];
      if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
        value = value.substring(1, value.length - 1);
      }
    }
    return value;
  }

  List<String> list(String key) {
    final raw = fields[key];
    if (raw == null || raw.trim().isEmpty) return const [];
    var value = raw.trim();
    if (value.startsWith('[') && value.endsWith(']')) {
      value = value.substring(1, value.length - 1);
    }
    return value
        .split(',')
        .map((e) {
          var text = e.trim();
          if (text.length >= 2) {
            final quoted = text.startsWith('"') && text.endsWith('"');
            final single = text.startsWith("'") && text.endsWith("'");
            if (quoted || single) text = text.substring(1, text.length - 1);
          }
          return text.trim();
        })
        .where((e) => e.isNotEmpty)
        .toList();
  }
}

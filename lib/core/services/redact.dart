/// Secret redaction for logs, terminal output, tool results and persisted run
/// state.
///
/// Two layers stack: exact values the app holds (API keys, MCP headers) are
/// registered as literals, and well-known credential shapes are scrubbed by
/// pattern so output the model caused to be printed (an env dump, a curl
/// header, a git remote with a token) does not land in a card, a transcript or
/// a crash journal.
///
/// Redaction is for *display and persistence*; it is not applied to file
/// contents the agent writes, because rewriting source code is corruption.
library;

class Redactor {
  static const String replacement = '[REDACTED]';

  /// Values shorter than this are too generic to scrub safely (a key of "1"
  /// would replace every digit).
  static const int minLiteralLength = 8;

  final Set<String> _literals = {};

  /// Matches where the entire hit is the credential.
  static final List<RegExp> _wholePatterns = [
    RegExp(r'\bsk-[A-Za-z0-9_\-]{16,}'),
    RegExp(r'\bAIza[0-9A-Za-z_\-]{30,}'),
    RegExp(r'\bgh[pousr]_[A-Za-z0-9]{20,}'),
    RegExp(r'\bgithub_pat_[A-Za-z0-9_]{20,}'),
    RegExp(r'\bxox[abprs]-[A-Za-z0-9\-]{10,}'),
    RegExp(r'\bAKIA[0-9A-Z]{16}\b'),
    RegExp(r'\beyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}'),
  ];

  /// Matches where group 1 is a label to keep and group 2 is the secret.
  static final List<RegExp> _labelPatterns = [
    RegExp(r'((?i:bearer)\s+)([A-Za-z0-9._~+/\-]{12,}=*)'),
    RegExp(
      '((?i:(?:api[_-]?key|access[_-]?token|refresh[_-]?token|client[_-]?secret'
      '|secret[_-]?key|password|passwd|authorization)\\s*[:=]\\s*["\']?))'
      '([^\\s"\',;]{8,})',
    ),
  ];

  /// `scheme://user:password@host` — group 1 is the user name.
  static final RegExp _urlUserInfo =
      RegExp(r'://([^:/@\s]+):([^@/\s]+)@');

  bool get isEmpty => _literals.isEmpty;

  int get literalCount => _literals.length;

  /// Registers a known secret. Blank and very short values are ignored.
  void register(String? secret) {
    final value = secret?.trim() ?? '';
    if (value.length < minLiteralLength) return;
    _literals.add(value);
  }

  void registerAll(Iterable<String?> secrets) {
    for (final secret in secrets) {
      register(secret);
    }
  }

  void clear() => _literals.clear();

  String redact(String input) {
    if (input.isEmpty) return input;
    var output = input;
    if (_literals.isNotEmpty) {
      final ordered = _literals.toList()
        ..sort((a, b) => b.length.compareTo(a.length));
      for (final secret in ordered) {
        if (output.contains(secret)) {
          output = output.replaceAll(secret, replacement);
        }
      }
    }
    for (final pattern in _wholePatterns) {
      output = output.replaceAll(pattern, replacement);
    }
    for (final pattern in _labelPatterns) {
      output = output.replaceAllMapped(
        pattern,
        (match) => '${match.group(1) ?? ''}$replacement',
      );
    }
    output = output.replaceAllMapped(
      _urlUserInfo,
      (match) => '://${match.group(1)}:$replacement@',
    );
    return output;
  }

  /// Redacts every string leaf of a JSON-like map, preserving structure.
  Map<String, dynamic> redactJson(Map<String, dynamic> input) {
    dynamic walk(dynamic value) {
      if (value is String) return redact(value);
      if (value is Map) {
        return value.map((key, item) => MapEntry('$key', walk(item)));
      }
      if (value is List) return value.map(walk).toList();
      return value;
    }

    return (walk(input) as Map).cast<String, dynamic>();
  }
}

/// Process-wide redactor. Services that already hold a [Redactor] should use
/// that instance; this one is for ad-hoc logging (terminal, hooks, launch).
final Redactor globalRedactor = Redactor();

/// Convenience for log lines that may contain a credential.
String redactSecrets(String value) => globalRedactor.redact(value);

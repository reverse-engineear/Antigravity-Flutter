/// Content-level secret scanning for files the agent reads.
///
/// [ToolRunner] masks files by *name* (`.env`, `id_rsa`, `*.pem`), which
/// misses the common case: a token pasted into a source file, a config under a
/// harmless name, or a private key in a `.txt`. This scanner looks at the
/// bytes instead, names each hit by line, and produces a masked copy so the
/// model sees the shape of the file without the credential value ever entering
/// its context.
///
/// Masking is for *reads only*. Writes still go to the real file; a caller
/// that needs to change a nearby line uses `edit_file` with the surrounding
/// text rather than the masked value.
library;

/// One credential-shaped value found in a file.
class SecretHit {
  /// 1-based line number.
  final int line;

  /// Human label, e.g. "OpenAI API key" or "password assignment".
  final String label;

  const SecretHit(this.line, this.label);

  @override
  String toString() => 'line $line: $label';
}

/// A detected set plus the masked text it applies to.
class SecretScan {
  final List<SecretHit> hits;
  final String masked;

  const SecretScan(this.hits, this.masked);

  bool get isEmpty => hits.isEmpty;

  /// Distinct labels in first-seen order, for a compact notice.
  List<String> get labels {
    final seen = <String>[];
    for (final hit in hits) {
      if (!seen.contains(hit.label)) seen.add(hit.label);
    }
    return seen;
  }

  static const SecretScan empty = SecretScan([], '');

  static const String _placeholder = '[REDACTED]';

  /// Values that look like a credential slot but are examples, templates or
  /// interpolations. Masking these would teach the model nothing and would
  /// garble ordinary source code.
  static bool _isPlaceholder(String value) {
    final v = value.trim().toLowerCase();
    if (v.isEmpty) return true;
    if (v.length < 8) return true;
    if (v.contains(r'$') || v.contains('{{') || v.contains('<')) return true;
    if (v.contains('...') || v.contains('***')) return true;
    const words = {
      'password',
      'passwd',
      'secret',
      'changeme',
      'change_me',
      'example',
      'placeholder',
      'your-key-here',
      'your_key_here',
      'todo',
      'null',
      'true',
      'false',
      'undefined',
    };
    return words.contains(v) || v.startsWith('xxxx') || v.startsWith('your_');
  }

  /// `(label, pattern)` where the whole match is the secret, or where group 1
  /// is a prefix to keep and group 2 is the value (patterns flagged `keep`).
  static final List<({String label, RegExp pattern, bool keep})> _patterns = [
    (
      label: 'PEM private key header',
      pattern: RegExp(
        r'-----BEGIN (?:RSA |EC |DSA |OPENSSH |PGP )?PRIVATE KEY(?: BLOCK)?-----',
      ),
      keep: false,
    ),
    (
      label: 'Anthropic API key',
      pattern: RegExp(r'\bsk-ant-[A-Za-z0-9_\-]{20,}'),
      keep: false,
    ),
    (
      label: 'OpenAI API key',
      pattern: RegExp(r'\bsk-(?:proj-)?[A-Za-z0-9_\-]{20,}'),
      keep: false,
    ),
    (
      label: 'Google API key',
      pattern: RegExp(r'\bAIza[0-9A-Za-z_\-]{30,}'),
      keep: false,
    ),
    (
      label: 'AWS access key id',
      pattern: RegExp(r'\bAKIA[0-9A-Z]{16}\b'),
      keep: false,
    ),
    (
      label: 'GitHub token',
      pattern: RegExp(r'\bgh[pousr]_[A-Za-z0-9]{20,}'),
      keep: false,
    ),
    (
      label: 'GitHub token',
      pattern: RegExp(r'\bgithub_pat_[A-Za-z0-9_]{20,}'),
      keep: false,
    ),
    (
      label: 'Slack token',
      pattern: RegExp(r'\bxox[abprs]-[A-Za-z0-9\-]{10,}'),
      keep: false,
    ),
    (
      label: 'Stripe secret key',
      pattern: RegExp(r'\b(?:sk|rk)_live_[A-Za-z0-9]{10,}'),
      keep: false,
    ),
    (
      label: 'JWT',
      pattern: RegExp(
        r'\beyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}',
      ),
      keep: false,
    ),
    (
      label: 'Bearer token',
      pattern: RegExp(r'((?i:bearer)\s+)([A-Za-z0-9._~+/\-]{12,}=*)'),
      keep: true,
    ),
    (
      label: 'credential assignment',
      pattern: RegExp(
        '((?i:(?:api[_-]?key|access[_-]?token|refresh[_-]?token'
        '|client[_-]?secret|secret[_-]?key|password|passwd|auth[_-]?token'
        '|private[_-]?key)\\s*[:=]\\s*["\']?))([^\\s"\',;]{8,})',
      ),
      keep: true,
    ),
    (
      label: 'URL with password',
      pattern: RegExp(r'(://[^:/@\s]+:)([^@/\s]+)(@)'),
      keep: true,
    ),
  ];

  /// Scans [text] and returns the hits and a masked copy. At most [maxHits]
  /// lines are reported; masking still covers the whole file.
  static SecretScan scan(String text, {int maxHits = 20}) {
    if (text.isEmpty) return SecretScan(const [], text);
    final hits = <SecretHit>[];
    final output = <String>[];
    final lines = text.split('\n');
    var inPemBlock = false;
    for (var index = 0; index < lines.length; index++) {
      var line = lines[index];
      final lineNumber = index + 1;
      var changed = false;

      if (inPemBlock) {
        // Base64 body and the END marker: keep the marker recognisable, mask
        // the material. A truncated block (no END) stays masked to EOF.
        if (line.contains('-----END')) {
          inPemBlock = false;
        } else {
          line = line.trim().isEmpty ? line : _placeholder;
          changed = true;
          if (hits.length < maxHits) {
            hits.add(SecretHit(lineNumber, 'private key material'));
          }
        }
        output.add(line);
        continue;
      }

      for (final rule in _patterns) {
        line = line.replaceAllMapped(rule.pattern, (match) {
          if (rule.keep) {
            final value = match.groupCount >= 2 ? match.group(2) ?? '' : '';
            final tail = match.groupCount >= 3 ? match.group(3) ?? '' : '';
            if (_isPlaceholder(value)) return match.group(0) ?? '';
            if (!changed && hits.length < maxHits) {
              hits.add(SecretHit(lineNumber, rule.label));
            }
            changed = true;
            return '${match.group(1) ?? ''}$_placeholder$tail';
          }
          final value = match.group(0) ?? '';
          if (!changed && hits.length < maxHits) {
            hits.add(SecretHit(lineNumber, rule.label));
          }
          changed = true;
          if (rule.label == 'PEM private key header') inPemBlock = true;
          return _placeholder;
        });
      }

      if (inPemBlock && !changed && hits.length < maxHits) {
        hits.add(SecretHit(lineNumber, 'PEM private key header'));
      }
      output.add(line);
    }
    return SecretScan(hits, output.join('\n'));
  }
}

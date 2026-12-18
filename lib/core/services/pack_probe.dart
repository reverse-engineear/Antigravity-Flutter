import 'rules.dart';

/// Outcome of sending a pack's own `probe` prompt to the model it names.
///
/// This is evidence, not a promise: a reply that carries the pack's expected
/// words shows the instructions reached the model and shaped its answer in that
/// one exchange. A refusal, an error or a missing keyword is reported as such.
class PackProbeResult {
  final String reply;
  final List<String> matched;
  final List<String> missing;
  final String error;

  const PackProbeResult({
    this.reply = '',
    this.matched = const [],
    this.missing = const [],
    this.error = '',
  });

  bool get hasError => error.trim().isNotEmpty;

  /// Pass requires a non-empty reply and every expected word. A pack with no
  /// `expect:` line only has to answer at all.
  bool get ok => !hasError && reply.trim().isNotEmpty && missing.isEmpty;

  String get summary {
    if (hasError) return 'Probe failed: $error';
    if (reply.trim().isEmpty) {
      return 'Probe failed: the model returned no text.';
    }
    if (missing.isEmpty) {
      return matched.isEmpty
          ? 'Probe passed: the model answered with text.'
          : 'Probe passed: reply contains ${matched.join(', ')}.';
    }
    final expected = [...matched, ...missing];
    return 'Probe failed: reply is missing '
        '${missing.join(', ')} (checked: ${expected.join(', ')}).';
  }
}

/// Checks [reply] against the pack's `expect:` words. Comparison is
/// case-insensitive and substring-based, because a model rarely quotes a
/// keyword with identical punctuation.
PackProbeResult evaluatePackProbe(RuleFile pack, String reply) {
  final text = reply.toLowerCase();
  final matched = <String>[];
  final missing = <String>[];
  for (final keyword in pack.keywords) {
    if (text.contains(keyword.toLowerCase())) {
      matched.add(keyword);
    } else {
      missing.add(keyword);
    }
  }
  return PackProbeResult(reply: reply, matched: matched, missing: missing);
}

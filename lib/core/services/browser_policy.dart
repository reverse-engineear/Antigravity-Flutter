import 'egress.dart';

/// Per-domain navigation policy for agent-driven browser tools.
///
/// Patterns use the egress allowlist syntax (`example.com`, `*.example.com`,
/// `example.com:8443`). A match in [blocked] always denies. When [allowed] is
/// non-empty, only matching hosts are reachable; an empty allow list means
/// "any host that is not blocked".
class BrowserDomainPolicy {
  final List<EgressHostRule> allowed;
  final List<EgressHostRule> blocked;

  const BrowserDomainPolicy({this.allowed = const [], this.blocked = const []});

  static const BrowserDomainPolicy open = BrowserDomainPolicy();

  static List<EgressHostRule> _parse(String raw) {
    final rules = <EgressHostRule>[];
    for (final line in raw.split(RegExp(r'[\n,]'))) {
      final rule = EgressHostRule.parse(line);
      if (rule != null) rules.add(rule);
    }
    return rules;
  }

  factory BrowserDomainPolicy.parse({
    required String allowed,
    required String blocked,
  }) {
    return BrowserDomainPolicy(
      allowed: _parse(allowed),
      blocked: _parse(blocked),
    );
  }

  bool get isOpen => allowed.isEmpty && blocked.isEmpty;

  /// Checks one navigation target. Non-HTTP(S) schemes such as `about:blank`
  /// are internal browser URLs and pass; `javascript:` and `data:` are denied
  /// so a URL cannot smuggle script past the domain policy.
  EgressDecision checkUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return EgressDecision.deny('Invalid URL: $raw');
    if (uri.scheme == 'about' && uri.path == 'blank') {
      return const EgressDecision.allow();
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      return EgressDecision.deny(
        'Browser navigation is limited to http/https: $raw',
      );
    }
    for (final rule in blocked) {
      if (rule.matches(uri)) {
        return EgressDecision.deny(
          'Blocked by browser domain policy: ${uri.host} matches ${rule.host}'
          '${rule.port == null ? '' : ':${rule.port}'}.',
        );
      }
    }
    if (allowed.isNotEmpty && !allowed.any((rule) => rule.matches(uri))) {
      return EgressDecision.deny(
        'Host "${uri.host}" is not in the browser allowed domains.',
      );
    }
    return const EgressDecision.allow();
  }
}

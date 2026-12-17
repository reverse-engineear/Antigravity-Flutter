/// Network egress policy shared by the tool runner, the browser tool and the
/// sandbox. Pure functions so the decision table is testable without sockets.
library;

class EgressDecision {
  final bool allowed;
  final String reason;

  const EgressDecision.allow([this.reason = ''])
      : allowed = true;

  const EgressDecision.deny(this.reason) : allowed = false;

  @override
  String toString() => allowed ? 'allow${reason.isEmpty ? '' : ': $reason'}'
      : 'deny: $reason';
}

/// A host pattern from the allowlist: `example.com`, `*.example.com`,
/// `example.com:8443`, or a URL whose scheme/path are ignored.
class EgressHostRule {
  final String host;
  final int? port;
  final bool wildcard;

  const EgressHostRule({
    required this.host,
    this.port,
    this.wildcard = false,
  });

  static EgressHostRule? parse(String raw) {
    var value = raw.trim().toLowerCase();
    if (value.isEmpty || value.startsWith('#')) return null;
    if (value.contains('://')) {
      final uri = Uri.tryParse(value);
      if (uri == null) return null;
      final host = uri.host;
      if (host.isEmpty) return null;
      return EgressHostRule(
        host: host.startsWith('*.') ? host.substring(2) : host,
        port: uri.hasPort ? uri.port : null,
        wildcard: host.startsWith('*.'),
      );
    }
    // Drop a path but keep host:port.
    final slash = value.indexOf('/');
    if (slash >= 0) value = value.substring(0, slash);
    int? port;
    var host = value;
    final colon = value.lastIndexOf(':');
    if (colon > 0 && value.indexOf(']') < colon) {
      final parsed = int.tryParse(value.substring(colon + 1));
      if (parsed != null) {
        port = parsed;
        host = value.substring(0, colon);
      }
    }
    final wildcard = host.startsWith('*.');
    if (wildcard) host = host.substring(2);
    if (host.isEmpty) return null;
    return EgressHostRule(host: host, port: port, wildcard: wildcard);
  }

  bool matches(Uri uri) {
    final target = uri.host.toLowerCase();
    if (target.isEmpty) return false;
    final hostMatches = wildcard
        ? target == host || target.endsWith('.$host')
        : target == host;
    if (!hostMatches) return false;
    if (port == null) return true;
    final effective = uri.hasPort
        ? uri.port
        : uri.scheme == 'https'
            ? 443
            : 80;
    return effective == port;
  }
}

/// Tool-level network policy.
///
/// * With [blockByDefault] off, every HTTP(S) request is allowed. A non-empty
///   [allowedHosts] still narrows it to those patterns.
/// * With [blockByDefault] on, only tools listed in [allowedTools] may use the
///   network, and only hosts matching [allowedHosts]. An empty host list means
///   nothing is reachable.
/// * [proxy] is `host:port` or `http://host:port`; requests to loopback always
///   go direct.
class EgressPolicy {
  final bool blockByDefault;
  final List<EgressHostRule> allowedHosts;
  final Set<String> allowedTools;
  final String proxy;
  final String invalidProxy;

  const EgressPolicy({
    this.blockByDefault = false,
    this.allowedHosts = const [],
    this.allowedTools = const {},
    this.proxy = '',
    this.invalidProxy = '',
  });

  static const EgressPolicy open = EgressPolicy();

  factory EgressPolicy.fromSettings({
    required bool blockByDefault,
    required String allowedHosts,
    required String allowedTools,
    required String proxy,
  }) {
    final rules = <EgressHostRule>[];
    for (final line in allowedHosts.split(RegExp(r'[\n,]'))) {
      final rule = EgressHostRule.parse(line);
      if (rule != null) rules.add(rule);
    }
    final tools = <String>{};
    for (final line in allowedTools.split(RegExp(r'[\n,]'))) {
      final value = line.trim().toLowerCase();
      if (value.isNotEmpty && !value.startsWith('#')) tools.add(value);
    }
    var normalizedProxy = '';
    var invalidProxy = '';
    final rawProxy = proxy.trim();
    if (rawProxy.isNotEmpty) {
      final withScheme = rawProxy.contains('://')
          ? rawProxy
          : 'http://$rawProxy';
      final uri = Uri.tryParse(withScheme);
      if (uri == null ||
          uri.host.isEmpty ||
          (uri.scheme != 'http' && uri.scheme != 'https')) {
        invalidProxy = 'Proxy "$rawProxy" is not http://host:port; requests go direct.';
      } else if (uri.userInfo.isNotEmpty) {
        invalidProxy =
            'Proxy credentials in the URL are not supported; requests go direct.';
      } else {
        normalizedProxy = '${uri.host}:${uri.port == 0 ? 8080 : uri.port}';
      }
    }
    return EgressPolicy(
      blockByDefault: blockByDefault,
      allowedHosts: List.unmodifiable(rules),
      allowedTools: Set.unmodifiable(tools),
      proxy: normalizedProxy,
      invalidProxy: invalidProxy,
    );
  }

  /// Matches a tool name against the allowlist. `browser` covers every
  /// `browser_*` tool and `mcp` covers `mcp__*`.
  bool toolAllowed(String tool) {
    if (!blockByDefault) return true;
    if (allowedTools.contains(tool)) return true;
    for (final allowed in allowedTools) {
      if (tool.startsWith('${allowed}_')) return true;
      if (tool.startsWith(allowed)) return true;
    }
    return false;
  }

  EgressDecision checkTool(String tool) {
    if (toolAllowed(tool)) return const EgressDecision.allow();
    return EgressDecision.deny(
      'Egress policy: $tool is not allowed to use the network while '
      '*Block network by default* is on. Add "$tool" to the allowed tools in '
      'Settings > General > Network access rules.',
    );
  }

  EgressDecision check(Uri uri, {required String tool}) {
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      return EgressDecision.deny(
        'Egress policy: only http and https URLs are allowed (got '
        '"${uri.scheme}").',
      );
    }
    final toolDecision = checkTool(tool);
    if (!toolDecision.allowed) return toolDecision;
    if (allowedHosts.isNotEmpty) {
      for (final rule in allowedHosts) {
        if (rule.matches(uri)) return const EgressDecision.allow();
      }
      return EgressDecision.deny(
        'Egress policy: ${uri.host} is not in the allowed hosts. Add it in '
        'Settings > General > Network access rules or clear the list.',
      );
    }
    if (blockByDefault) {
      return EgressDecision.deny(
        'Egress policy: no hosts are allowlisted while *Block network by '
        'default* is on. Add ${uri.host} to the allowed hosts.',
      );
    }
    return const EgressDecision.allow();
  }

  static bool isLoopback(String host) =>
      host == 'localhost' ||
      host == '127.0.0.1' ||
      host == '::1' ||
      host.endsWith('.localhost');

  /// `HttpClient.findProxy` callback value, or null for a direct connection.
  String? findProxy(Uri uri) {
    if (proxy.isEmpty || isLoopback(uri.host)) return null;
    return 'PROXY $proxy';
  }

  String get summary {
    if (invalidProxy.isNotEmpty) return invalidProxy;
    final parts = <String>[
      blockByDefault ? 'block by default' : 'allow by default',
      if (allowedHosts.isNotEmpty)
        '${allowedHosts.length} host rule(s)',
      if (proxy.isNotEmpty) 'proxy $proxy',
    ];
    return parts.join(' · ');
  }
}

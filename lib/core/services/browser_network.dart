import 'dart:convert';
import 'dart:io';

import 'egress.dart';

/// Resolved browser proxy: explicit `browserProxy` wins, else the egress proxy.
class BrowserProxyConfig {
  final String proxy;
  final String invalid;

  const BrowserProxyConfig({this.proxy = '', this.invalid = ''});

  factory BrowserProxyConfig.resolve({
    required String configured,
    String fallback = '',
  }) {
    final raw = configured.trim().isNotEmpty
        ? configured.trim()
        : fallback.trim();
    if (raw.isEmpty) return const BrowserProxyConfig();
    final policy = EgressPolicy.fromSettings(
      blockByDefault: false,
      allowedHosts: '',
      allowedTools: 'web_fetch,browser',
      proxy: raw,
    );
    if (policy.invalidProxy.isNotEmpty) {
      return BrowserProxyConfig(invalid: policy.invalidProxy);
    }
    return BrowserProxyConfig(proxy: policy.proxy);
  }

  bool get isConfigured => proxy.isNotEmpty;
}

/// Host patterns for basic-auth auto-fill (`example.com`, `*.example.com`,
/// `example.com:8443`; URLs are reduced to their host). Credentials are only
/// offered when the challenge host matches one of these patterns.
List<EgressHostRule> parseBrowserAuthHosts(String raw) {
  final rules = <EgressHostRule>[];
  for (final line in raw.split(RegExp(r'[\n,]'))) {
    final rule = EgressHostRule.parse(line);
    if (rule != null) rules.add(rule);
  }
  return rules;
}

bool browserAuthHostMatches(List<EgressHostRule> rules, Uri? uri) {
  if (rules.isEmpty || uri == null) return false;
  return rules.any((rule) => rule.matches(uri));
}

/// Generates the Chromium `AutoSelectCertificateForUrls` policy. Each line is
/// an http(s) origin pattern such as `https://example.com` or
/// `https://[*.]example.com`; `#` starts a comment. An optional issuer common
/// name restricts the picked certificate to that issuer.
({String? json, String? error}) buildAutoSelectCertificatePolicy(
  String patterns, {
  String issuerCommonName = '',
}) {
  final entries = <String>[];
  final issuer = issuerCommonName.trim();
  for (final rawLine in patterns.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.contains(RegExp(r'\s'))) {
      return (json: null, error: 'Invalid certificate URL pattern: $line');
    }
    final check = line.replaceAll('[*.]', 'wildcard.');
    final uri = Uri.tryParse(check);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return (
        json: null,
        error:
            'Certificate URL patterns must be http(s) origins: $line '
            '(for example https://example.com or https://[*.]example.com).',
      );
    }
    final entry = <String, dynamic>{'pattern': line};
    if (issuer.isNotEmpty) {
      entry['filter'] = {
        'ISSUER': {'CN': issuer},
      };
    }
    entries.add(jsonEncode(entry));
  }
  if (entries.isEmpty) return (json: null, error: null);
  return (
    json: const JsonEncoder.withIndent(
      '  ',
    ).convert({'AutoSelectCertificateForUrls': entries}),
    error: null,
  );
}

/// Default Linux policy locations read by Chrome and Chromium. macOS and
/// Windows use different registries/plists; callers get an actionable message
/// there instead of a silent no-op.
List<String> defaultAutoSelectCertificatePolicyPaths() {
  if (!Platform.isLinux) return const [];
  return const [
    '/etc/opt/chrome/policies/managed/antigravity.json',
    '/etc/chromium/policies/managed/antigravity.json',
  ];
}

class CertificatePolicySync {
  final bool ok;
  final String message;
  final List<String> written;
  final List<String> errors;

  const CertificatePolicySync({
    required this.ok,
    required this.message,
    this.written = const [],
    this.errors = const [],
  });
}

/// Writes (or removes, when no patterns remain) the Chromium auto-select
/// client-certificate policy. [paths] is injectable for tests.
Future<CertificatePolicySync> syncAutoSelectCertificatePolicy({
  required String patterns,
  String issuerCommonName = '',
  List<String>? paths,
}) async {
  final built = buildAutoSelectCertificatePolicy(
    patterns,
    issuerCommonName: issuerCommonName,
  );
  if (built.error != null) {
    return CertificatePolicySync(ok: false, message: built.error!);
  }
  final targets = paths ?? defaultAutoSelectCertificatePolicyPaths();
  if (targets.isEmpty) {
    return CertificatePolicySync(
      ok: false,
      message:
          'Automatic policy installation is implemented for Linux. '
                  'Use the generated value with Chrome\'s AutoSelectCertificateForUrls '
                  'policy on this platform.\n${built.json ?? ''}'
              .trim(),
    );
  }
  final written = <String>[];
  final errors = <String>[];
  if (built.json == null) {
    var removed = 0;
    for (final path in targets) {
      try {
        final file = File(path);
        if (await file.exists()) {
          await file.delete();
          removed++;
        }
      } catch (error) {
        errors.add('$path: $error');
      }
    }
    return CertificatePolicySync(
      ok: errors.isEmpty,
      message: errors.isEmpty
          ? 'Client-certificate policy cleared ($removed file${removed == 1 ? '' : 's'} removed).'
          : 'Could not clear some policy files: ${errors.join('; ')}.',
      written: written,
      errors: errors,
    );
  }
  for (final path in targets) {
    try {
      final file = File(path);
      await file.parent.create(recursive: true);
      await file.writeAsString('${built.json}\n');
      written.add(path);
    } catch (error) {
      errors.add('$path: $error');
    }
  }
  if (written.isEmpty) {
    return CertificatePolicySync(
      ok: false,
      message:
          'Could not write the client-certificate policy. Grant write access '
          'to the Chromium policy directory or install the generated JSON '
          'manually. ${errors.join('; ')}',
      errors: errors,
    );
  }
  return CertificatePolicySync(
    ok: true,
    message: errors.isEmpty
        ? 'Client-certificate policy written to ${written.join(', ')}. Restart the browser to apply it.'
        : 'Policy written to ${written.join(', ')}; failures: ${errors.join('; ')}.',
    written: written,
    errors: errors,
  );
}

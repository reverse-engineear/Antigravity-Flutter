import 'dart:convert';

import 'package:http/http.dart' as http;

class SearchHit {
  final String title;
  final String url;
  final String snippet;

  const SearchHit(this.title, this.url, this.snippet);

  String get asLine => '- $title\n  $url${snippet.isEmpty ? '' : '\n  $snippet'}';
}

/// Keyless web search and readable-page extraction. Uses DuckDuckGo's HTML
/// endpoint so the feature works without a search API key, matching the shipped
/// `search_web` tool's behavior rather than a stub.
class WebGateway {
  final http.Client client;
  final Duration timeout;

  WebGateway({http.Client? client, this.timeout = const Duration(seconds: 25)})
      : client = client ?? http.Client();

  Future<List<SearchHit>> search(String query, {int limit = 8}) async {
    final response = await client
        .post(
          Uri.parse('https://html.duckduckgo.com/html/'),
          headers: const {
            'content-type': 'application/x-www-form-urlencoded',
            'user-agent':
                'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
                    '(KHTML, like Gecko) Chrome/124.0 Safari/537.36',
            'accept-language': 'en-US,en;q=0.9',
          },
          body: {'q': query, 'kl': 'us-en'},
        )
        .timeout(timeout);

    if (response.statusCode >= 400) {
      throw StateError('Search failed with HTTP ${response.statusCode}.');
    }
    return parseResults(response.body, limit: limit);
  }

  static List<SearchHit> parseResults(String html, {int limit = 8}) {
    final hits = <SearchHit>[];
    final anchor = RegExp(
      r'<a[^>]*class="result__a"[^>]*href="([^"]+)"[^>]*>(.*?)</a>',
      dotAll: true,
      caseSensitive: false,
    );
    for (final match in anchor.allMatches(html)) {
      if (hits.length >= limit) break;
      final url = normalizeResultUrl(match.group(1) ?? '');
      final title = stripHtml(match.group(2) ?? '');
      if (url.isEmpty || title.isEmpty) continue;
      var snippet = '';
      final tail = html.substring(match.end, (match.end + 4000).clamp(0, html.length));
      final snippetMatch = RegExp(
        r'class="result__snippet"[^>]*>(.*?)</(?:a|div|td)>',
        dotAll: true,
        caseSensitive: false,
      ).firstMatch(tail);
      if (snippetMatch != null) {
        snippet = stripHtml(snippetMatch.group(1) ?? '');
      }
      hits.add(SearchHit(title, url, snippet));
    }
    return hits;
  }

  static String normalizeResultUrl(String raw) {
    var url = raw.trim();
    if (url.startsWith('//')) url = 'https:$url';
    final parsed = Uri.tryParse(url);
    if (parsed != null && parsed.queryParameters['uddg'] != null) {
      return parsed.queryParameters['uddg']!;
    }
    return url;
  }

  /// Fetches a page and returns its readable text: scripts, styles, tags and
  /// entities collapsed into paragraphs with the source URL preserved.
  Future<String> read(String url, {int maxChars = 24000}) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      throw StateError('Invalid URL: $url');
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw StateError('Only http and https URLs can be read.');
    }
    final response = await client.get(
      uri,
      headers: const {
        'user-agent':
            'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/124.0 Safari/537.36',
        'accept': 'text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.5',
      },
    ).timeout(timeout);
    if (response.statusCode >= 400) {
      throw StateError('HTTP ${response.statusCode} for $url');
    }
    final type = response.headers['content-type'] ?? '';
    var text = utf8.decode(response.bodyBytes, allowMalformed: true);
    if (type.contains('html') || text.toLowerCase().contains('<html')) {
      text = htmlToText(text);
    }
    if (text.length > maxChars) {
      text = '${text.substring(0, maxChars)}\n… truncated';
    }
    return text.trim();
  }

  static String htmlToText(String html) {
    var text = html
        .replaceAll(
          RegExp(r'<(script|style|noscript|svg)[^>]*>.*?</\1>',
              dotAll: true, caseSensitive: false),
          ' ',
        )
        .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ' ')
        .replaceAll(RegExp(r'<(br|/p|/div|/li|/h[1-6]|/tr)[^>]*>',
            caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), ' ');
    text = decodeEntities(text);
    text = text
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r' *\n *'), '\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return text.trim();
  }

  static String stripHtml(String html) => decodeEntities(
        html.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' '),
      ).trim();

  static String decodeEntities(String text) {
    const named = {
      'amp': '&',
      'lt': '<',
      'gt': '>',
      'quot': '"',
      'apos': "'",
      'nbsp': ' ',
      'hellip': '…',
      'mdash': '—',
      'ndash': '–',
      'rsquo': "'",
      'lsquo': "'",
      'ldquo': '"',
      'rdquo': '"',
    };
    return text.replaceAllMapped(
      RegExp(r'&(#x?[0-9a-fA-F]+|[a-zA-Z]+);'),
      (match) {
        final value = match.group(1)!;
        if (value.startsWith('#x') || value.startsWith('#X')) {
          final code = int.tryParse(value.substring(2), radix: 16);
          return code == null ? match.group(0)! : String.fromCharCode(code);
        }
        if (value.startsWith('#')) {
          final code = int.tryParse(value.substring(1));
          return code == null ? match.group(0)! : String.fromCharCode(code);
        }
        return named[value.toLowerCase()] ?? match.group(0)!;
      },
    );
  }
}

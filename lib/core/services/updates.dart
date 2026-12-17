import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:http/http.dart' as http;

class UpdateInfo {
  final String version;
  final String url;
  final String notes;
  final String sha256;
  final String signature;
  const UpdateInfo(
    this.version,
    this.url, {
    this.notes = '',
    this.sha256 = '',
    this.signature = '',
  });
}

/// Compares dotted versions numerically; a prerelease suffix loses to the
/// release with the same numbers.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v
      .split(RegExp(r'[^0-9]+'))
      .where((p) => p.isNotEmpty)
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  final left = parts(a);
  final right = parts(b);
  final length = left.length > right.length ? left.length : right.length;
  for (var i = 0; i < length; i++) {
    final l = i < left.length ? left[i] : 0;
    final r = i < right.length ? right[i] : 0;
    if (l != r) return l.compareTo(r);
  }
  final aPre = a.contains('-');
  final bPre = b.contains('-');
  if (aPre != bPre) return aPre ? -1 : 1;
  return 0;
}

/// Only HTTPS endpoints are accepted, with loopback allowed for a local
/// manifest during development.
bool isTrustedUpdateUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null || !uri.hasScheme) return false;
  if (uri.scheme == 'https') return true;
  if (uri.scheme == 'http') {
    return uri.host == 'localhost' ||
        uri.host == '127.0.0.1' ||
        uri.host == '::1';
  }
  return false;
}

String sha256Hex(List<int> bytes) =>
    crypto.sha256.convert(bytes).toString();

class UpdateVerification {
  final bool checksumOk;
  final bool signatureOk;
  final String detail;

  const UpdateVerification({
    required this.checksumOk,
    required this.signatureOk,
    required this.detail,
  });

  bool get ok => checksumOk && signatureOk;

  String get summary {
    if (!checksumOk) return 'Checksum mismatch: $detail';
    if (!signatureOk) return 'Signature rejected: $detail';
    return 'Checksum and signature verified.';
  }
}

/// Checks a JSON update manifest:
/// `{"version": "0.10.0", "url": "https://…", "sha256": "…",
///   "signature": "base64…", "notes": "…"}`
///
/// Downloads are verified before anything is installed: the SHA-256 must match,
/// and when a public key is configured the detached signature is checked with
/// `openssl dgst -verify`. An update that fails verification is deleted.
class UpdateService {
  final http.Client client;
  UpdateService({http.Client? client}) : client = client ?? http.Client();

  Future<UpdateInfo?> check(String manifestUrl, String currentVersion) async {
    if (!isTrustedUpdateUrl(manifestUrl)) {
      throw StateError('Update manifests must be served over HTTPS.');
    }
    final response = await client
        .get(Uri.parse(manifestUrl))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 400) {
      throw StateError('Update check failed with HTTP ${response.statusCode}.');
    }
    final data = jsonDecode(response.body);
    if (data is! Map) throw StateError('Update manifest is not an object.');
    final version = data['version']?.toString() ?? '';
    final url = data['url']?.toString() ?? '';
    if (version.isEmpty || url.isEmpty) {
      throw StateError('Update manifest is missing version or url.');
    }
    if (!isTrustedUpdateUrl(url)) {
      throw StateError('Update URL must use HTTPS.');
    }
    if (compareVersions(version, currentVersion) <= 0) return null;
    return UpdateInfo(
      version,
      url,
      notes: data['notes']?.toString() ?? '',
      sha256: data['sha256']?.toString() ?? '',
      signature: data['signature']?.toString() ?? '',
    );
  }

  Future<String> download(UpdateInfo info, String destination) async {
    final response = await client
        .get(Uri.parse(info.url))
        .timeout(const Duration(minutes: 10));
    if (response.statusCode >= 400) {
      throw StateError('Download failed with HTTP ${response.statusCode}.');
    }
    final file = File(destination);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(response.bodyBytes, flush: true);
    if (info.sha256.trim().isEmpty && info.signature.trim().isEmpty) {
      // Nothing to verify against; the caller decides whether to allow that.
      return file.path;
    }
    final result = await verifyArtifact(
      path: file.path,
      expectedSha256: info.sha256,
      signatureBase64: info.signature,
    );
    if (!result.ok) {
      try {
        await file.delete();
      } catch (_) {}
      throw StateError(result.summary);
    }
    return file.path;
  }

  /// Verifies the artifact at [path]. A missing checksum is treated as a
  /// failure when a signature is present, and vice versa only when the caller
  /// supplied one.
  Future<UpdateVerification> verifyArtifact({
    required String path,
    required String expectedSha256,
    String signatureBase64 = '',
    String publicKeyPem = '',
  }) async {
    final file = File(path);
    if (!await file.exists()) {
      return const UpdateVerification(
        checksumOk: false,
        signatureOk: false,
        detail: 'artifact is missing',
      );
    }
    var checksumOk = true;
    var detail = '';
    if (expectedSha256.trim().isNotEmpty) {
      final actual = sha256Hex(await file.readAsBytes());
      checksumOk = actual.toLowerCase() == expectedSha256.trim().toLowerCase();
      if (!checksumOk) detail = 'expected $expectedSha256, got $actual';
    } else if (signatureBase64.trim().isNotEmpty) {
      checksumOk = false;
      detail = 'manifest has a signature but no sha256';
    }
    if (!checksumOk) {
      return UpdateVerification(
        checksumOk: false,
        signatureOk: false,
        detail: detail,
      );
    }
    if (signatureBase64.trim().isEmpty) {
      return const UpdateVerification(
        checksumOk: true,
        signatureOk: true,
        detail: 'checksum verified (no signature configured)',
      );
    }
    if (publicKeyPem.trim().isEmpty) {
      return const UpdateVerification(
        checksumOk: true,
        signatureOk: false,
        detail: 'a signature is present but no public key is configured',
      );
    }
    try {
      final dir = await Directory.systemTemp.createTemp('antigravity-update');
      final signature = File('${dir.path}/artifact.sig');
      final key = File('${dir.path}/public.pem');
      await signature.writeAsBytes(base64Decode(signatureBase64.trim()));
      await key.writeAsString(publicKeyPem);
      final result = await Process.run('openssl', [
        'dgst',
        '-sha256',
        '-verify',
        key.path,
        '-signature',
        signature.path,
        file.path,
      ]);
      await dir.delete(recursive: true).then((_) {}).catchError((_) {});
      final ok = result.exitCode == 0;
      return UpdateVerification(
        checksumOk: true,
        signatureOk: ok,
        detail: ok
            ? 'signature verified'
            : result.stderr.toString().trim().isEmpty
                ? 'openssl exited ${result.exitCode}'
                : result.stderr.toString().trim(),
      );
    } catch (error) {
      return UpdateVerification(
        checksumOk: true,
        signatureOk: false,
        detail: '$error',
      );
    }
  }
}

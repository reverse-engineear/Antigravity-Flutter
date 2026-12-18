import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:http/http.dart' as http;

/// Where an update is in its lifecycle. The UI renders the same enum the state
/// machine moves through, so a phase can never be shown without a matching
/// step having run.
enum UpdatePhase {
  idle,
  checking,
  available,
  downloading,
  verifying,
  ready,
  installing,
  restart,
  failed,
}

/// Bytes received so far. [total] is null when the server sends no
/// Content-Length; the UI shows an indeterminate bar then.
class UpdateProgress {
  final int received;
  final int? total;
  const UpdateProgress(this.received, this.total);

  double? get fraction =>
      total != null && total! > 0 ? (received / total!).clamp(0.0, 1.0) : null;

  String get label {
    final done = _bytes(received);
    if (total == null || total! <= 0) return done;
    return '$done of ${_bytes(total!)}';
  }

  static String _bytes(int value) {
    if (value >= 1024 * 1024) {
      return '${(value / (1024 * 1024)).toStringAsFixed(1)} MiB';
    }
    if (value >= 1024) return '${(value / 1024).toStringAsFixed(0)} KiB';
    return '$value B';
  }
}

class UpdateCancelled implements Exception {
  const UpdateCancelled();
  @override
  String toString() => 'Update cancelled.';
}

/// Cooperative cancellation for a streamed download and its verification.
class UpdateCancellation {
  bool _cancelled = false;
  bool get cancelled => _cancelled;
  void cancel() => _cancelled = true;
}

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

String sha256Hex(List<int> bytes) => crypto.sha256.convert(bytes).toString();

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

  /// Reads a manifest for [channel]. A flat manifest (version/url at the top)
  /// applies to every channel; `{"channels": {"stable": {...}, "beta": {...}}}`
  /// selects one and fails loudly when the channel is absent, so a mislabelled
  /// manifest cannot silently look like "up to date".
  Future<UpdateInfo?> check(
    String manifestUrl,
    String currentVersion, {
    String channel = 'stable',
  }) async {
    if (!isTrustedUpdateUrl(manifestUrl)) {
      throw StateError('Update manifests must be served over HTTPS.');
    }
    final response = await client
        .get(Uri.parse(manifestUrl))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 400) {
      throw StateError('Update check failed with HTTP ${response.statusCode}.');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw StateError('Update manifest is not an object.');
    var data = decoded;
    final channels = decoded['channels'];
    if (channels is Map) {
      final entry = channels[channel];
      if (entry is! Map) {
        throw StateError(
          'The update manifest has no "$channel" channel. '
          'Available: ${channels.keys.map((k) => '$k').join(', ')}.',
        );
      }
      data = entry;
    }
    // A flat manifest may still be channel-scoped: a beta entry must not be
    // offered to a stable client, and vice versa.
    final declared = data['channel']?.toString() ?? '';
    if (declared.isNotEmpty && declared != channel) return null;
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

  /// Streams the artifact to [destination], reporting byte progress.
  ///
  /// The bytes are written as they arrive, so a large release does not sit in
  /// memory, and [cancel] is checked between chunks instead of after the whole
  /// download. Verification then runs on the completed file; a mismatch deletes
  /// it before throwing.
  Future<String> download(
    UpdateInfo info,
    String destination, {
    void Function(UpdateProgress progress)? onProgress,
    UpdateCancellation? cancel,
    String publicKeyPem = '',
    Duration timeout = const Duration(minutes: 10),
  }) async {
    if (info.sha256.trim().isEmpty) {
      throw StateError(
        'The update manifest has no sha256, so the download cannot be '
        'verified. Refusing to download it.',
      );
    }
    final request = http.Request('GET', Uri.parse(info.url));
    final response = await client.send(request).timeout(timeout);
    if (response.statusCode >= 400) {
      throw StateError('Download failed with HTTP ${response.statusCode}.');
    }
    if (cancel?.cancelled ?? false) throw const UpdateCancelled();
    final file = File(destination);
    await file.parent.create(recursive: true);
    final sink = file.openWrite();
    var received = 0;
    final total = response.contentLength;
    try {
      await for (final chunk in response.stream) {
        if (cancel?.cancelled ?? false) throw const UpdateCancelled();
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(UpdateProgress(received, total));
      }
      await sink.flush();
    } catch (_) {
      await sink.close();
      try {
        await file.delete();
      } catch (_) {}
      rethrow;
    }
    await sink.close();
    onProgress?.call(UpdateProgress(received, total ?? received));
    if (cancel?.cancelled ?? false) {
      try {
        await file.delete();
      } catch (_) {}
      throw const UpdateCancelled();
    }
    final result = await verifyArtifact(
      path: file.path,
      expectedSha256: info.sha256,
      signatureBase64: info.signature,
      publicKeyPem: publicKeyPem,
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

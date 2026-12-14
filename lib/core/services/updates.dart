import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

class UpdateInfo {
  final String version;
  final String url;
  final String notes;
  const UpdateInfo(this.version, this.url, {this.notes = ''});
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

/// Checks a JSON update manifest of the form
/// `{"version": "0.5.0", "url": "https://…", "notes": "…"}` and downloads the
/// artifact next to the running app. Installer integration stays with the
/// platform package (tarball or store).
class UpdateService {
  final http.Client client;
  UpdateService({http.Client? client}) : client = client ?? http.Client();

  Future<UpdateInfo?> check(String manifestUrl, String currentVersion) async {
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
    if (compareVersions(version, currentVersion) <= 0) return null;
    return UpdateInfo(version, url, notes: data['notes']?.toString() ?? '');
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
    await file.writeAsBytes(response.bodyBytes);
    return file.path;
  }
}

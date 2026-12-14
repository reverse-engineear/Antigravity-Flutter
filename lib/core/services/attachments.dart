import 'dart:io';

import '../models/models.dart';

const Map<String, String> _imageMimes = {
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
};

String imageMimeFor(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0) return 'application/octet-stream';
  return _imageMimes[path.substring(dot + 1).toLowerCase()] ??
      'application/octet-stream';
}

bool isImagePath(String path) => imageMimeFor(path).startsWith('image/');

/// Validates a user-picked file and wraps it as an attachment. Returns null
/// with a reason when the file is missing or too large (8 MB cap).
Future<({Attachment? attachment, String? error})> loadAttachment(
  String workspace,
  String path, {
  int maxBytes = 8 * 1024 * 1024,
}) async {
  final absolute = File(path).isAbsolute || workspace.trim().isEmpty
      ? path
      : '$workspace/$path';
  final file = File(absolute);
  if (!await file.exists()) {
    return (attachment: null, error: 'File not found: $path');
  }
  final stat = await file.stat();
  if (stat.size > maxBytes) {
    return (
      attachment: null,
      error: 'File is larger than 8 MB.',
    );
  }
  final name = absolute.replaceAll('\\', '/').split('/').last;
  return (
    attachment: Attachment(
      path: File(path).isAbsolute ? path : absolute,
      name: name,
      mime: imageMimeFor(name),
    ),
    error: null,
  );
}

/// Reads attachment bytes for the provider request. Missing files are skipped
/// rather than failing the whole turn.
Future<List<int>?> readAttachmentBytes(Attachment attachment) async {
  try {
    final file = File(attachment.path);
    if (!await file.exists()) return null;
    return await file.readAsBytes();
  } catch (_) {
    return null;
  }
}

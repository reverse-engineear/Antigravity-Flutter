import 'dart:convert';
import 'dart:io';

import 'permissions.dart';
import 'storage.dart';

/// Renders the structured audit trail as CSV. Every field is quoted when it
/// contains a comma, quote or newline; embedded newlines are kept inside a
/// quoted cell so one event stays one CSV record.
String auditCsv(List<AuditEvent> events) {
  String esc(String value) {
    final clean = value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    if (clean.contains(',') || clean.contains('"') || clean.contains('\n')) {
      return '"${clean.replaceAll('"', '""')}"';
    }
    return clean;
  }

  final buffer = StringBuffer(
    'time,tool,scope,action,source,reason,conversationId\n',
  );
  for (final event in events) {
    buffer.writeln(
      [
        event.time.toUtc().toIso8601String(),
        event.tool,
        event.scope,
        event.action,
        event.source,
        event.reason,
        event.conversationId,
      ].map(esc).join(','),
    );
  }
  return buffer.toString();
}

/// Renders the trail as pretty JSON with an export timestamp.
String auditJson(List<AuditEvent> events) {
  return const JsonEncoder.withIndent('  ').convert({
    'exportedAt': DateTime.now().toUtc().toIso8601String(),
    'events': events.map((event) => event.toJson()).toList(),
  });
}

/// Writes `audit.csv` or `audit.json` into the app's data directory and
/// returns the file so the UI can show its path. Existing exports are replaced.
Future<File> writeAuditExport({
  required PermissionStore store,
  required Storage storage,
  required String format,
}) async {
  await storage.ensureDirectory();
  final dir = storage.directoryPath;
  if (dir == null) {
    throw StateError('No writable app data directory for the audit export.');
  }
  final normalized = format.trim().toLowerCase();
  final isCsv = normalized == 'csv';
  final file = File('$dir/audit.${isCsv ? 'csv' : 'json'}');
  final content = isCsv ? auditCsv(store.trail) : auditJson(store.trail);
  await file.writeAsString(content, flush: true);
  return file;
}

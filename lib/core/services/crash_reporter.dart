/// Local crash reporting with consent.
///
/// A crash is written to `crash.json` synchronously, because an async write can
/// be lost when the process is going down. Nothing leaves the machine on its
/// own: after a restart the shell shows a bar with the scrubbed report, and the
/// user decides whether to copy it, bundle it or discard it.
///
/// Payloads pass through [Redactor] patterns and the home directory is
/// rewritten to `~`, so a stack trace that mentions a token or a path does not
/// leak it. At most five records are kept.
library;

import 'dart:convert';
import 'dart:io';

import './redact.dart';

class CrashRecord {
  final DateTime at;
  final String kind;
  final String message;
  final String stack;
  final String appVersion;
  final String platform;

  const CrashRecord({
    required this.at,
    required this.kind,
    required this.message,
    required this.stack,
    required this.appVersion,
    required this.platform,
  });

  Map<String, dynamic> toJson() => {
        'at': at.toUtc().toIso8601String(),
        'kind': kind,
        'message': message,
        'stack': stack,
        'appVersion': appVersion,
        'platform': platform,
      };

  static CrashRecord? fromJson(Map<String, dynamic> json) {
    final at = DateTime.tryParse(json['at']?.toString() ?? '');
    if (at == null) return null;
    return CrashRecord(
      at: at,
      kind: json['kind']?.toString() ?? 'unknown',
      message: json['message']?.toString() ?? '',
      stack: json['stack']?.toString() ?? '',
      appVersion: json['appVersion']?.toString() ?? '',
      platform: json['platform']?.toString() ?? '',
    );
  }
}

class CrashReporter {
  static const String fileName = 'crash.json';
  static const int maxRecords = 5;
  static const int maxMessage = 4000;
  static const int maxStack = 20000;

  static Directory? _directory;
  static String _version = '';
  static final Redactor _redactor = Redactor();

  static List<CrashRecord> records = const [];

  /// Reads an existing report from [directory] and remembers where to write the
  /// next one. Safe to call with an empty directory (tests, memory storage).
  static void install({
    required String directory,
    required String appVersion,
  }) {
    _version = appVersion;
    _directory = directory.trim().isEmpty ? null : Directory(directory);
    records = _read();
  }

  /// Writes the report synchronously. Re-entrant crashes are bounded: write
  /// failures are swallowed rather than hiding the original error.
  static void record(
    Object error,
    StackTrace? stack, {
    String kind = 'uncaught',
  }) {
    final directory = _directory;
    if (directory == null) return;
    try {
      final home =
          Platform.environment['HOME'] ??
              Platform.environment['USERPROFILE'] ??
              '';
      String scrub(String value, int cap) {
        final redacted = _redactor.redact(value);
        final withHome = home.isEmpty
            ? redacted
            : redacted.replaceAll(home, '~');
        return withHome.length <= cap
            ? withHome
            : '${withHome.substring(0, cap)}\n… truncated';
      }

      final record = CrashRecord(
        at: DateTime.now().toUtc(),
        kind: kind,
        message: scrub('$error', maxMessage),
        stack: scrub(stack?.toString() ?? '', maxStack),
        appVersion: _version,
        platform: '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      );
      final next = [...records, record];
      while (next.length > maxRecords) {
        next.removeAt(0);
      }
      records = next;
      if (!directory.existsSync()) directory.createSync(recursive: true);
      final file = File('${directory.path}/$fileName');
      file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'crashes': next.map((item) => item.toJson()).toList(),
        }),
      );
      if (!Platform.isWindows) {
        Process.runSync('chmod', ['600', file.path]);
      }
    } catch (_) {
      // The process is already failing; never mask the original error.
    }
  }

  static List<CrashRecord> _read() {
    final directory = _directory;
    if (directory == null) return const [];
    try {
      final file = File('${directory.path}/$fileName');
      if (!file.existsSync()) return const [];
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return const [];
      final raw = decoded['crashes'];
      if (raw is! List) return const [];
      return [
        for (final item in raw)
          if (item is Map)
            if (CrashRecord.fromJson(item.cast<String, dynamic>())
                case final record?)
              record,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// The newest unreviewed report, or null.
  static CrashRecord? get latest {
    final list = records;
    return list.isEmpty ? null : list.last;
  }

  /// The scrubbed text the user sees before choosing to share anything.
  static String preview(CrashRecord record) {
    final buffer = StringBuffer()
      ..writeln('Antigravity ${record.appVersion}')
      ..writeln('${record.at.toLocal().toIso8601String()} · ${record.kind}')
      ..writeln(record.platform)
      ..writeln()
      ..writeln(record.message.trim());
    if (record.stack.trim().isNotEmpty) {
      buffer
        ..writeln()
        ..writeln(record.stack.trim());
    }
    return buffer.toString().trimRight();
  }

  /// Removes [record] (or the newest when omitted). Returns the remaining
  /// count so the UI can refresh.
  static int discard([CrashRecord? record]) {
    final target = record ?? latest;
    if (target == null) return records.length;
    final next = List<CrashRecord>.from(records);
    // Prefer object identity: two crashes recorded within one clock tick can
    // share a timestamp, and discarding one must not remove the other.
    var index = next.lastIndexWhere((item) => identical(item, target));
    if (index < 0) {
      index = next.lastIndexWhere(
            (item) =>
        item.at == target.at &&
            item.kind == target.kind &&
            item.message == target.message &&
            item.stack == target.stack,
      );
    }
    if (index >= 0) next.removeAt(index);
    records = next;
    _write();
    return records.length;
  }

  static void clear() {
    records = const [];
    _write();
  }

  static void _write() {
    final directory = _directory;
    if (directory == null) return;
    try {
      final file = File('${directory.path}/$fileName');
      if (records.isEmpty) {
        if (file.existsSync()) file.deleteSync();
        return;
      }
      if (!directory.existsSync()) directory.createSync(recursive: true);
      file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'crashes': records.map((item) => item.toJson()).toList(),
        }),
      );
    } catch (_) {}
  }
}

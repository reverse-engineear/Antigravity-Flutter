/// One-click diagnostics bundle for support.
///
/// The bundle contains the app version, platform, effective settings, the run
/// journal, usage counters and recent tool-output logs. It never contains
/// conversations, credentials, the vault index, OAuth tokens or unsaved editor
/// buffers. Everything that is included passes through [Redactor], and the
/// user's home directory is rewritten to `~` before zipping.
///
/// A bundle is only written when the caller explicitly asks (the Settings
/// action shows what is included first); there is no automatic upload.
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

import './redact.dart';
import './storage.dart';

class SupportBundleResult {
  final String path;
  final int bytes;
  final List<String> entries;
  final int redactions;

  const SupportBundleResult({
    required this.path,
    required this.bytes,
    required this.entries,
    required this.redactions,
  });
}

class SupportBundle {
  /// Storage files that are safe to include, with a per-file byte cap.
  static const List<String> included = [
    'settings.json',
    'runs.json',
    'usage.json',
    'flags.json',
    'permissions.json',
  ];

  /// Named here so a future change that adds them to [included] has to argue
  /// with this list first.
  static const List<String> excluded = [
    'conversations.json',
    'secrets.json',
    'secrets.key',
    'mcp_oauth.json',
    'editor-recovery.json',
    'inbox.json',
  ];

  static const int maxFileBytes = 512 * 1024;
  static const int maxToolLogs = 10;
  static const int maxToolLogBytes = 200 * 1024;

  static Future<SupportBundleResult> write({
    required Storage storage,
    required Redactor redactor,
    required String appVersion,
    String destination = '',
    DateTime? now,
    Map<String, Object?> extra = const {},
  }) async {
    final at = (now ?? DateTime.now()).toUtc();
    await storage.ensureDirectory();
    final archive = Archive();
    final entries = <String>[];
    var redactions = 0;

    String scrub(String text) {
      final before = text;
      final after = redactor.redact(text);
      if (after != before) redactions++;
      return _scrubHome(after);
    }

    void add(String name, String content) {
      final text = scrub(content);
      final bytes = utf8.encode(text);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
      entries.add(name);
    }

    String read(String name) {
      if (!included.contains(name)) {
        throw ArgumentError('$name is not on the support-bundle allowlist');
      }
      final dir = storage.directoryPath;
      if (dir == null) return '';
      final file = File('$dir/$name');
      if (!file.existsSync()) return '';
      try {
        final stat = file.statSync();
        if (stat.size > maxFileBytes) {
          return '{"omitted":"$name is larger than $maxFileBytes bytes"}';
        }
        return file.readAsStringSync();
      } catch (_) {
        return '';
      }
    }

    add(
      'manifest.json',
      const JsonEncoder.withIndent('  ').convert({
        'app': 'antigravity_flutter',
        'version': appVersion,
        'generatedAt': at.toIso8601String(),
        'os': Platform.operatingSystem,
        'osVersion': Platform.operatingSystemVersion,
        'dart': Platform.version,
        'locale': Platform.localeName,
        'excluded': excluded,
        'notes':
            'Credentials, conversations, OAuth tokens and editor buffers are '
            'not included. Values in the files below are redacted.',
        ...extra,
      }),
    );

    for (final name in included) {
      final content = read(name);
      if (content.isEmpty) continue;
      add(name, content);
    }

    final logs = _recentToolLogs(storage);
    for (final log in logs) {
      add(log.name, log.text);
    }
    add('environment.txt', _environment());

    final encoder = ZipEncoder();
    final bytes = encoder.encode(archive) ?? <int>[];
    final targetDir = destination.trim().isEmpty
        ? '${storage.directoryPath ?? Directory.systemTemp.path}/support'
        : destination.trim();
    Directory(targetDir).createSync(recursive: true);
    final stamp = at
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    final path = '$targetDir/antigravity-support-$stamp.zip';
    final temp = File('$path.tmp');
    temp.writeAsBytesSync(bytes, flush: true);
    temp.renameSync(path);
    return SupportBundleResult(
      path: path,
      bytes: bytes.length,
      entries: entries,
      redactions: redactions,
    );
  }

  /// Recent tool-output logs are the most useful artifact when a command
  /// failed; cap count and size so a runaway `yes` log cannot bloat the zip.
  static List<({String name, String text})> _recentToolLogs(Storage storage) {
    final root = storage.directoryPath;
    if (root == null) return const [];
    final dir = Directory('$root/.antigravity/tool-output');
    if (!dir.existsSync()) return const [];
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.log'))
        .toList()
      ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    final result = <({String name, String text})>[];
    for (final file in files.take(maxToolLogs)) {
      try {
        final stat = file.statSync();
        final text = stat.size > maxToolLogBytes
            ? utf8.decode(
                file.openSync().readSync(maxToolLogBytes),
                allowMalformed: true,
              )
            : file.readAsStringSync();
        result.add((
          name: 'tool-output/${file.uri.pathSegments.last}',
          text: text,
        ));
      } catch (_) {}
    }
    return result;
  }

  static String _environment() {
    final buffer = StringBuffer()
      ..writeln('os: ${Platform.operatingSystem}')
      ..writeln('osVersion: ${Platform.operatingSystemVersion}')
      ..writeln('dart: ${Platform.version}')
      ..writeln('locale: ${Platform.localeName}')
      ..writeln('resolvedExecutable: ${Platform.resolvedExecutable}')
      ..writeln('numberOfProcessors: ${Platform.numberOfProcessors}');
    return buffer.toString();
  }

  static String _scrubHome(String text) {
    var result = text;
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '';
    if (home.length >= 4) {
      result = result.replaceAll(home, '~');
      // JSON-escaped form used inside serialized settings paths.
      result = result.replaceAll(home.replaceAll('\\', '\\\\'), '~');
    }
    return result;
  }
}

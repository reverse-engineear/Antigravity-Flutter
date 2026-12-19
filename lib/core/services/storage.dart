import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/models.dart';
import 'channel.dart';

/// JSON-file persistence with an in-memory fallback (web, tests).
///
/// Files hold API keys and conversation history, so on POSIX the directory is
/// created 0700 and every file is chmod'ed 0600 after writing. Without this the
/// default umask would leave keys readable by other local users.
class Storage {
  final Directory? _override;
  Directory? _dir;
  bool _memory = false;

  /// chmod on every write. Tests can turn it off: a temp directory does not
  /// need mode changes, and spawning `chmod` inside a fake-async widget test
  /// never completes. Production always leaves this on.
  final bool enforcePermissions;

  Storage({Directory? directory, this.enforcePermissions = true})
    : _override = directory;

  Future<void> _ensure() async {
    if (_dir != null || _memory) return;
    try {
      if (_override != null) {
        _dir = _override;
      } else {
        final support = await getApplicationSupportDirectory();
        // Stable and beta use different folders (and apps) so they coexist.
        _dir = Directory('${support.path}/${appDataFolderName()}');
      }
      if (!await _dir!.exists()) {
        await _dir!.create(recursive: true);
      }
      await _restrict(_dir!.path, '700');
    } catch (_) {
      _memory = true;
    }
  }

  /// Resolves and creates the support directory. Most callers go through
  /// [readJson]/[writeJson]; this is for services that need a real path (the
  /// support bundle, the tool-output log) before their first file operation.
  Future<void> ensureDirectory() => _ensure();

  Future<void> _restrict(String path, String mode) async {
    if (!enforcePermissions || Platform.isWindows) return;
    try {
      await Process.run('chmod', [mode, path]);
    } catch (_) {
      // A filesystem without chmod (FAT, some network mounts) still works.
    }
  }

  Future<File?> _file(String name) async {
    await _ensure();
    if (_memory || _dir == null) return null;
    return File('${_dir!.path}/$name');
  }

  Future<Map<String, dynamic>?> readJson(String name) async {
    try {
      final file = await _file(name);
      if (file == null || !await file.exists()) return null;
      return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> writeJson(String name, Map<String, dynamic> data) async {
    final file = await _file(name);
    if (file == null) return;
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
    await _restrict(file.path, '600');
  }

  /// Directory holding the JSON files, or null when running in memory.
  String? get directoryPath => _dir?.path;

  Future<String?> readText(String name) async {
    try {
      final file = await _file(name);
      if (file == null || !await file.exists()) return null;
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<bool> writeText(String name, String content) async {
    try {
      final file = await _file(name);
      if (file == null) return false;
      await file.writeAsString(content);
      await _restrict(file.path, '600');
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Writes JSON through a sibling temporary file and a rename, so a crash
  /// mid-write leaves the previous complete file instead of truncated JSON.
  /// The previous version is kept as `<name>.bak` after a successful write.
  Future<void> writeJsonAtomic(String name, Map<String, dynamic> data) async {
    await _ensure();
    if (_memory || _dir == null) return;
    final target = File('${_dir!.path}/$name');
    final temp = File('${_dir!.path}/$name.tmp');
    try {
      await temp.writeAsString(
        const JsonEncoder.withIndent('  ').convert(data),
        flush: true,
      );
      await _restrict(temp.path, '600');
      if (await target.exists()) {
        try {
          await target.copy('${target.path}.bak');
          await _restrict('${target.path}.bak', '600');
        } catch (_) {}
      }
      await temp.rename(target.path);
      await _restrict(target.path, '600');
    } catch (_) {
      try {
        if (await temp.exists()) await temp.delete();
      } catch (_) {}
    }
  }
}

class SettingsStore {
  final Storage storage;
  AppSettings settings = AppSettings();

  /// When true, credential fields are blanked before the JSON write because
  /// they live in an encrypted backend.
  bool stripSecrets = false;

  SettingsStore(this.storage);

  Future<void> load() async {
    final json = await storage.readJson('settings.json');
    if (json != null) settings = AppSettings.fromJson(json);
  }

  Future<void> save() {
    final data = settings.toJson();
    if (stripSecrets) {
      data['geminiApiKey'] = '';
      data['openaiApiKey'] = '';
      data['modelApiKeys'] = <String, String>{};
      data['browserProxyPassword'] = '';
      data['browserBasicAuthPassword'] = '';
    }
    return storage.writeJson('settings.json', data);
  }
}

class ConversationStore {
  final Storage storage;
  List<Conversation> conversations = [];

  ConversationStore(this.storage);

  Future<void> load() async {
    final json = await storage.readJson('conversations.json');
    if (json == null) return;
    conversations = (json['conversations'] as List? ?? [])
        .map((e) => Conversation.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
    conversations.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  Future<void> save() => storage.writeJson('conversations.json', {
    'conversations': conversations.map((c) => c.toJson()).toList(),
  });
}

/// Thin wrapper that lets the agent loop be paused/stopped from the UI.
class RunHandle {
  bool cancelled = false;
  void cancel() => cancelled = true;
}

class Debouncer {
  final Duration delay;
  Timer? _timer;

  Debouncer(this.delay);

  void run(void Function() action) {
    _timer?.cancel();
    _timer = Timer(delay, action);
  }

  void dispose() => _timer?.cancel();
}

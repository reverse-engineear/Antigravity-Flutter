import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/models.dart';

/// JSON-file persistence with an in-memory fallback (web, tests).
///
/// Files hold API keys and conversation history, so on POSIX the directory is
/// created 0700 and every file is chmod'ed 0600 after writing. Without this the
/// default umask would leave keys readable by other local users.
class Storage {
  final Directory? _override;
  Directory? _dir;
  bool _memory = false;

  Storage({Directory? directory}) : _override = directory;

  Future<void> _ensure() async {
    if (_dir != null || _memory) return;
    try {
      if (_override != null) {
        _dir = _override;
      } else {
        final support = await getApplicationSupportDirectory();
        _dir = Directory('${support.path}/antigravity_flutter');
      }
      if (!await _dir!.exists()) {
        await _dir!.create(recursive: true);
      }
      await _restrict(_dir!.path, '700');
    } catch (_) {
      _memory = true;
    }
  }

  static Future<void> _restrict(String path, String mode) async {
    if (Platform.isWindows) return;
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
}

class SettingsStore {
  final Storage storage;
  AppSettings settings = AppSettings();

  SettingsStore(this.storage);

  Future<void> load() async {
    final json = await storage.readJson('settings.json');
    if (json != null) settings = AppSettings.fromJson(json);
  }

  Future<void> save() => storage.writeJson('settings.json', settings.toJson());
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

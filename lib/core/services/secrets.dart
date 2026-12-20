/// Credential storage.
///
/// Preference order:
///
/// 1. **OS keyring** — libsecret (`secret-tool`) on Linux, Keychain
///    (`security`) on macOS. Values never touch the app's JSON.
/// 2. **Encrypted local file** — AES-256-CBC through the `openssl` CLI, with a
///    random 0600 key file next to it. Protects against backups, sync tools and
///    casual reads; it is not a keyring because the key sits on the same
///    machine.
/// 3. **Plain 0600 file** — last resort so the app still works. Reported
///    honestly as unencrypted.
///
/// Secrets are cached in memory for the running session. `settings.json` is
/// written without credentials once a backend that encrypts at rest is active.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../models/models.dart';
import './storage.dart';

class SecretMigration {
  final int moved;
  final int failed;
  final String backend;
  final bool encryptedAtRest;

  const SecretMigration({
    required this.moved,
    required this.failed,
    required this.backend,
    required this.encryptedAtRest,
  });

  bool get migrated => moved > 0 && failed == 0;

  String describe() {
    if (moved == 0 && failed == 0) {
      return 'No plaintext credentials to migrate.';
    }
    final tail = failed == 0 ? '' : ' ($failed could not be stored)';
    return 'Moved $moved credential(s) to $backend$tail.';
  }
}

abstract class SecretBackend {
  String get name;
  bool get encryptedAtRest;
  Future<bool> probe();
  Future<String?> read(String key);
  Future<bool> write(String key, String value);
  Future<bool> delete(String key);
}

/// Linux secret service through libsecret's `secret-tool`.
class LibSecretBackend implements SecretBackend {
  static const String _service = 'antigravity';

  @override
  String get name => 'system keyring (libsecret)';

  @override
  bool get encryptedAtRest => true;

  Future<ProcessResult> _run(List<String> args, {String? stdin}) async {
    final process = await Process.start('secret-tool', args);
    if (stdin != null) process.stdin.write(stdin);
    await process.stdin.close();
    final out = await process.stdout.transform(utf8.decoder).join();
    final err = await process.stderr.transform(utf8.decoder).join();
    return ProcessResult(process.pid, await process.exitCode, out, err);
  }

  @override
  Future<bool> probe() async {
    if (!Platform.isLinux) return false;
    try {
      final result = await _run([
        'lookup',
        'service',
        _service,
        'account',
        '__probe__',
      ]);
      final code = result.exitCode;
      if (code == 0 || code == 1) return true;
      final err = result.stderr.toString().toLowerCase();
      return !err.contains('dbus') && !err.contains('cannot autolaunch');
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> read(String key) async {
    try {
      final result = await _run([
        'lookup',
        'service',
        _service,
        'account',
        key,
      ]);
      if (result.exitCode != 0) return null;
      return result.stdout.toString();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> write(String key, String value) async {
    try {
      final result = await _run([
        'store',
        '--label',
        'Antigravity: $key',
        'service',
        _service,
        'account',
        key,
      ], stdin: value);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> delete(String key) async {
    try {
      final result = await _run(['clear', 'service', _service, 'account', key]);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}

/// macOS Keychain through the `security` CLI.
class MacKeychainBackend implements SecretBackend {
  static const String _service = 'antigravity';

  @override
  String get name => 'macOS Keychain';

  @override
  bool get encryptedAtRest => true;

  @override
  Future<bool> probe() async {
    if (!Platform.isMacOS) return false;
    try {
      final result = await Process.run('which', ['security']);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> read(String key) async {
    try {
      final result = await Process.run('security', [
        'find-generic-password',
        '-s',
        _service,
        '-a',
        key,
        '-w',
      ]);
      if (result.exitCode != 0) return null;
      return result.stdout.toString().trim();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> write(String key, String value) async {
    try {
      final result = await Process.run('security', [
        'add-generic-password',
        '-U',
        '-s',
        _service,
        '-a',
        key,
        '-w',
        value,
      ]);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> delete(String key) async {
    try {
      final result = await Process.run('security', [
        'delete-generic-password',
        '-s',
        _service,
        '-a',
        key,
      ]);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}

/// File-backed storage under the app directory.
///
/// With `openssl` present every value is encrypted with a random key file; the
/// key file is 0600, so this is at-rest encryption, not key isolation.
class FileSecretBackend implements SecretBackend {
  final Storage storage;
  final bool useOpenssl;
  final Map<String, String> _plain = {};
  bool _loaded = false;

  FileSecretBackend(this.storage, {required this.useOpenssl});

  static const String _fileName = 'secrets.json';
  static const String _keyName = 'secrets.key';

  @override
  String get name => useOpenssl
      ? 'encrypted file (AES-256-CBC, local key)'
      : 'plain file (0600, unencrypted)';

  @override
  bool get encryptedAtRest => useOpenssl;

  @override
  Future<bool> probe() async {
    if (!useOpenssl) return true;
    // Only select the encrypted file backend when the openssl CLI can actually
    // run; otherwise every write fails instead of falling back to the plain
    // file (e.g. on a stock Windows install without openssl on PATH).
    try {
      final result = await Process.run('openssl', ['version']);
      return result.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _key(bool create) async {
    final existing = await storage.readText(_keyName);
    if (existing != null && existing.trim().length >= 32) {
      return existing.trim();
    }
    if (!create) return null;
    final random = Random.secure();
    final key = base64Encode(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    await storage.writeText(_keyName, key);
    return key;
  }

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await storage.readText(_fileName);
    if (raw == null) return;
    try {
      _plain.addAll(
        (jsonDecode(raw) as Map).map((k, v) => MapEntry('$k', '$v')),
      );
    } catch (_) {}
  }

  Future<void> _save() async {
    await storage.writeText(
      _fileName,
      const JsonEncoder.withIndent('  ').convert(_plain),
    );
  }

  Future<String> _openssl(List<String> args, String input) async {
    final process = await Process.start('openssl', args);
    process.stdin.write(input);
    await process.stdin.close();
    final out = await process.stdout.transform(utf8.decoder).join();
    final err = await process.stderr.transform(utf8.decoder).join();
    final code = await process.exitCode;
    if (code != 0) throw StateError(err.trim());
    return out;
  }

  Future<String?> _decryptWith(String stored, String keyPath) async {
    try {
      final args = [
        'enc',
        '-d',
        '-aes-256-cbc',
        '-pbkdf2',
        '-a',
        '-A',
        '-pass',
        'file:$keyPath',
      ];
      final decoded = await _openssl(args, stored);
      return utf8.decode(base64Decode(decoded.trim()));
    } catch (_) {
      return null;
    }
  }

  Future<String?> _encryptWith(String value, String keyPath) async {
    final args = [
      'enc',
      '-aes-256-cbc',
      '-pbkdf2',
      '-a',
      '-A',
      '-salt',
      '-pass',
      'file:$keyPath',
    ];
    final encrypted = await _openssl(args, base64Encode(utf8.encode(value)));
    return encrypted.trim();
  }

  @override
  Future<String?> read(String key) async {
    await _load();
    final value = _plain[key];
    if (value == null) return null;
    if (!useOpenssl) return value;
    final dir = storage.directoryPath;
    if (dir == null) return null;
    final primary = await _decryptWith(value, '$dir/$_keyName');
    if (primary != null) return primary;
    // A rotation that stopped between the two renames leaves new data next to
    // the previous key. `secrets.key.new` holds the key that data was written
    // with, and `.bak` holds the previous key for the other half of the window.
    final next = await _decryptWith(value, '$dir/$_keyName.new');
    if (next != null) return next;
    return _decryptWith(value, '$dir/$_keyName.bak');
  }

  /// Re-encrypts every value under a fresh key. Returns false when the backend
  /// is not encrypted or a value cannot be read with the current key, so a
  /// half-rotation never destroys the only readable copy.
  Future<bool> rotateKey() async {
    if (!useOpenssl) return false;
    await _load();
    final dir = storage.directoryPath;
    if (dir == null) return false;
    final oldKey = await _key(false);
    if (oldKey == null) return false;

    final plain = <String, String>{};
    for (final entry in _plain.entries) {
      final value = await _decryptWith(entry.value, '$dir/$_keyName');
      if (value == null) return false;
      plain[entry.key] = value;
    }

    final random = Random.secure();
    const newKeyName = 'secrets.key.new';
    await storage.writeText(
      newKeyName,
      base64Encode(List<int>.generate(32, (_) => random.nextInt(256))),
    );
    final reencrypted = <String, String>{};
    for (final entry in plain.entries) {
      final encrypted = await _encryptWith(entry.value, '$dir/$newKeyName');
      if (encrypted == null) return false;
      reencrypted[entry.key] = encrypted;
    }

    // Keep the old key beside the new one until both files are in place.
    await storage.writeText('$_keyName.bak', oldKey);
    await storage.writeText(
      'secrets.json.new',
      const JsonEncoder.withIndent('  ').convert(reencrypted),
    );
    final json = File('$dir/secrets.json.new');
    await json.rename('$dir/$_fileName');
    final key = File('$dir/$newKeyName');
    await key.rename('$dir/$_keyName');
    _plain
      ..clear()
      ..addAll(reencrypted);
    return true;
  }

  @override
  Future<bool> write(String key, String value) async {
    await _load();
    var stored = value;
    if (useOpenssl) {
      try {
        if (await _key(true) == null) return false;
        final encrypted = await _encryptWith(
          value,
          '${storage.directoryPath}/$_keyName',
        );
        if (encrypted == null) return false;
        stored = encrypted;
      } catch (_) {
        return false;
      }
    }
    _plain[key] = stored;
    await _save();
    return true;
  }

  @override
  Future<bool> delete(String key) async {
    await _load();
    if (_plain.remove(key) == null) return true;
    await _save();
    return true;
  }
}

/// Windows DPAPI backend. Each value is encrypted for the current Windows
/// user with `ProtectedData` (CurrentUser scope) through PowerShell, so the
/// ciphertext in `secrets.dpapi.json` is unreadable to other users and to
/// backups moved to another account/machine.
class WindowsDpapiBackend implements SecretBackend {
  final Storage storage;
  final Map<String, String> _entries = {};
  bool _loaded = false;

  WindowsDpapiBackend(this.storage);

  static const String _fileName = 'secrets.dpapi.json';

  @override
  String get name => 'Windows DPAPI (per-user encrypted file)';

  @override
  bool get encryptedAtRest => true;

  Future<ProcessResult> _powershell(String script) => Process.run(
    'powershell',
    ['-NoProfile', '-NonInteractive', '-Command', script],
  );

  @override
  Future<bool> probe() async {
    if (!Platform.isWindows) return false;
    try {
      final result = await _powershell(
        'Add-Type -AssemblyName System.Security;'
        '\$b=[System.Security.Cryptography.ProtectedData]::Protect('
        '[byte[]](1,2,3),\$null,'
        '[System.Security.Cryptography.DataProtectionScope]::CurrentUser);'
        'if (\$b.Length -gt 0) { "ok" }',
      );
      return result.exitCode == 0 && result.stdout.toString().trim() == 'ok';
    } catch (_) {
      return false;
    }
  }

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await storage.readJson(_fileName);
    if (raw == null) return;
    for (final entry in raw.entries) {
      final value = entry.value;
      if (value is String && value.isNotEmpty) {
        _entries[entry.key] = value;
      }
    }
  }

  Future<void> _save() =>
      storage.writeJsonAtomic(_fileName, Map<String, dynamic>.from(_entries));

  Future<String?> _protect(String value) async {
    final input = base64Encode(utf8.encode(value));
    try {
      final result = await _powershell(
        'Add-Type -AssemblyName System.Security;'
        '\$b=[Convert]::FromBase64String("$input");'
        '\$p=[System.Security.Cryptography.ProtectedData]::Protect('
        '\$b,\$null,'
        '[System.Security.Cryptography.DataProtectionScope]::CurrentUser);'
        '[Convert]::ToBase64String(\$p)',
      );
      if (result.exitCode != 0) return null;
      final lines = result.stdout
          .toString()
          .split(RegExp(r'\r?\n'))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      return lines.isEmpty ? null : lines.last;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _unprotect(String value) async {
    try {
      final result = await _powershell(
        'Add-Type -AssemblyName System.Security;'
        '\$b=[Convert]::FromBase64String("$value");'
        '\$p=[System.Security.Cryptography.ProtectedData]::Unprotect('
        '\$b,\$null,'
        '[System.Security.Cryptography.DataProtectionScope]::CurrentUser);'
        '[Convert]::ToBase64String(\$p)',
      );
      if (result.exitCode != 0) return null;
      final lines = result.stdout
          .toString()
          .split(RegExp(r'\r?\n'))
          .map((line) => line.trim())
          .where((line) => line.isNotEmpty)
          .toList();
      if (lines.isEmpty) return null;
      return utf8.decode(base64Decode(lines.last));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> read(String key) async {
    await _load();
    final stored = _entries[key];
    if (stored == null) return null;
    return _unprotect(stored);
  }

  @override
  Future<bool> write(String key, String value) async {
    await _load();
    final encrypted = await _protect(value);
    if (encrypted == null) return false;
    _entries[key] = encrypted;
    try {
      await _save();
      return true;
    } catch (_) {
      _entries.remove(key);
      return false;
    }
  }

  @override
  Future<bool> delete(String key) async {
    await _load();
    if (_entries.remove(key) == null) return true;
    try {
      await _save();
      return true;
    } catch (_) {
      return false;
    }
  }
}

class SecretVault {
  final Storage storage;
  final List<SecretBackend>? _overrideBackends;

  SecretBackend? _backend;
  final Map<String, String> _cache = {};
  final Set<String> _index = {};
  bool _initialized = false;
  bool _loaded = false;

  SecretVault(this.storage, {List<SecretBackend>? backends})
    : _overrideBackends = backends;

  bool get initialized => _initialized;

  bool get isKeyring =>
      _backend is LibSecretBackend || _backend is MacKeychainBackend;

  bool get encryptedAtRest => _backend?.encryptedAtRest ?? false;

  /// Whether `settings.json` should be written without credential fields.
  bool get stripFromSettings => encryptedAtRest;

  String get backendName => _backend?.name ?? 'unavailable';

  /// The active backend, exposed for tests and the Settings read-out.
  SecretBackend? get backend => _backend;

  Map<String, String> get values => Map.unmodifiable(_cache);

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    final candidates =
        _overrideBackends ??
        <SecretBackend>[
          LibSecretBackend(),
          MacKeychainBackend(),
          WindowsDpapiBackend(storage),
          FileSecretBackend(storage, useOpenssl: true),
          FileSecretBackend(storage, useOpenssl: false),
        ];
    for (final backend in candidates) {
      if (await backend.probe()) {
        _backend = backend;
        break;
      }
    }
    await _loadIndex();
  }

  Future<void> _loadIndex() async {
    final raw = await storage.readJson('secrets.index.json');
    for (final key in (raw?['keys'] as List?) ?? const []) {
      _index.add('$key');
    }
  }

  Future<void> _saveIndex() async {
    await storage.writeText(
      'secrets.index.json',
      const JsonEncoder.withIndent('  ').convert({'keys': _index.toList()}),
    );
  }

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    for (final key in _index.toList()) {
      final value = _cache[key] ?? await _backend?.read(key);
      if (value != null && value.isNotEmpty) _cache[key] = value;
    }
  }

  String? get(String key) {
    final value = _cache[key];
    return value == null || value.isEmpty ? null : value;
  }

  Future<bool> set(String key, String value) async {
    await init();
    if (value.trim().isEmpty) {
      await remove(key);
      return true;
    }
    final backend = _backend;
    if (backend == null) return false;
    final ok = await backend.write(key, value);
    if (ok) {
      _cache[key] = value;
      _index.add(key);
      await _saveIndex();
    }
    return ok;
  }

  Future<void> remove(String key) async {
    _cache.remove(key);
    _index.remove(key);
    await _backend?.delete(key);
    await _saveIndex();
  }

  /// Copies plaintext credentials out of [settings] into the backend. Settings
  /// are cleared for fields the backend accepted, so the next write of
  /// `settings.json` no longer contains them. Returns a report either way.
  Future<SecretMigration> migrateLegacy(AppSettings settings) async {
    await init();
    final backend = _backend;
    if (backend == null) {
      return const SecretMigration(
        moved: 0,
        failed: 0,
        backend: 'unavailable',
        encryptedAtRest: false,
      );
    }
    // Only migrate out of plaintext when the destination is better than what
    // the settings file already is (0600).
    if (!backend.encryptedAtRest) {
      return SecretMigration(
        moved: 0,
        failed: 0,
        backend: backend.name,
        encryptedAtRest: false,
      );
    }
    var moved = 0;
    var failed = 0;
    final entries = <String, String>{
      'geminiApiKey': settings.geminiApiKey,
      'openaiApiKey': settings.openaiApiKey,
      'browserProxyPassword': settings.browserProxyPassword,
      'browserBasicAuthPassword': settings.browserBasicAuthPassword,
      for (final entry in settings.modelApiKeys.entries)
        'modelApiKeys.${entry.key}': entry.value,
    };
    for (final entry in entries.entries) {
      if (entry.value.trim().isEmpty) continue;
      if (await backend.write(entry.key, entry.value)) {
        _cache[entry.key] = entry.value;
        _index.add(entry.key);
        moved++;
        if (entry.key == 'geminiApiKey') settings.geminiApiKey = '';
        if (entry.key == 'openaiApiKey') settings.openaiApiKey = '';
        if (entry.key == 'browserProxyPassword') {
          settings.browserProxyPassword = '';
        }
        if (entry.key == 'browserBasicAuthPassword') {
          settings.browserBasicAuthPassword = '';
        }
        if (entry.key.startsWith('modelApiKeys.')) {
          settings.modelApiKeys.remove(entry.key.substring(13));
        }
      } else {
        failed++;
      }
    }
    if (moved > 0) await _saveIndex();
    return SecretMigration(
      moved: moved,
      failed: failed,
      backend: backend.name,
      encryptedAtRest: backend.encryptedAtRest,
    );
  }

  /// Rotates the encrypted-file key. Keyring backends are rotated by the OS,
  /// so this returns false there; the caller reports that instead of silently
  /// doing nothing.
  Future<bool> rotateKey() async {
    await init();
    await _ensureLoaded();
    final backend = _backend;
    if (backend is FileSecretBackend) return backend.rotateKey();
    return false;
  }

  /// Loads stored values into [settings] when the JSON no longer carries them.
  Future<void> applyTo(AppSettings settings) async {
    await init();
    await _ensureLoaded();
    if (settings.geminiApiKey.trim().isEmpty) {
      settings.geminiApiKey = _cache['geminiApiKey'] ?? '';
    }
    if (settings.openaiApiKey.trim().isEmpty) {
      settings.openaiApiKey = _cache['openaiApiKey'] ?? '';
    }
    if (settings.browserProxyPassword.trim().isEmpty) {
      settings.browserProxyPassword = _cache['browserProxyPassword'] ?? '';
    }
    if (settings.browserBasicAuthPassword.trim().isEmpty) {
      settings.browserBasicAuthPassword =
          _cache['browserBasicAuthPassword'] ?? '';
    }
    for (final entry in _cache.entries) {
      if (!entry.key.startsWith('modelApiKeys.')) continue;
      final label = entry.key.substring(13);
      settings.modelApiKeys.putIfAbsent(label, () => entry.value);
    }
  }

  /// All secrets currently known, for registering with a [Redactor].
  List<String> allSecrets() => _cache.values.toList();

  String describe() {
    if (!_initialized) return 'not initialized';
    final encrypted = encryptedAtRest ? 'encrypted at rest' : 'not encrypted';
    return '$backendName ($encrypted)';
  }
}

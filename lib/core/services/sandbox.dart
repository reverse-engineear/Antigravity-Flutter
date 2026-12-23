/// Command sandbox.
///
/// Two layers, chosen at runtime by probing what the host kernel allows:
///
/// * **bwrap** — a real namespace sandbox: the root filesystem is bound
///   read-only, only the workspace is writable, the process gets its own PID
///   namespace, capabilities are dropped and it dies with the app. When the
///   network toggle is off, `--unshare-net` removes connectivity.
/// * **rlimit** — a fallback when user namespaces are unavailable: the
///   environment is scrubbed of credentials and the child shell gets CPU, file
///   size and file-descriptor limits. It confines damage, not filesystem
///   access.
///
/// The probe runs a real command through the same argument vector a tool call
/// would use *and* attempts a canary write outside the workspace, so "enforced"
/// is never claimed from a version check or from a mount that the kernel
/// silently leaves writable. `/tmp` workspaces are a known bubblewrap
/// limitation in some containers (its scratch root lives under `/tmp`), which
/// the probe detects and reports.
library;

import 'dart:io';

enum SandboxMode { bwrap, rlimit, off }

class SandboxPlan {
  final SandboxMode mode;
  final String executable;
  final List<String> arguments;
  final Map<String, String> environment;
  final String limitation;

  const SandboxPlan({
    required this.mode,
    required this.executable,
    required this.arguments,
    required this.environment,
    this.limitation = '',
  });

  bool get enforced => mode == SandboxMode.bwrap;

  String describe() => switch (mode) {
    SandboxMode.bwrap => 'bubblewrap namespace sandbox',
    SandboxMode.rlimit => 'resource-limit sandbox (no filesystem isolation)',
    SandboxMode.off => 'sandbox disabled',
  };
}

class CommandSandbox {
  /// Environment variables kept when a command runs. Everything else is
  /// dropped so an agent-issued `env` cannot read the app's credentials.
  static const Set<String> _envAllow = {
    'PATH',
    'HOME',
    'USER',
    'LOGNAME',
    'SHELL',
    'LANG',
    'LANGUAGE',
    'LC_ALL',
    'LC_CTYPE',
    'TERM',
    'TZ',
    'TMPDIR',
    'DISPLAY',
    'WAYLAND_DISPLAY',
    'XDG_RUNTIME_DIR',
    'http_proxy',
    'https_proxy',
    'no_proxy',
    'HTTP_PROXY',
    'HTTPS_PROXY',
    'NO_PROXY',
    'CI',
    'PUB_CACHE',
  };

  /// Extra variables required to start `cmd.exe` and let tools find Windows
  /// system DLLs, user profiles and temporary folders. Matched
  /// case-insensitively because Windows environment names are.
  static const Set<String> _windowsEnvAllow = {
    'SYSTEMROOT',
    'COMSPEC',
    'PATHEXT',
    'WINDIR',
    'SYSTEMDRIVE',
    'USERPROFILE',
    'HOMEDRIVE',
    'HOMEPATH',
    'USERNAME',
    'USERDOMAIN',
    'APPDATA',
    'LOCALAPPDATA',
    'PROGRAMDATA',
    'PROGRAMFILES',
    'PROGRAMFILES(X86)',
    'COMMONPROGRAMFILES',
    'COMMONPROGRAMFILES(X86)',
    'OS',
    'PROCESSOR_ARCHITECTURE',
    'NUMBER_OF_PROCESSORS',
    'TEMP',
    'TMP',
    'SESSIONNAME',
  };

  static final RegExp _sensitiveEnv = RegExp(
    r'(?:API[_-]?KEY|TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIAL|PRIVATE[_-]?KEY'
    r'|AUTH|SESSION|COOKIE)',
    caseSensitive: false,
  );

  /// Environment for a sandboxed child: allowlisted names only, minus anything
  /// that looks like a credential.
  static Map<String, String> scrubEnvironment(Map<String, String> source) {
    final windows = Platform.isWindows;
    final result = <String, String>{};
    var hasPath = false;
    for (final entry in source.entries) {
      final upper = entry.key.toUpperCase();
      final allowed =
          _envAllow.contains(entry.key) ||
          (windows && _windowsEnvAllow.contains(upper));
      if (!allowed) continue;
      if (_sensitiveEnv.hasMatch(upper)) continue;
      result[entry.key] = entry.value;
      if (upper == 'PATH') hasPath = true;
    }
    if (!hasPath) {
      result['PATH'] = windows
          ? r'C:\Windows\System32;C:\Windows'
          : '/usr/local/bin:/usr/bin:/bin';
    }
    if (windows) {
      result.putIfAbsent(
        'HOME',
        () => source['USERPROFILE'] ?? source['HOMEPATH'] ?? '',
      );
    } else {
      result['HOME'] = result['HOME'] ?? '';
    }
    return result;
  }

  static List<String> _bwrapArgs({
    required String command,
    required String workspace,
    required String cwd,
    required bool allowNetwork,
    required int cpuSeconds,
    required int fileSizeKb,
  }) {
    final args = <String>[
      '--ro-bind',
      '/',
      '/',
      '--bind',
      workspace,
      workspace,
      '--unshare-pid',
      '--die-with-parent',
      '--new-session',
      '--cap-drop',
      'ALL',
      if (!allowNetwork) '--unshare-net',
      '--chdir',
      cwd,
    ];
    // rlimits are applied by the child shell because bwrap has no flags for
    // them; the sandbox still provides the namespace isolation.
    args.addAll([
      '/bin/sh',
      '-c',
      'ulimit -t $cpuSeconds 2>/dev/null; '
          'ulimit -f ${fileSizeKb > 0 ? fileSizeKb : 512 * 1024} 2>/dev/null; '
          'exec /bin/sh -c "\$1"',
      'sandbox',
      command,
    ]);
    return args;
  }

  /// Runs the exact bind setup a tool call would use and proves the read-only
  /// root actually holds: a canary outside the workspace must not be writable
  /// from inside. A version check or a successful `--ro-bind` is not enough —
  /// some container kernels accept the mount and still leave `/` writable.
  static Future<bool> probeBwrap(
    String workspace, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (!Platform.isLinux) return false;
    final ws = workspace.trim().isEmpty ? Directory.current.path : workspace;
    if (!Directory(ws).existsSync()) return false;
    final canary = _canaryOutside(ws);
    if (canary == null) return false;
    try {
      final process = await Process.start('bwrap', [
        '--ro-bind',
        '/',
        '/',
        '--bind',
        ws,
        ws,
        '--unshare-pid',
        '--die-with-parent',
        '--new-session',
        '--cap-drop',
        'ALL',
        '--chdir',
        ws,
        '/bin/sh',
        '-c',
        'touch "\$1" 2>/dev/null || true',
        'probe',
        canary,
      ]);
      final code = await process.exitCode.timeout(
        timeout,
        onTimeout: () {
          process.kill(ProcessSignal.sigkill);
          return -1;
        },
      );
      if (code != 0) return false;
      // If the file appeared on the host, the sandbox did not confine writes.
      if (File(canary).existsSync()) {
        try {
          File(canary).deleteSync();
        } catch (_) {}
        return false;
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      try {
        if (File(canary).existsSync()) File(canary).deleteSync();
      } catch (_) {}
    }
  }

  /// Picks a host-writable path that is not inside the workspace, so a write
  /// from the sandbox proves the root bind is not read-only.
  static String? _canaryOutside(String workspace) {
    final root = _normalize(workspace);
    final candidates = <String?>[
      Platform.environment['HOME'],
      Directory.systemTemp.path,
      root.contains('/') ? root.substring(0, root.lastIndexOf('/')) : null,
    ];
    for (final candidate in candidates) {
      if (candidate == null || candidate.trim().isEmpty) continue;
      if (!Directory(candidate).existsSync()) continue;
      final normalized = _normalize(candidate);
      if (normalized == root || normalized.startsWith('$root/')) continue;
      final path =
          '$candidate/.agy-bwrap-probe-'
          '${DateTime.now().microsecondsSinceEpoch}';
      try {
        File(path).writeAsStringSync('');
        File(path).deleteSync();
        return path;
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  static String _normalize(String path) {
    final clean = path.replaceAll('\\', '/');
    final parts = <String>[];
    for (final segment in clean.split('/')) {
      if (segment.isEmpty || segment == '.') continue;
      if (segment == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else {
        parts.add(segment);
      }
    }
    final joined = parts.join('/');
    return clean.startsWith('/') ? '/$joined' : joined;
  }

  static Future<bool> _hasBinary(String name) async {
    try {
      final result = await Process.run(Platform.isWindows ? 'where' : 'which', [
        name,
      ]);
      return result.exitCode == 0 && result.stdout.toString().trim().isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Chooses a mode from an explicit setting (`auto` probes the host).
  static Future<SandboxMode> detect({
    required String requested,
    required String workspace,
  }) async {
    final value = requested.trim().toLowerCase();
    if (value == 'off' || value == 'none') return SandboxMode.off;
    if (!Platform.isWindows && !await _hasBinary('sh')) {
      return SandboxMode.off;
    }
    if (value == 'rlimit') return SandboxMode.rlimit;
    if (value == 'bwrap') {
      return await probeBwrap(workspace)
          ? SandboxMode.bwrap
          : SandboxMode.rlimit;
    }
    if (!Platform.isLinux) return SandboxMode.rlimit;
    return await probeBwrap(workspace) ? SandboxMode.bwrap : SandboxMode.rlimit;
  }

  static SandboxPlan buildPlan({
    required String command,
    required String workspace,
    required String cwd,
    required SandboxMode mode,
    bool allowNetwork = true,
    int cpuSeconds = 900,
    int fileSizeKb = 256 * 1024,
  }) {
    final root = workspace.trim().isEmpty
        ? Directory.current.path
        : workspace.trim();
    final env = scrubEnvironment(Platform.environment);
    final windows = Platform.isWindows;
    switch (mode) {
      case SandboxMode.bwrap:
        final working = cwd.trim().isEmpty ? root : cwd;
        return SandboxPlan(
          mode: SandboxMode.bwrap,
          executable: 'bwrap',
          arguments: _bwrapArgs(
            command: command,
            workspace: root,
            cwd: working,
            allowNetwork: allowNetwork,
            cpuSeconds: cpuSeconds,
            fileSizeKb: fileSizeKb,
          ),
          environment: env,
        );
      case SandboxMode.rlimit:
        return SandboxPlan(
          mode: SandboxMode.rlimit,
          executable: windows ? 'cmd.exe' : '/bin/sh',
          arguments: windows
              ? ['/c', command]
              : [
                  '-c',
                  'ulimit -t $cpuSeconds 2>/dev/null; '
                      'ulimit -f $fileSizeKb 2>/dev/null; '
                      'ulimit -n 1024 2>/dev/null; '
                      'exec /bin/sh -c "\$1"',
                  'sandbox',
                  command,
                ],
          environment: env,
          limitation:
              'No filesystem or network isolation on this host; '
              'commands can still write outside the workspace.',
        );
      case SandboxMode.off:
        return SandboxPlan(
          mode: SandboxMode.off,
          executable: windows ? 'cmd.exe' : '/bin/sh',
          arguments: windows ? ['/c', command] : ['-c', command],
          environment: env,
          limitation:
              'Sandbox explicitly disabled; commands run with the '
              "app's full user permissions.",
        );
    }
  }
}

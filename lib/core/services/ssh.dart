import 'dart:async';
import 'dart:convert';
import 'dart:io';

class SshHost {
  final String alias;
  final String hostName;
  final String user;
  final int port;
  final String identityFile;
  final String proxyJump;

  const SshHost({
    required this.alias,
    required this.hostName,
    this.user = '',
    this.port = 22,
    this.identityFile = '',
    this.proxyJump = '',
  });

  String get destination => user.isEmpty ? alias : '$user@$alias';

  String get label =>
      '${alias.isEmpty ? hostName : alias}${user.isEmpty ? '' : ' ($user)'}:$port';

  Map<String, dynamic> toJson() => {
        'alias': alias,
        'hostName': hostName,
        'user': user,
        'port': port,
        'identityFile': identityFile,
      };
}

/// Parses the `Host` blocks of an OpenSSH config. Wildcard-only blocks (used
/// for global defaults) are skipped so the picker shows real destinations.
List<SshHost> parseSshConfig(String text) {
  final hosts = <SshHost>[];
  String? alias;
  var hostName = '';
  var user = '';
  var port = 22;
  var identity = '';
  var proxyJump = '';

  void flush() {
    if (alias != null && !alias!.contains('*') && !alias!.contains('?')) {
      hosts.add(
        SshHost(
          alias: alias!,
          hostName: hostName.isEmpty ? alias! : hostName,
          user: user,
          port: port,
          identityFile: identity,
          proxyJump: proxyJump,
        ),
      );
    }
    alias = null;
    hostName = '';
    user = '';
    port = 22;
    identity = '';
    proxyJump = '';
  }

  for (final rawLine in text.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final parts = line.split(RegExp(r'\s+'));
    if (parts.length < 2) continue;
    final key = parts.first.toLowerCase();
    final value = parts.sublist(1).join(' ');
    if (key == 'host') {
      flush();
      alias = parts[1];
      continue;
    }
    if (alias == null) continue;
    switch (key) {
      case 'hostname':
        hostName = value;
        break;
      case 'user':
        user = value;
        break;
      case 'port':
        port = int.tryParse(value) ?? 22;
        break;
      case 'identityfile':
        identity = value.replaceAll('~', Platform.environment['HOME'] ?? '~');
        break;
      case 'proxyjump':
        proxyJump = value;
        break;
    }
  }
  flush();
  return hosts;
}

class SshResult {
  final String output;
  final int exitCode;
  const SshResult(this.output, this.exitCode);
  bool get ok => exitCode == 0;
}

/// Real OpenSSH invocation. The app never implements cryptography itself; it
/// drives the user's configured `ssh`, which keeps agent forwarding, keys and
/// known_hosts behavior native.
class SshManager {
  final List<SshHost> hosts = [];
  String configPath;

  SshManager({String? configPath})
      : configPath = configPath ??
            '${Platform.environment['HOME'] ?? ''}/.ssh/config';

  Future<void> load() async {
    hosts.clear();
    final file = File(configPath);
    if (!await file.exists()) return;
    hosts.addAll(parseSshConfig(await file.readAsString()));
  }

  List<String> _baseArgs(SshHost host) => [
        '-o', 'BatchMode=yes',
        '-o', 'ConnectTimeout=8',
        '-o', 'StrictHostKeyChecking=accept-new',
        if (host.identityFile.isNotEmpty) ...['-i', host.identityFile],
        if (host.port != 22) ...['-p', '${host.port}'],
      ];

  Future<SshResult> run(
    SshHost host,
    String command, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    try {
      final result = await Process.run(
        'ssh',
        [..._baseArgs(host), host.destination, command],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      ).timeout(timeout);
      final output = '${result.stdout}${result.stderr}'.trim();
      return SshResult(output, result.exitCode);
    } on TimeoutException {
      return SshResult('ssh timed out after ${timeout.inSeconds}s', -1);
    } catch (error) {
      return SshResult('ssh failed: $error', -1);
    }
  }

  Future<SshSession> open(SshHost host) async {
    final process = await Process.start(
      'ssh',
      [..._baseArgs(host), host.destination],
    );
    return SshSession(process);
  }
}

class SshSession {
  final Process process;
  SshSession(this.process);

  Stream<String> get output =>
      process.stdout.transform(utf8.decoder).asBroadcastStream();

  Stream<String> get errors =>
      process.stderr.transform(utf8.decoder).asBroadcastStream();

  void write(String text) => process.stdin.write(text);

  Future<void> close() async {
    await process.stdin.close();
    process.kill();
    await process.exitCode.timeout(
      const Duration(seconds: 3),
      onTimeout: () => -1,
    );
  }
}

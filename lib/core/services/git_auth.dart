/// Git remote classification and credential handling.
///
/// Tokens are never written into the repository or into `settings.json`: they
/// live in the [SecretVault] (keyring when available, otherwise the encrypted
/// vault file) and are passed to git through environment variables for the one
/// push/pull process. The URL shown to the user masks any embedded userinfo.
library;

/// How a remote authenticates, named in the UI and in failure messages.
enum GitAuthMethod { httpsToken, httpsHelper, ssh, local, unknown }

String gitAuthMethodLabel(GitAuthMethod method) => switch (method) {
      GitAuthMethod.httpsToken => 'HTTPS token from the credential vault',
      GitAuthMethod.httpsHelper => 'HTTPS system credential helper',
      GitAuthMethod.ssh => 'SSH key / ssh-agent',
      GitAuthMethod.local => 'local path (no authentication)',
      GitAuthMethod.unknown => 'unknown method',
    };

class GitRemote {
  final String url;
  final String host;
  final String scheme;
  final String username;
  final bool embeddedCredentials;

  const GitRemote({
    required this.url,
    required this.host,
    required this.scheme,
    this.username = '',
    this.embeddedCredentials = false,
  });

  bool get isHttps => scheme == 'https' || scheme == 'http';

  bool get isSsh => scheme == 'ssh' || scheme == 'scp';

  GitAuthMethod get method => isSsh
      ? GitAuthMethod.ssh
      : isHttps
          ? GitAuthMethod.httpsHelper
          : scheme == 'file' || scheme.isEmpty
              ? GitAuthMethod.local
              : GitAuthMethod.unknown;

  /// Safe to show and to include in errors.
  String get displayUrl => redactGitUrl(url);
}

/// Recognizes `https://`, `ssh://`, scp-like `git@host:path` and local paths.
GitRemote? parseGitRemote(String raw) {
  final url = raw.trim();
  if (url.isEmpty) return null;

  final scp = RegExp(r'^([^@/\s]+)@([^:/\s]+):(.+)$').firstMatch(url);
  if (scp != null && !url.contains('://')) {
    return GitRemote(
      url: url,
      host: scp.group(2) ?? '',
      scheme: 'scp',
      username: scp.group(1) ?? '',
    );
  }

  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  final userInfo = uri.userInfo;
  final username = userInfo.isEmpty
      ? ''
      : userInfo.contains(':')
          ? userInfo.substring(0, userInfo.indexOf(':'))
          : userInfo;
  final embedded = userInfo.contains(':') && userInfo.isNotEmpty;
  if (uri.scheme == 'https' || uri.scheme == 'http' || uri.scheme == 'ssh') {
    return GitRemote(
      url: url,
      host: uri.host,
      scheme: uri.scheme,
      username: username,
      embeddedCredentials: embedded,
    );
  }
  if (url.startsWith('/') || url.startsWith('.') || url.startsWith('~')) {
    return GitRemote(url: url, host: '', scheme: 'file');
  }
  // A Windows drive path or a plain host/path; treat it as local so the UI does
  // not claim it needs HTTP auth.
  return GitRemote(url: url, host: '', scheme: 'file');
}

/// Removes `user:password@` from a URL before it is displayed or logged.
String redactGitUrl(String raw) => raw.replaceAllMapped(
      RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*://)([^/@\s]+)@'),
      (match) => '${match.group(1)}<redacted>@',
    );

/// Credentials passed to a single local git process. [token] never appears in
/// an argument; the helper below reads it from the environment.
class GitAuth {
  final String username;
  final String token;

  const GitAuth({this.username = 'x-access-token', this.token = ''});

  bool get hasToken => token.isNotEmpty;

  /// `git -c credential.helper=...` value. The script refers to
  /// `$GIT_USERNAME` and `$GIT_TOKEN`, not to their values.
  String get helperArg =>
      '!f() { if [ "\$1" = get ]; then '
      'printf "username=%s\\npassword=%s\\n" "\$GIT_USERNAME" "\$GIT_TOKEN"; '
      'fi; }; f';

  /// Adds the helper and disables interactive prompts so a GUI push cannot
  /// hang on a terminal password prompt.
  List<String> prependTo(List<String> args) => hasToken
      ? [
          '-c',
          'credential.helper=$helperArg',
          ...args,
        ]
      : args;

  Map<String, String> get environment => {
        'GIT_TERMINAL_PROMPT': '0',
        'GIT_USERNAME': username,
        'GIT_TOKEN': token,
      };

  @override
  String toString() => 'GitAuth(user: $username, token: '
      '${hasToken ? '<set>' : '<empty>'})';
}

/// Turns git's stderr into a message that names the authentication method and
/// the next step, followed by the (URL-scrubbed) original output.
String describeGitAuthFailure(
  GitRemote remote,
  String raw, {
  required bool tokenStored,
  String backend = '',
}) {
  final text = raw.toLowerCase();
  final safeRaw = redactGitUrl(raw.trim());
  final method = remote.isHttps && tokenStored
      ? GitAuthMethod.httpsToken
      : remote.method;
  final label = gitAuthMethodLabel(method);
  final vaultNote = backend.isEmpty ? '' : ' in $backend';

  String? hint;
  if (remote.isSsh) {
    if (text.contains('permission denied (publickey)') ||
        text.contains('no supported authentication methods')) {
      hint = 'SSH authentication failed for ${remote.host}. Auth method: '
          '$label. The key offered to the server was rejected: load the right '
          'key with ssh-add, or switch the remote to HTTPS and store a token.';
    } else if (text.contains('host key verification failed')) {
      hint = 'The SSH host key for ${remote.host} is not trusted. Auth method: '
          '$label. Verify the fingerprint, add the host to known_hosts, then '
          'retry.';
    }
  } else if (remote.isHttps) {
    if (text.contains('authentication failed') ||
        text.contains('could not read username') ||
        text.contains('could not read password') ||
        text.contains('terminal prompts disabled') ||
        text.contains('401') ||
        text.contains('403')) {
      hint = tokenStored
          ? 'The HTTPS token stored$vaultNote for ${remote.host} was rejected. '
              'Auth method: $label. Replace or clear the token in Git '
              'credentials; the repository was not modified.'
          : 'HTTPS authentication failed for ${remote.host}. Auth method: '
              '$label. No token is stored in the app vault; either the system '
              'credential helper has no entry or it was rejected. Store a token '
              'in Git credentials or use an SSH remote.';
    } else if (text.contains('could not resolve host') ||
        text.contains('couldn\'t resolve host')) {
      hint = 'The host ${remote.host} could not be resolved. Auth method: '
          '$label. Check the remote URL and network before changing '
          'credentials.';
    }
  }
  if (hint == null) {
    return safeRaw.isEmpty
        ? 'Git failed. Auth method: $label.'
        : '$safeRaw\n\nAuth method: $label.';
  }
  return safeRaw.isEmpty ? hint : '$hint\n\n$safeRaw';
}

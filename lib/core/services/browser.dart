import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'browser_network.dart';
import 'egress.dart';

/// Minimal Chrome DevTools Protocol transport. The browser subagent talks to a
/// real Chromium instance over this; tests supply a fake transport so the
/// command/event plumbing can be exercised without a browser.
abstract class CdpTransport {
  Stream<Map<String, dynamic>> get messages;

  void send(Map<String, dynamic> message);

  Future<void> close();
}

class WebSocketCdpTransport implements CdpTransport {
  final WebSocket _socket;
  late final Stream<Map<String, dynamic>> _messages;

  WebSocketCdpTransport._(this._socket) {
    _messages = _socket
        .map((raw) {
          if (raw is! String) return <String, dynamic>{};
          final decoded = jsonDecode(raw);
          return decoded is Map
              ? decoded.cast<String, dynamic>()
              : <String, dynamic>{};
        })
        .where((message) => message.isNotEmpty)
        .asBroadcastStream();
  }

  static Future<WebSocketCdpTransport> connect(Uri uri) async {
    final socket = await WebSocket.connect(uri.toString());
    socket.pingInterval = const Duration(seconds: 15);
    return WebSocketCdpTransport._(socket);
  }

  @override
  Stream<Map<String, dynamic>> get messages => _messages;

  @override
  void send(Map<String, dynamic> message) => _socket.add(jsonEncode(message));

  @override
  Future<void> close() => _socket.close();
}

class BrowserException implements Exception {
  final String message;

  const BrowserException(this.message);

  @override
  String toString() => message;
}

class BrowserConfig {
  final String workspace;
  final String executable;
  final bool headless;
  final int width;
  final int height;
  final Duration launchTimeout;

  /// Opt-in: reuse a profile directory (cookies, logins, storage) between
  /// launches. Off by default, which gives every launch a clean temporary
  /// profile that is deleted when the browser closes.
  final bool persistentProfile;
  final String profileDir;

  /// `host:port` proxy for Chromium's network stack, empty for direct access.
  final String proxy;

  /// Optional proxy authentication (offered on CDP `Fetch.authRequired`
  /// challenges whose source is Proxy).
  final String proxyUsername;
  final String proxyPassword;

  /// Optional HTTP basic-auth auto-fill for the listed host patterns.
  final List<String> basicAuthHostPatterns;
  final String basicAuthUsername;
  final String basicAuthPassword;

  const BrowserConfig({
    this.workspace = '',
    this.executable = '',
    this.headless = true,
    this.width = 1440,
    this.height = 900,
    this.launchTimeout = const Duration(seconds: 25),
    this.persistentProfile = false,
    this.profileDir = '',
    this.proxy = '',
    this.proxyUsername = '',
    this.proxyPassword = '',
    this.basicAuthHostPatterns = const [],
    this.basicAuthUsername = '',
    this.basicAuthPassword = '',
  });

  bool get hasProxyCredentials => proxyUsername.trim().isNotEmpty;
  bool get hasBasicAuthCredentials => basicAuthUsername.trim().isNotEmpty;

  BrowserConfig copyWith({
    String? workspace,
    String? executable,
    bool? headless,
    bool? persistentProfile,
    String? profileDir,
    String? proxy,
    String? proxyUsername,
    String? proxyPassword,
    List<String>? basicAuthHostPatterns,
    String? basicAuthUsername,
    String? basicAuthPassword,
  }) => BrowserConfig(
    workspace: workspace ?? this.workspace,
    executable: executable ?? this.executable,
    headless: headless ?? this.headless,
    width: width,
    height: height,
    launchTimeout: launchTimeout,
    persistentProfile: persistentProfile ?? this.persistentProfile,
    profileDir: profileDir ?? this.profileDir,
    proxy: proxy ?? this.proxy,
    proxyUsername: proxyUsername ?? this.proxyUsername,
    proxyPassword: proxyPassword ?? this.proxyPassword,
    basicAuthHostPatterns: basicAuthHostPatterns ?? this.basicAuthHostPatterns,
    basicAuthUsername: basicAuthUsername ?? this.basicAuthUsername,
    basicAuthPassword: basicAuthPassword ?? this.basicAuthPassword,
  );
}

/// Builds Chromium's launch arguments so proxy/headless/profile behaviour can
/// be tested without starting a browser.
List<String> browserLaunchArgs(
  BrowserConfig config, {
  required bool noSandbox,
  required Directory userDataDir,
}) {
  final proxy = config.proxy.trim();
  return [
    '--remote-debugging-port=0',
    '--user-data-dir=${userDataDir.path}',
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-background-networking',
    '--disable-sync',
    '--disable-default-apps',
    '--disable-extensions',
    '--window-size=${config.width},${config.height}',
    if (noSandbox) '--no-sandbox',
    if (proxy.isNotEmpty) '--proxy-server=http://$proxy',
    if (proxy.isNotEmpty) '--proxy-bypass-list=localhost;127.0.0.1;[::1]',
    if (config.headless) '--headless=new',
    if (config.headless) '--hide-scrollbars',
    if (config.headless) '--mute-audio',
    'about:blank',
  ];
}

/// Locates a Chromium-family browser. An explicit path (setting or
/// `ANTIGRAVITY_BROWSER` / `CHROME_PATH` env var) wins, then the usual install
/// locations per platform, then `PATH` lookups.
Future<String?> findBrowserExecutable([String explicit = '']) async {
  final candidates = <String>[
    if (explicit.trim().isNotEmpty) explicit.trim(),
    Platform.environment['ANTIGRAVITY_BROWSER'] ?? '',
    Platform.environment['CHROME_PATH'] ?? '',
    if (Platform.isMacOS)
      '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    if (Platform.isMacOS) '/Applications/Chromium.app/Contents/MacOS/Chromium',
    if (Platform.isMacOS)
      '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge',
    if (Platform.isLinux) '/usr/bin/google-chrome',
    if (Platform.isLinux) '/usr/bin/google-chrome-stable',
    if (Platform.isLinux) '/usr/bin/chromium',
    if (Platform.isLinux) '/usr/bin/chromium-browser',
    if (Platform.isLinux) '/snap/bin/chromium',
    if (Platform.isWindows)
      r'C:\Program Files\Google\Chrome\Application\chrome.exe',
    if (Platform.isWindows)
      r'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe',
    if (Platform.isWindows)
      r'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
  ];
  for (final candidate in candidates) {
    if (candidate.isEmpty) continue;
    if (await File(candidate).exists()) return candidate;
  }
  final names = [
    'google-chrome',
    'google-chrome-stable',
    'chromium',
    'chromium-browser',
    'chrome',
    'msedge',
  ];
  for (final name in names) {
    try {
      final result = await Process.run('which', [name]);
      final path = (result.stdout as String).trim();
      if (result.exitCode == 0 && path.isNotEmpty) return path;
    } catch (_) {
      // No `which` (Windows); the path candidates above are enough there.
    }
  }
  return null;
}

/// Returns the parsed DevTools WebSocket URL from a line of browser output.
Uri? parseDevToolsUrl(String line) {
  final match = RegExp(r'(ws://[^\s]+)').firstMatch(line);
  if (match == null) return null;
  final uri = Uri.tryParse(match.group(1)!);
  return uri != null && uri.scheme == 'ws' ? uri : null;
}

class BrowserConsoleEntry {
  final String level;
  final String text;
  final DateTime at;

  BrowserConsoleEntry({required this.level, required this.text, DateTime? at})
    : at = at ?? DateTime.now();

  String get line => '[$level] $text';
}

class BrowserDownload {
  final String guid;
  final String url;
  final String suggestedFilename;
  final String state;
  final double received;
  final double total;

  /// Where an approved download was moved, or null while pending/staging.
  final String? savedPath;

  const BrowserDownload({
    required this.guid,
    this.url = '',
    this.suggestedFilename = '',
    this.state = 'inProgress',
    this.received = 0,
    this.total = 0,
    this.savedPath,
  });

  String get label => suggestedFilename.isEmpty
      ? (url.isEmpty ? guid : url)
      : suggestedFilename;

  String get sizeLabel {
    if (total <= 0) return 'unknown size';
    final mb = total / (1024 * 1024);
    return '${mb.toStringAsFixed(mb < 1 ? 2 : 1)} MB';
  }
}

class BrowserNetworkEntry {
  final String requestId;
  final String method;
  final String url;
  final String resourceType;
  String status;
  String mimeType;
  int bytes;

  BrowserNetworkEntry({
    required this.requestId,
    this.method = 'GET',
    this.url = '',
    this.resourceType = '',
    this.status = '',
    this.mimeType = '',
    this.bytes = 0,
  });

  String get line =>
      '${status.isEmpty ? '…' : status} $method $url'
      '${resourceType.isEmpty ? '' : ' ($resourceType)'}';
}

/// URL rules for the browser subagent: only real web pages are allowed, so a
/// navigation cannot reach local files, DevTools pages or script URLs.
class BrowserUrlPolicy {
  static const Set<String> blockedSchemes = {
    'file',
    'chrome',
    'chrome-extension',
    'devtools',
    'view-source',
    'javascript',
    'data',
    'blob',
    'filesystem',
  };

  /// Returns a normalized absolute URL, accepting bare hosts by prefixing
  /// `https://` and `about:blank`.
  static String normalize(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed == 'about:blank') return 'about:blank';
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.hasScheme) return uri.toString();
    return 'https://$trimmed';
  }

  /// `null` when [raw] is allowed, otherwise the reason it was rejected.
  static String? rejectReason(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'The URL is empty.';
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return '"$trimmed" is not a valid URL.';
    final scheme = uri.scheme.toLowerCase();
    if (scheme.isEmpty) {
      final probe = Uri.tryParse('https://$trimmed');
      return probe == null || probe.host.isEmpty
          ? '"$trimmed" is not a valid URL.'
          : null;
    }
    if (scheme == 'about' && uri.path == 'blank') return null;
    if (blockedSchemes.contains(scheme)) {
      return 'The "$scheme:" scheme is blocked for browser agents.';
    }
    if (scheme != 'http' && scheme != 'https') {
      return 'Only http(s) URLs are allowed (got "$scheme:").';
    }
    if (uri.host.isEmpty) return '"$trimmed" has no host.';
    return null;
  }

  static bool allows(String raw) => rejectReason(raw) == null;
}

/// One page target as reported by `Target.getTargets`.
class BrowserTab {
  final String id;
  final String url;
  final String title;

  const BrowserTab({required this.id, this.url = '', this.title = ''});

  String get label => title.isEmpty ? (url.isEmpty ? id : url) : title;
}

/// The browser subagent's hands: one Chromium tab driven over CDP.
class BrowserSession {
  final CdpTransport transport;
  final BrowserConfig config;
  final Process? process;
  final Directory? userDataDir;
  final bool ownsUserDataDir;

  /// Per-request egress policy for every in-page request (navigation,
  /// subresources, XHR/fetch). When set, `attach` enables CDP Fetch intercept
  /// and each request is continued or failed with BlockedByClient.
  final EgressDecision Function(Uri uri)? requestPolicy;
  final void Function(Uri uri, EgressDecision decision)? onRequestDecision;
  int blockedRequests = 0;
  final List<String> blockedUrls = [];

  /// Download staging: Chromium saves into [stagingDownloadDir] (usually a
  /// temp dir). An approved download is moved into [approvedDownloadDir]
  /// (the workspace downloads folder) when it completes. [approveDownload] is
  /// consulted on every `Browser.downloadWillBegin`; denied downloads are
  /// cancelled and marked `denied`.
  String? stagingDownloadDir;
  String? approvedDownloadDir;
  Future<bool> Function(BrowserDownload download)? approveDownload;
  void Function()? onDownloadsChanged;
  final Set<String> _approvedDownloads = {};

  final List<BrowserConsoleEntry> console = [];
  final List<BrowserDownload> downloads = [];
  final List<BrowserNetworkEntry> network = [];

  /// HTTP auth challenges answered or cancelled through CDP. Exposed for
  /// diagnostics and tests.
  final List<String> authChallenges = [];
  int authProvided = 0;
  int authCancelled = 0;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  StreamSubscription<Map<String, dynamic>>? _subscription;
  Completer<void>? _load;
  int _nextId = 1;
  String? sessionId;
  String? targetId;
  bool _closed = false;

  BrowserSession(
    this.transport,
    this.config, {
    this.process,
    this.userDataDir,
    this.ownsUserDataDir = true,
    this.requestPolicy,
    this.onRequestDecision,
  }) {
    _subscription = transport.messages.listen(_onMessage);
  }

  /// True when Chromium must be told to skip its sandbox: always as root on
  /// Linux (Chrome aborts otherwise), or when the operator opts in explicitly.
  static Future<bool> _needsNoSandbox() async {
    if (Platform.environment['ANTIGRAVITY_BROWSER_NO_SANDBOX'] == '1') {
      return true;
    }
    if (!Platform.isLinux) return false;
    try {
      final result = await Process.run('id', ['-u']);
      return result.stdout.toString().trim() == '0';
    } catch (_) {
      return false;
    }
  }

  /// Launches Chromium with a loopback DevTools port and attaches to a page.
  static Future<BrowserSession> launch(
    BrowserConfig config, {
    EgressDecision Function(Uri uri)? requestPolicy,
    void Function(Uri uri, EgressDecision decision)? onRequestDecision,
  }) async {
    final executable =
        await findBrowserExecutable(config.executable) ??
        (throw const BrowserException(
          'No Chromium/Chrome executable found. Install Chrome or set the '
          'browser executable in Settings.',
        ));
    final persistent =
        config.persistentProfile && config.profileDir.trim().isNotEmpty;
    final userData = persistent
        ? Directory(config.profileDir.trim())
        : await Directory.systemTemp.createTemp('antigravity-browser');
    if (persistent && !await userData.exists()) {
      await userData.create(recursive: true);
    }
    // Chrome refuses to start as root without --no-sandbox; containers and CI
    // run as root, where the sandbox cannot be set up anyway.
    final args = browserLaunchArgs(
      config,
      noSandbox: await _needsNoSandbox(),
      userDataDir: userData,
    );
    final process = await Process.start(executable, args);

    final devTools = Completer<Uri>();
    void scan(String line) {
      if (devTools.isCompleted) return;
      final uri = parseDevToolsUrl(line);
      if (uri != null) devTools.complete(uri);
    }

    final stderrSub = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(scan, onError: (_) {});
    final stdoutSub = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(scan, onError: (_) {});
    final exit = process.exitCode.then<void>((code) {
      if (!devTools.isCompleted) {
        devTools.completeError(
          BrowserException(
            'Browser exited before DevTools was ready '
            '(code $code).',
          ),
        );
      }
    });

    Uri uri;
    try {
      uri = await devTools.future.timeout(config.launchTimeout);
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      stderrSub.cancel();
      stdoutSub.cancel();
      if (!persistent) {
        await userData.delete(recursive: true).catchError((_) => userData);
      }
      throw const BrowserException(
        'Timed out waiting for the browser to start.',
      );
    } catch (error) {
      process.kill(ProcessSignal.sigkill);
      stderrSub.cancel();
      stdoutSub.cancel();
      if (!persistent) {
        await userData.delete(recursive: true).catchError((_) => userData);
      }
      rethrow;
    }
    unawaited(exit.catchError((_) {}));

    WebSocketCdpTransport transport;
    try {
      transport = await WebSocketCdpTransport.connect(uri);
    } catch (_) {
      // A Chromium that prints its DevTools line and then dies (SIGTRAP in a
      // restricted container, a missing library, a policy denial) fails here,
      // not in the launch wait. Report the exit code and how to diagnose it
      // instead of leaking a raw HttpException to the panel.
      final code = await process.exitCode.timeout(
        const Duration(seconds: 2),
        onTimeout: () => -1,
      );
      process.kill(ProcessSignal.sigkill);
      stderrSub.cancel();
      stdoutSub.cancel();
      if (!persistent) {
        await userData.delete(recursive: true).catchError((_) => userData);
      }
      throw BrowserException(
        'The browser opened a DevTools port but closed it before the '
        'connection completed (exit code $code). It started and then '
        'terminated; run "dart run tool/browser_probe.dart" with this '
        'executable to see the full diagnosis.',
      );
    }
    final session = BrowserSession(
      transport,
      config,
      process: process,
      userDataDir: userData,
      ownsUserDataDir: !persistent,
      requestPolicy: requestPolicy,
      onRequestDecision: onRequestDecision,
    );
    try {
      await session.attach();
    } catch (_) {
      await session.close();
      rethrow;
    }
    return session;
  }

  /// Creates a tab and enables the domains the browser tools use. Called by
  /// [launch]; exposed so tests can attach over a fake transport.
  Future<void> attach() async {
    final target = await _send('Target.createTarget', {'url': 'about:blank'});
    targetId = target['targetId'] as String?;
    if (targetId == null) {
      throw const BrowserException('Browser did not create a tab.');
    }
    final attached = await _send('Target.attachToTarget', {
      'targetId': targetId,
      'flatten': true,
    });
    sessionId = attached['sessionId'] as String?;
    if (sessionId == null) {
      throw const BrowserException('Could not attach to the browser tab.');
    }
    await _send('Page.enable');
    await _send('Runtime.enable');
    await _send('Log.enable');
    await _send('DOM.enable');
    await _send('Network.enable');
    await _enableFetch();
  }

  bool get _interceptsRequests =>
      requestPolicy != null ||
      config.hasProxyCredentials ||
      config.hasBasicAuthCredentials;

  /// Enables CDP Fetch interception. Request-stage interception carries the
  /// egress policy; `handleAuthRequests` routes basic and proxy challenges to
  /// [BrowserConfig] credentials instead of a native prompt.
  Future<void> _enableFetch() async {
    if (!_interceptsRequests) return;
    await _send('Fetch.enable', {
      'patterns': [
        {'urlPattern': '*', 'requestStage': 'Request'},
      ],
      if (config.hasProxyCredentials || config.hasBasicAuthCredentials)
        'handleAuthRequests': true,
    });
  }

  /// Browser-level commands (`Target.*`, `Browser.*`) must not carry the
  /// flattened session id, so they get their own send path.
  Future<Map<String, dynamic>> _sendBrowser(
    String method, [
    Map<String, dynamic>? params,
    Duration timeout = const Duration(seconds: 20),
  ]) {
    if (_closed) {
      throw const BrowserException('Browser session is closed.');
    }
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    transport.send({
      'id': id,
      'method': method,
      if (params != null) 'params': params,
    });
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw BrowserException('$method timed out.');
      },
    );
  }

  /// Every open page tab, in browser order.
  Future<List<BrowserTab>> tabs() async {
    final result = await _sendBrowser('Target.getTargets');
    final infos = result['targetInfos'];
    final out = <BrowserTab>[];
    if (infos is List) {
      for (final raw in infos) {
        if (raw is! Map) continue;
        if ((raw['type'] ?? '') != 'page') continue;
        out.add(
          BrowserTab(
            id: raw['targetId']?.toString() ?? '',
            url: raw['url']?.toString() ?? '',
            title: raw['title']?.toString() ?? '',
          ),
        );
      }
    }
    return out;
  }

  /// Switches the driving session to a tab by id, 1-based index, URL or title.
  Future<BrowserTab> selectTab(String idOrUrl) async {
    final all = await tabs();
    BrowserTab? match;
    for (final tab in all) {
      if (tab.id == idOrUrl || tab.url == idOrUrl || tab.label == idOrUrl) {
        match = tab;
        break;
      }
    }
    final index = int.tryParse(idOrUrl);
    if (match == null && index != null && index >= 1 && index <= all.length) {
      match = all[index - 1];
    }
    if (match == null) {
      final known = all.map((t) => '${t.title} <${t.id}>').join(', ');
      throw BrowserException(
        'No tab matches "$idOrUrl". Open tabs: ${known.isEmpty ? 'none' : known}',
      );
    }
    await _attachTab(match.id);
    return match;
  }

  Future<void> _attachTab(String id) async {
    final attached = await _sendBrowser('Target.attachToTarget', {
      'targetId': id,
      'flatten': true,
    });
    final sid = attached['sessionId'] as String?;
    if (sid == null) {
      throw const BrowserException('Could not attach to the tab.');
    }
    sessionId = sid;
    targetId = id;
    await _send('Page.enable');
    await _send('Runtime.enable');
    await _send('Log.enable');
    await _send('DOM.enable');
    await _send('Network.enable');
    await _enableFetch();
  }

  /// Opens a new tab, makes it the active one and optionally navigates.
  Future<BrowserTab> newTab(String url) async {
    final trimmed = url.trim();
    if (trimmed.isNotEmpty) {
      final reason = BrowserUrlPolicy.rejectReason(trimmed);
      if (reason != null) throw BrowserException(reason);
    }
    final normalized = trimmed.isEmpty
        ? 'about:blank'
        : BrowserUrlPolicy.normalize(trimmed);
    final target = await _sendBrowser('Target.createTarget', {
      'url': normalized,
    });
    final id = target['targetId'] as String?;
    if (id == null) {
      throw const BrowserException('Browser did not create a tab.');
    }
    await _attachTab(id);
    if (trimmed.isNotEmpty) await navigate(normalized);
    return BrowserTab(id: id, url: normalized, title: '');
  }

  /// Closes a tab. If it was the active one, another tab (or a fresh blank one)
  /// becomes active so later tool calls keep working.
  Future<void> closeTab(String idOrUrl) async {
    final tab = await selectTabOnly(idOrUrl);
    await _sendBrowser('Target.closeTarget', {'targetId': tab.id});
    if (tab.id != targetId) return;
    sessionId = null;
    targetId = null;
    final remaining = await tabs();
    if (remaining.isEmpty) {
      await attach();
    } else {
      await _attachTab(remaining.first.id);
    }
  }

  /// Resolves a tab reference without changing the active tab.
  Future<BrowserTab> selectTabOnly(String idOrUrl) async {
    final all = await tabs();
    for (final tab in all) {
      if (tab.id == idOrUrl || tab.url == idOrUrl || tab.label == idOrUrl) {
        return tab;
      }
    }
    final index = int.tryParse(idOrUrl);
    if (index != null && index >= 1 && index <= all.length) {
      return all[index - 1];
    }
    throw BrowserException('No tab matches "$idOrUrl".');
  }

  /// Sends future downloads to [path] instead of the temp profile.
  Future<void> setDownloadDir(String path) async {
    await Directory(path).create(recursive: true);
    await _send('Browser.setDownloadBehavior', {
      'behavior': 'allowAndName',
      'downloadPath': path,
      'eventsEnabled': true,
    });
  }

  /// Called for every download. Asks the owner (the app) whether the file may
  /// land in the workspace; a denial cancels the download and marks it so.
  Future<void> _handleDownloadApproval(BrowserDownload download) async {
    final approver = approveDownload;
    if (approver == null) return;
    var approved = false;
    try {
      approved = await approver(download);
    } catch (_) {
      approved = false;
    }
    if (!approved) {
      try {
        await _send('Browser.cancelDownload', {'guid': download.guid});
      } catch (_) {
        // Older Chromium builds may not expose Browser.cancelDownload; the
        // staged file is still never moved into the workspace.
      }
      _updateDownload(download.guid, state: 'denied');
      return;
    }
    _approvedDownloads.add(download.guid);
    await _finalizeDownload(download.guid);
  }

  void _updateDownload(String guid, {String? state, String? savedPath}) {
    final index = downloads.indexWhere((d) => d.guid == guid);
    if (index < 0) return;
    final current = downloads[index];
    downloads[index] = BrowserDownload(
      guid: current.guid,
      url: current.url,
      suggestedFilename: current.suggestedFilename,
      state: state ?? current.state,
      received: current.received,
      total: current.total,
      savedPath: savedPath ?? current.savedPath,
    );
    onDownloadsChanged?.call();
  }

  static String _safeDownloadName(String raw, String fallback) {
    final base = raw.replaceAll('\\', '/').split('/').last.trim();
    final cleaned = base.replaceAll(RegExp(r'[\x00-\x1f]'), '');
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') return fallback;
    return cleaned;
  }

  /// Moves an approved, completed download from staging into the workspace
  /// downloads directory. Called again when approval arrives after completion.
  Future<void> _finalizeDownload(String guid) async {
    if (!_approvedDownloads.contains(guid)) return;
    final index = downloads.indexWhere((d) => d.guid == guid);
    if (index < 0) return;
    final current = downloads[index];
    if (current.state != 'completed' || current.savedPath != null) return;
    final staging = stagingDownloadDir;
    final target = approvedDownloadDir;
    if (staging == null ||
        staging.isEmpty ||
        target == null ||
        target.isEmpty) {
      return;
    }
    var source = File('$staging/$guid');
    if (!await source.exists()) {
      source = File('$staging/${current.suggestedFilename}');
      if (!await source.exists()) return;
    }
    final name = _safeDownloadName(
      current.suggestedFilename.isEmpty ? guid : current.suggestedFilename,
      'download',
    );
    try {
      await Directory(target).create(recursive: true);
      var destination = File('$target/$name');
      final dot = name.lastIndexOf('.');
      final stem = dot > 0 ? name.substring(0, dot) : name;
      final extension = dot > 0 ? name.substring(dot) : '';
      var suffix = 1;
      while (await destination.exists()) {
        destination = File('$target/${stem}_$suffix$extension');
        suffix++;
      }
      try {
        await source.rename(destination.path);
      } catch (_) {
        await source.copy(destination.path);
        await source.delete();
      }
      _updateDownload(guid, state: 'completed', savedPath: destination.path);
    } catch (_) {
      // Keeping the staged file out of the workspace is the safe failure.
    }
  }

  /// Replaces a file input's selection with real local paths.
  Future<void> uploadFiles(String selector, List<String> files) async {
    if (files.isEmpty) {
      throw const BrowserException('uploadFiles needs at least one path.');
    }
    for (final file in files) {
      if (!await File(file).exists()) {
        throw BrowserException('No such file: $file');
      }
    }
    final document = await _send('DOM.getDocument', {'depth': 1});
    final root = document['root'];
    final nodeId = root is Map ? (root['nodeId'] as num?)?.toInt() : null;
    if (nodeId == null) {
      throw const BrowserException('Could not read the page document.');
    }
    final found = await _send('DOM.querySelector', {
      'nodeId': nodeId,
      'selector': selector,
    });
    final target = (found['nodeId'] as num?)?.toInt();
    if (target == null || target == 0) {
      throw BrowserException('No element matches: $selector');
    }
    await _send('DOM.setFileInputFiles', {'files': files, 'nodeId': target});
  }

  /// Resolves an element to viewport coordinates, throwing when absent.
  Future<({double x, double y})> _centerOf(String selector) async {
    final rect = await evaluate('''
(() => {
  const el = document.querySelector(${jsonEncode(selector)});
  if (!el) return 'null';
  el.scrollIntoView({block: 'center', inline: 'center'});
  const r = el.getBoundingClientRect();
  return JSON.stringify({x: r.left + r.width / 2, y: r.top + r.height / 2});
})()
''');
    if (rect == 'null' || rect.isEmpty) {
      throw BrowserException('No element matches: $selector');
    }
    final point = jsonDecode(rect) as Map<String, dynamic>;
    return (
      x: (point['x'] as num).toDouble(),
      y: (point['y'] as num).toDouble(),
    );
  }

  /// Moves the real pointer over an element.
  Future<void> hover(String selector) async {
    final point = await _centerOf(selector);
    await _send('Input.dispatchMouseEvent', {
      'type': 'mouseMoved',
      'x': point.x,
      'y': point.y,
    });
  }

  /// Scrolls the page (or an element) by [deltaY] CSS pixels.
  Future<void> scroll({
    String selector = '',
    double deltaY = 600,
    double deltaX = 0,
  }) async {
    final target = selector.isEmpty
        ? 'window.scrollBy($deltaX, $deltaY)'
        : '''
(() => {
  const el = document.querySelector(${jsonEncode(selector)});
  if (!el) return false;
  el.scrollBy($deltaX, $deltaY);
  return true;
})()
''';
    final result = await evaluate(target);
    if (selector.isNotEmpty && result != 'true') {
      throw BrowserException('No element matches: $selector');
    }
  }

  /// Polls until a selector exists or a text fragment appears in the body.
  Future<String> waitFor({
    String selector = '',
    String text = '',
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (selector.isEmpty && text.isEmpty) {
      throw const BrowserException('waitFor needs a selector or text.');
    }
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final found = selector.isNotEmpty
          ? await evaluate(
              'Boolean(document.querySelector(${jsonEncode(selector)}))',
            )
          : await evaluate(
              'document.body ? document.body.innerText.includes(${jsonEncode(text)}) : false',
            );
      if (found == 'true') {
        return selector.isNotEmpty
            ? 'Selector matched: $selector'
            : 'Text appeared: $text';
      }
      await Future.delayed(const Duration(milliseconds: 250));
    }
    throw BrowserException(
      'Timed out waiting for '
      '${selector.isNotEmpty ? selector : '"$text"'} after '
      '${timeout.inSeconds}s.',
    );
  }

  /// Sets a `<select>` value and fires the events frameworks listen for.
  Future<String> selectOption(String selector, String value) async {
    final result = await evaluate('''
(() => {
  const el = document.querySelector(${jsonEncode(selector)});
  if (!el) return 'missing';
  el.value = ${jsonEncode(value)};
  el.dispatchEvent(new Event('input', {bubbles: true}));
  el.dispatchEvent(new Event('change', {bubbles: true}));
  return el.value;
})()
''');
    if (result == 'missing') {
      throw BrowserException('No element matches: $selector');
    }
    return result;
  }

  String networkText() {
    if (network.isEmpty) return 'No network requests captured yet.';
    return network.reversed.take(80).map((entry) => entry.line).join('\n');
  }

  String downloadsText() {
    if (downloads.isEmpty) return 'No downloads started.';
    return downloads
        .map(
          (d) =>
              '- ${d.label} (${d.sizeLabel}) ${d.state}'
              '${d.url.isEmpty ? '' : ' from ${d.url}'}',
        )
        .join('\n');
  }

  Future<Map<String, dynamic>> _send(
    String method, [
    Map<String, dynamic>? params,
    Duration timeout = const Duration(seconds: 20),
  ]) {
    if (_closed) {
      throw const BrowserException('Browser session is closed.');
    }
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    // With `flatten: true`, CDP requires `sessionId` as a top-level message
    // field, not inside `params`; putting it in `params` makes Chrome treat
    // page commands as browser-level commands ("'Page.enable' wasn't found").
    transport.send({
      'id': id,
      'method': method,
      if (params != null) 'params': params,
      if (sessionId != null) 'sessionId': sessionId,
    });
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw BrowserException('$method timed out.');
      },
    );
  }

  void _handleAuthChallenge(Map<String, dynamic> params) {
    final requestId = params['requestId']?.toString() ?? '';
    final challenge = params['authChallenge'] is Map
        ? (params['authChallenge'] as Map).cast<String, dynamic>()
        : <String, dynamic>{};
    final source = challenge['source']?.toString() ?? 'Server';
    final origin = challenge['origin']?.toString() ?? '';
    final request = params['request'] is Map
        ? (params['request'] as Map).cast<String, dynamic>()
        : <String, dynamic>{};
    final requestUrl = request['url']?.toString() ?? '';
    final challengeUri = Uri.tryParse(origin) ?? Uri.tryParse(requestUrl);
    authChallenges.add(
      '$source ${challengeUri?.host ?? origin}'
      '${challengeUri != null && challengeUri.hasPort ? ':${challengeUri.port}' : ''}',
    );
    String? username;
    String? password;
    if (source == 'Proxy') {
      if (config.hasProxyCredentials) {
        username = config.proxyUsername;
        password = config.proxyPassword;
      }
    } else if (config.hasBasicAuthCredentials) {
      final rules = parseBrowserAuthHosts(
        config.basicAuthHostPatterns.join('\n'),
      );
      if (browserAuthHostMatches(rules, challengeUri)) {
        username = config.basicAuthUsername;
        password = config.basicAuthPassword;
      }
    }
    if (username != null) {
      authProvided++;
      unawaited(
        _send('Fetch.continueWithAuth', {
          'requestId': requestId,
          'authChallengeResponse': {
            'response': 'ProvideCredentials',
            'username': username,
            'password': password ?? '',
          },
        }).catchError((_) => <String, dynamic>{}),
      );
    } else {
      authCancelled++;
      unawaited(
        _send('Fetch.continueWithAuth', {
          'requestId': requestId,
          'authChallengeResponse': {'response': 'CancelAuth'},
        }).catchError((_) => <String, dynamic>{}),
      );
    }
  }

  void _onMessage(Map<String, dynamic> message) {
    final id = (message['id'] as num?)?.toInt();
    if (id != null) {
      final completer = _pending.remove(id);
      if (completer == null || completer.isCompleted) return;
      final error = message['error'];
      if (error is Map) {
        completer.completeError(
          BrowserException(
            '${error['message'] ?? 'DevTools error'}'
            '${error['code'] == null ? '' : ' (${error['code']})'}',
          ),
        );
      } else {
        final result = message['result'];
        completer.complete(
          result is Map ? result.cast<String, dynamic>() : <String, dynamic>{},
        );
      }
      return;
    }

    switch (message['method']) {
      case 'Fetch.requestPaused':
        final params = message['params'];
        if (params is Map) {
          final requestId = params['requestId']?.toString() ?? '';
          final request = params['request'];
          final rawUrl = request is Map
              ? (request['url']?.toString() ?? '')
              : '';
          final uri = Uri.tryParse(rawUrl);
          EgressDecision decision;
          final policy = requestPolicy;
          if (policy == null) {
            decision = const EgressDecision.allow();
          } else if (uri == null) {
            decision = EgressDecision.deny('Invalid request URL: $rawUrl');
          } else if (uri.scheme != 'http' && uri.scheme != 'https') {
            decision = const EgressDecision.allow();
          } else {
            decision = policy(uri);
          }
          if (decision.allowed) {
            unawaited(
              _send('Fetch.continueRequest', {
                'requestId': requestId,
              }).catchError((_) => <String, dynamic>{}),
            );
          } else {
            blockedRequests++;
            blockedUrls.add(rawUrl);
            if (uri != null) onRequestDecision?.call(uri, decision);
            unawaited(
              _send('Fetch.failRequest', {
                'requestId': requestId,
                'errorReason': 'BlockedByClient',
              }).catchError((_) => <String, dynamic>{}),
            );
          }
        }
      case 'Fetch.authRequired':
        final params = message['params'];
        if (params is Map) {
          _handleAuthChallenge(params.cast<String, dynamic>());
        }
      case 'Page.loadEventFired':
        _load?.complete();
        _load = null;
      case 'Runtime.consoleAPICalled':
        _recordConsole(message['params']);
      case 'Runtime.exceptionThrown':
        final params = message['params'];
        final details = params is Map ? params['exceptionDetails'] : null;
        if (details is Map) {
          final text = details['exception'] is Map
              ? (details['exception'] as Map)['description']
              : details['text'];
          console.add(
            BrowserConsoleEntry(
              level: 'error',
              text: (text ?? 'Uncaught exception').toString(),
            ),
          );
          if (console.length > 300) console.removeAt(0);
        }
      case 'Log.entryAdded':
        final params = message['params'];
        final entry = params is Map ? params['entry'] : null;
        if (entry is Map) {
          console.add(
            BrowserConsoleEntry(
              level: (entry['level'] ?? 'log').toString(),
              text: (entry['text'] ?? '').toString(),
            ),
          );
          if (console.length > 300) console.removeAt(0);
        }
      case 'Network.requestWillBeSent':
        final params = message['params'];
        if (params is Map) {
          final request = params['request'];
          if (request is Map) {
            network.add(
              BrowserNetworkEntry(
                requestId: params['requestId']?.toString() ?? '',
                method: request['method']?.toString() ?? 'GET',
                url: request['url']?.toString() ?? '',
                resourceType: params['type']?.toString() ?? '',
              ),
            );
            if (network.length > 200) network.removeAt(0);
          }
        }
      case 'Network.responseReceived':
        final params = message['params'];
        if (params is Map) {
          final response = params['response'];
          if (response is Map) {
            final id = params['requestId']?.toString() ?? '';
            final index = network.indexWhere((e) => e.requestId == id);
            if (index >= 0) {
              network[index]
                ..status =
                    (response['status'] as num?)?.toInt().toString() ?? ''
                ..mimeType = response['mimeType']?.toString() ?? '';
            }
          }
        }
      case 'Browser.downloadWillBegin':
        final params = message['params'];
        if (params is Map) {
          final download = BrowserDownload(
            guid: params['guid']?.toString() ?? '',
            url: params['url']?.toString() ?? '',
            suggestedFilename: params['suggestedFilename']?.toString() ?? '',
          );
          downloads.insert(0, download);
          if (downloads.length > 50) downloads.removeLast();
          onDownloadsChanged?.call();
          unawaited(_handleDownloadApproval(download));
        }
      case 'Browser.downloadProgress':
        final params = message['params'];
        if (params is Map) {
          final guid = params['guid']?.toString() ?? '';
          final index = downloads.indexWhere((d) => d.guid == guid);
          if (index >= 0) {
            final current = downloads[index];
            downloads[index] = BrowserDownload(
              guid: current.guid,
              url: current.url,
              suggestedFilename: current.suggestedFilename,
              state: params['state']?.toString() ?? current.state,
              received:
                  (params['receivedBytes'] as num?)?.toDouble() ??
                  current.received,
              total:
                  (params['totalBytes'] as num?)?.toDouble() ?? current.total,
              savedPath: current.savedPath,
            );
            onDownloadsChanged?.call();
            if (downloads[index].state == 'completed') {
              unawaited(_finalizeDownload(guid));
            }
          }
        }
    }
  }

  void _recordConsole(Object? raw) {
    if (raw is! Map) return;
    final type = (raw['type'] ?? 'log').toString();
    final args = raw['args'];
    final parts = <String>[];
    if (args is List) {
      for (final arg in args) {
        if (arg is Map) {
          parts.add(
            (arg['value'] ??
                    arg['description'] ??
                    arg['unserializableValue'] ??
                    '')
                .toString(),
          );
        } else {
          parts.add('$arg');
        }
      }
    }
    console.add(BrowserConsoleEntry(level: type, text: parts.join(' ')));
    if (console.length > 300) console.removeAt(0);
  }

  Future<void> navigate(String url) async {
    final reason = BrowserUrlPolicy.rejectReason(url);
    if (reason != null) throw BrowserException(reason);
    final uri = Uri.parse(BrowserUrlPolicy.normalize(url));
    if (uri.toString() == 'about:blank') {
      await _send('Page.navigate', {'url': 'about:blank'});
      return;
    }
    _load = Completer<void>();
    final load = _load!;
    try {
      await _send('Page.navigate', {'url': uri.toString()});
      await load.future.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      // A page with long-lived requests still has a usable DOM; continue.
    } finally {
      _load = null;
    }
  }

  Future<bool> goBack() => _goHistory(-1);

  Future<bool> goForward() => _goHistory(1);

  Future<bool> _goHistory(int delta) async {
    final history = await _send('Page.getNavigationHistory');
    final rawEntries = history['entries'];
    final current = (history['currentIndex'] as num?)?.toInt() ?? 0;
    if (rawEntries is! List || rawEntries.isEmpty) return false;
    final index = current + delta;
    if (index < 0 || index >= rawEntries.length) return false;
    final entry = rawEntries[index];
    if (entry is! Map) return false;
    final id = (entry['id'] as num?)?.toInt();
    if (id == null) return false;
    _load = Completer<void>();
    final load = _load!;
    try {
      await _send('Page.navigateToHistoryEntry', {'entryId': id});
      await load.future.timeout(const Duration(seconds: 15));
    } on TimeoutException {
      // Long-lived requests can keep the load event away; the page is usable.
    } finally {
      _load = null;
    }
    return true;
  }

  Future<void> reload() async {
    _load = Completer<void>();
    final load = _load!;
    try {
      await _send('Page.reload');
      await load.future.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      // Same tolerance as navigate.
    } finally {
      _load = null;
    }
  }

  /// Resizes the emulated page viewport so a screenshot maps 1:1 to the side
  /// panel at its current width/height.
  Future<void> setViewport(double width, double height) async {
    final w = width.round().clamp(240, 4096);
    final h = height.round().clamp(240, 4096);
    await _send('Emulation.setDeviceMetricsOverride', {
      'width': w,
      'height': h,
      'deviceScaleFactor': 1,
      'mobile': false,
    });
  }

  static const String _outlineScript = r'''
(() => {
  const lines = [];
  const skip = new Set(['SCRIPT','STYLE','NOSCRIPT','SVG','IFRAME','TEMPLATE','HEAD']);
  const walk = (el, depth) => {
    if (depth > 9 || lines.length >= 500) return;
    if (!el || !el.tagName || skip.has(el.tagName)) return;
    const tag = el.tagName.toLowerCase();
    const id = el.id ? '#' + el.id : '';
    const cls = el.classList && el.classList.length
      ? '.' + Array.from(el.classList).slice(0, 2).join('.')
      : '';
    const aria = el.getAttribute && (el.getAttribute('aria-label') ||
      el.getAttribute('aria-labelledby') || el.getAttribute('placeholder') ||
      el.getAttribute('name'));
    const role = el.getAttribute && el.getAttribute('role');
    const href = el.getAttribute && el.tagName === 'A' ? el.getAttribute('href') : null;
    let text = '';
    for (const node of el.childNodes) {
      if (node.nodeType === Node.TEXT_NODE) text += ' ' + node.textContent.trim();
    }
    text = text.trim().replace(/\s+/g, ' ');
    const value = el.tagName === 'INPUT' && el.value ? ' value="' + el.value + '"' : '';
    let line = '  '.repeat(depth) + tag + id + cls;
    if (role) line += ' role=' + role;
    if (aria) line += ' "' + String(aria).slice(0, 80) + '"';
    if (value) line += value;
    if (text) line += ' : ' + text.slice(0, 120);
    if (href) line += ' -> ' + href;
    lines.push(line);
    for (const child of el.children) walk(child, depth + 1);
  };
  walk(document.body, 0);
  return 'URL: ' + location.href + '\nTitle: ' + document.title +
    '\nViewport: ' + window.innerWidth + 'x' + window.innerHeight + '\n\n' +
    lines.join('\n');
})()
''';

  Future<String> snapshot() async {
    final text = (await evaluate(_outlineScript)).trim();
    return text.isEmpty ? '(empty page)' : text;
  }

  Future<String> evaluate(String expression) async {
    final result = await _send('Runtime.evaluate', {
      'expression': expression,
      'returnByValue': true,
      'awaitPromise': true,
      'userGesture': true,
      'replMode': true,
    });
    final exception = result['exceptionDetails'];
    if (exception is Map) {
      throw BrowserException(
        'JavaScript error: ${exception['text'] ?? exception['exception']}',
      );
    }
    final remote = result['result'];
    if (remote is! Map) return '';
    if (remote['type'] == 'undefined') return '(undefined)';
    final value = remote['value'];
    if (value == null) {
      return (remote['description'] ?? remote['unserializableValue'] ?? '')
          .toString();
    }
    if (value is String) return value;
    try {
      return const JsonEncoder.withIndent('  ').convert(value);
    } catch (_) {
      return value.toString();
    }
  }

  Future<void> click(String selector) async {
    final rect = await evaluate('''
(() => {
  const el = document.querySelector(${jsonEncode(selector)});
  if (!el) return 'null';
  el.scrollIntoView({block: 'center', inline: 'center'});
  const r = el.getBoundingClientRect();
  return JSON.stringify({x: r.left + r.width / 2, y: r.top + r.height / 2});
})()
''');
    if (rect == 'null' || rect.isEmpty) {
      throw BrowserException('No element matches: $selector');
    }
    final point = jsonDecode(rect) as Map<String, dynamic>;
    final x = (point['x'] as num).toDouble();
    final y = (point['y'] as num).toDouble();
    for (final type in ['mousePressed', 'mouseReleased']) {
      await _send('Input.dispatchMouseEvent', {
        'type': type,
        'x': x,
        'y': y,
        'button': 'left',
        'clickCount': 1,
      });
    }
  }

  Future<void> typeText(
    String selector,
    String text, {
    bool submit = false,
  }) async {
    final focused = await evaluate('''
(() => {
  const el = document.querySelector(${jsonEncode(selector)});
  if (!el) return false;
  el.focus();
  if (el.select) el.select();
  return true;
})()
''');
    if (focused != 'true') {
      throw BrowserException('No element matches: $selector');
    }
    if (text.isNotEmpty) {
      await _send('Input.insertText', {'text': text});
    }
    if (submit) await press('Enter');
  }

  static const Map<String, int> _keyCodes = {
    'Enter': 13,
    'Tab': 9,
    'Escape': 27,
    'Backspace': 8,
    'ArrowLeft': 37,
    'ArrowUp': 38,
    'ArrowRight': 39,
    'ArrowDown': 40,
  };

  Future<void> press(String key) async {
    if (!_keyCodes.containsKey(key)) {
      throw BrowserException('Unsupported key: $key');
    }
    final code = _keyCodes[key]!;
    final text = key == 'Enter' ? '\r' : '';
    await _send('Input.dispatchKeyEvent', {
      'type': 'keyDown',
      'key': key,
      'windowsVirtualKeyCode': code,
      'nativeVirtualKeyCode': code,
      if (text.isNotEmpty) 'text': text,
    });
    await _send('Input.dispatchKeyEvent', {
      'type': 'keyUp',
      'key': key,
      'windowsVirtualKeyCode': code,
      'nativeVirtualKeyCode': code,
    });
  }

  /// Clicks viewport coordinates, used by the in-app live view.
  Future<void> clickAt(double x, double y) async {
    for (final type in ['mousePressed', 'mouseReleased']) {
      await _send('Input.dispatchMouseEvent', {
        'type': type,
        'x': x,
        'y': y,
        'button': 'left',
        'clickCount': 1,
      });
    }
  }

  /// The address currently loaded in the attached tab.
  Future<String> currentUrl() => evaluate('location.href');

  /// CSS pixel size of the viewport, used to map preview taps to clicks.
  Future<({double width, double height})> viewportSize() async {
    final metrics = await _send('Page.getLayoutMetrics');
    final viewport = metrics['cssVisualViewport'] ?? metrics['visualViewport'];
    if (viewport is Map) {
      return (
        width:
            (viewport['clientWidth'] as num?)?.toDouble() ??
            (viewport['width'] as num?)?.toDouble() ??
            1280,
        height:
            (viewport['clientHeight'] as num?)?.toDouble() ??
            (viewport['height'] as num?)?.toDouble() ??
            800,
      );
    }
    return (width: 1280.0, height: 800.0);
  }

  /// Raw PNG of the current viewport, for an in-app live preview.
  Future<Uint8List> screenshotBytes({bool fullPage = false}) async {
    final result = await _send('Page.captureScreenshot', {
      'format': 'png',
      if (fullPage) 'captureBeyondViewport': true,
    });
    final data = result['data'];
    if (data is! String || data.isEmpty) {
      throw const BrowserException('Browser returned no screenshot data.');
    }
    return base64Decode(data);
  }

  /// Captures the viewport. With a workspace configured the PNG is written to
  /// `.antigravity/artifacts/` and the workspace-relative path is returned.
  Future<String> screenshot({String label = ''}) async {
    final result = await _send('Page.captureScreenshot', {'format': 'png'});
    final data = result['data'];
    if (data is! String || data.isEmpty) {
      throw const BrowserException('Browser returned no screenshot data.');
    }
    final bytes = base64Decode(data);
    final safeLabel = label.trim().isEmpty
        ? 'screenshot'
        : label
              .trim()
              .toLowerCase()
              .replaceAll(RegExp(r'[^a-z0-9._-]+'), '-')
              .replaceAll(RegExp(r'^-+|-+$'), '');
    final stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(RegExp(r'[^0-9]'), '')
        .substring(0, 14);
    final fragment = '.antigravity/artifacts/$stamp-$safeLabel.png';
    if (config.workspace.trim().isEmpty) {
      return 'data:image/png;base64,$data';
    }
    final file = File('${config.workspace}/$fragment');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes);
    return fragment;
  }

  String consoleText() {
    if (console.isEmpty) return 'No console messages.';
    return console.map((entry) => entry.line).join('\n');
  }

  Future<void> close() async {
    if (_closed) return;
    try {
      if (targetId != null) {
        await _send('Target.closeTarget', {
          'targetId': targetId,
        }, const Duration(seconds: 3));
      }
    } catch (_) {}
    _closed = true;
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          const BrowserException('Browser session closed.'),
        );
      }
    }
    _pending.clear();
    await _subscription?.cancel();
    await transport.close();
    process?.kill(ProcessSignal.sigterm);
    if (userDataDir != null && ownsUserDataDir) {
      try {
        await userDataDir!.delete(recursive: true);
      } catch (_) {}
    }
    final staging = stagingDownloadDir;
    if (staging != null && staging.isNotEmpty) {
      try {
        await Directory(staging).delete(recursive: true);
      } catch (_) {}
    }
  }
}

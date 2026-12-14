import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

  const BrowserConfig({
    this.workspace = '',
    this.executable = '',
    this.headless = true,
    this.width = 1440,
    this.height = 900,
    this.launchTimeout = const Duration(seconds: 25),
  });

  BrowserConfig copyWith(
          {String? workspace, String? executable, bool? headless}) =>
      BrowserConfig(
        workspace: workspace ?? this.workspace,
        executable: executable ?? this.executable,
        headless: headless ?? this.headless,
        width: width,
        height: height,
        launchTimeout: launchTimeout,
      );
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

  BrowserConsoleEntry({
    required this.level,
    required this.text,
    DateTime? at,
  }) : at = at ?? DateTime.now();

  String get line => '[$level] $text';
}

/// The browser subagent's hands: one Chromium tab driven over CDP.
class BrowserSession {
  final CdpTransport transport;
  final BrowserConfig config;
  final Process? process;
  final Directory? userDataDir;

  final List<BrowserConsoleEntry> console = [];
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
  }) {
    _subscription = transport.messages.listen(_onMessage);
  }

  /// Launches Chromium with a loopback DevTools port and attaches to a page.
  static Future<BrowserSession> launch(BrowserConfig config) async {
    final executable = await findBrowserExecutable(config.executable) ??
        (throw const BrowserException(
          'No Chromium/Chrome executable found. Install Chrome or set the '
          'browser executable in Settings.',
        ));
    final userData =
        await Directory.systemTemp.createTemp('antigravity-browser');
    final args = <String>[
      '--remote-debugging-port=0',
      '--user-data-dir=${userData.path}',
      '--no-first-run',
      '--no-default-browser-check',
      '--disable-background-networking',
      '--disable-sync',
      '--disable-default-apps',
      '--disable-extensions',
      '--window-size=${config.width},${config.height}',
      if (config.headless) '--headless=new',
      if (config.headless) '--hide-scrollbars',
      if (config.headless) '--mute-audio',
      'about:blank',
    ];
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
          BrowserException('Browser exited before DevTools was ready '
              '(code $code).'),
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
      await userData.delete(recursive: true).catchError((_) => userData);
      throw const BrowserException(
          'Timed out waiting for the browser to start.');
    } catch (error) {
      process.kill(ProcessSignal.sigkill);
      stderrSub.cancel();
      stdoutSub.cancel();
      await userData.delete(recursive: true).catchError((_) => userData);
      rethrow;
    }
    unawaited(exit.catchError((_) {}));

    final transport = await WebSocketCdpTransport.connect(uri);
    final session = BrowserSession(
      transport,
      config,
      process: process,
      userDataDir: userData,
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
    final target = await _send('Target.createTarget', {
      'url': 'about:blank',
    });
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
  }

  Map<String, dynamic> _params(Map<String, dynamic>? params) => {
        if (params != null) ...params,
        if (sessionId != null) 'sessionId': sessionId,
      };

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
    transport.send({
      'id': id,
      'method': method,
      'params': _params(params),
    });
    return completer.future.timeout(timeout, onTimeout: () {
      _pending.remove(id);
      throw BrowserException('$method timed out.');
    });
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
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      throw const BrowserException(
          'browser_open needs an absolute http(s) URL.');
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
        await _send('Target.closeTarget', {'targetId': targetId},
            const Duration(seconds: 3));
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
    if (userDataDir != null) {
      try {
        await userDataDir!.delete(recursive: true);
      } catch (_) {}
    }
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/services/browser.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory CDP transport: records commands, lets the test answer them and
/// push events in the same order a real browser would.
class FakeCdp implements CdpTransport {
  final StreamController<Map<String, dynamic>> _controller =
      StreamController<Map<String, dynamic>>.broadcast(sync: true);
  final List<Map<String, dynamic>> sent = [];
  void Function(Map<String, dynamic> message)? respond;
  bool closed = false;

  @override
  Stream<Map<String, dynamic>> get messages => _controller.stream;

  @override
  void send(Map<String, dynamic> message) {
    sent.add(message);
    respond?.call(message);
  }

  void reply(Map<String, dynamic> message,
      [Map<String, dynamic> result = const {}]) {
    _controller.add({'id': message['id'], 'result': result});
  }

  void fail(Map<String, dynamic> message, String error) {
    _controller.add({
      'id': message['id'],
      'error': {'code': -32000, 'message': error},
    });
  }

  void event(String method, [Map<String, dynamic> params = const {}]) {
    _controller.add({'method': method, 'params': params});
  }

  List<Map<String, dynamic>> commands(String method) =>
      sent.where((m) => m['method'] == method).toList();

  @override
  Future<void> close() async {
    closed = true;
    await _controller.close();
  }
}

void main() {
  test('parseDevToolsUrl extracts the browser websocket', () {
    expect(
      parseDevToolsUrl(
        'DevTools listening on ws://127.0.0.1:43210/devtools/browser/abc',
      ).toString(),
      'ws://127.0.0.1:43210/devtools/browser/abc',
    );
    expect(parseDevToolsUrl('no socket here'), isNull);
  });

  test('attach creates a tab, attaches flattened and enables domains',
      () async {
    final cdp = FakeCdp();
    cdp.respond = (message) {
      switch (message['method']) {
        case 'Target.createTarget':
          cdp.reply(message, {'targetId': 'tab-1'});
        case 'Target.attachToTarget':
          cdp.reply(message, {'sessionId': 'session-1'});
        default:
          cdp.reply(message);
      }
    };
    final session = BrowserSession(cdp, const BrowserConfig());
    await session.attach();

    expect(session.targetId, 'tab-1');
    expect(session.sessionId, 'session-1');
    expect(
        cdp.commands('Page.enable').single['params']['sessionId'], 'session-1');
    expect(cdp.commands('Runtime.enable').single['params']['sessionId'],
        'session-1');
    // createTarget/attach are browser-level, so they carry no session id.
    expect(cdp.commands('Target.createTarget').single['params']['sessionId'],
        isNull);

    cdp.respond = (message) => cdp.reply(message);
    await session.close();
    expect(cdp.closed, isTrue);
  });

  test('navigate waits for the page load event', () async {
    final cdp = FakeCdp();
    cdp.respond = (message) {
      if (message['method'] == 'Page.navigate') {
        cdp.reply(message);
        cdp.event('Page.loadEventFired');
      } else {
        cdp.reply(message);
      }
    };
    final session = BrowserSession(cdp, const BrowserConfig());
    await session.navigate('https://example.com/docs');
    expect(
      cdp.commands('Page.navigate').single['params']['url'],
      'https://example.com/docs',
    );

    await expectLater(
      session.navigate('javascript:alert(1)'),
      throwsA(isA<BrowserException>()),
    );
    await session.close();
  });

  test('snapshot returns the evaluate result', () async {
    final cdp = FakeCdp();
    cdp.respond = (message) {
      if (message['method'] == 'Runtime.evaluate') {
        cdp.reply(message, {
          'result': {
            'type': 'string',
            'value': 'URL: https://a.test\nTitle: A\n\nbody\n  h1 : Hi',
          },
        });
      } else {
        cdp.reply(message);
      }
    };
    final session = BrowserSession(cdp, const BrowserConfig());
    final snapshot = await session.snapshot();
    expect(snapshot, contains('URL: https://a.test'));
    expect(snapshot, contains('h1 : Hi'));
    expect(
      cdp.commands('Runtime.evaluate').single['params']['returnByValue'],
      isTrue,
    );
    await session.close();
  });

  test('click dispatches a real mouse press and release at the center',
      () async {
    final cdp = FakeCdp();
    cdp.respond = (message) {
      if (message['method'] == 'Runtime.evaluate') {
        cdp.reply(message, {
          'result': {'type': 'string', 'value': '{"x":120.0,"y":48.0}'},
        });
      } else {
        cdp.reply(message);
      }
    };
    final session = BrowserSession(cdp, const BrowserConfig());
    await session.click('#submit');
    final events = cdp.commands('Input.dispatchMouseEvent');
    expect(events, hasLength(2));
    expect(events.first['params']['type'], 'mousePressed');
    expect(events.last['params']['type'], 'mouseReleased');
    expect(events.first['params']['x'], 120.0);
    expect(events.first['params']['y'], 48.0);
    await session.close();
  });

  test('click fails when the selector matches nothing', () async {
    final cdp = FakeCdp();
    cdp.respond = (message) {
      if (message['method'] == 'Runtime.evaluate') {
        cdp.reply(message, {
          'result': {'type': 'string', 'value': 'null'},
        });
      } else {
        cdp.reply(message);
      }
    };
    final session = BrowserSession(cdp, const BrowserConfig());
    await expectLater(
      session.click('#missing'),
      throwsA(
        isA<BrowserException>().having(
          (error) => error.message,
          'message',
          contains('#missing'),
        ),
      ),
    );
    await session.close();
  });

  test('type inserts text and presses Enter when submit is set', () async {
    final cdp = FakeCdp();
    cdp.respond = (message) {
      if (message['method'] == 'Runtime.evaluate') {
        cdp.reply(message, {
          'result': {'type': 'boolean', 'value': true}
        });
      } else {
        cdp.reply(message);
      }
    };
    final session = BrowserSession(cdp, const BrowserConfig());
    await session.typeText('#q', 'antigravity', submit: true);
    expect(cdp.commands('Input.insertText').single['params']['text'],
        'antigravity');
    final keys = cdp.commands('Input.dispatchKeyEvent');
    expect(keys, hasLength(2));
    expect(keys.first['params']['key'], 'Enter');
    await session.close();
  });

  test('screenshot writes a png artifact into the workspace', () async {
    final cdp = FakeCdp();
    final png = base64Encode([137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3]);
    cdp.respond = (message) {
      if (message['method'] == 'Page.captureScreenshot') {
        cdp.reply(message, {'data': png});
      } else {
        cdp.reply(message);
      }
    };
    final dir = await Directory.systemTemp.createTemp('browser_shot');
    addTearDown(() => dir.delete(recursive: true));
    final session = BrowserSession(
      cdp,
      BrowserConfig(workspace: dir.path),
    );
    final path = await session.screenshot(label: 'Home Page');
    expect(path, startsWith('.antigravity/artifacts/'));
    expect(path, endsWith('home-page.png'));
    final file = File('${dir.path}/$path');
    expect(await file.exists(), isTrue);
    expect(await file.readAsBytes(), base64Decode(png));
    await session.close();
  });

  test('console events are collected, including uncaught errors', () async {
    final cdp = FakeCdp();
    cdp.respond = (message) => cdp.reply(message);
    final session = BrowserSession(cdp, const BrowserConfig());
    cdp.event('Runtime.consoleAPICalled', {
      'type': 'log',
      'args': [
        {'value': 'ready'},
        {'value': 42},
      ],
    });
    cdp.event('Runtime.exceptionThrown', {
      'exceptionDetails': {
        'text': 'Uncaught',
        'exception': {'description': 'TypeError: x is not a function'},
      },
    });
    await Future<void>.delayed(Duration.zero);
    final text = session.consoleText();
    expect(text, contains('[log] ready 42'));
    expect(text, contains('TypeError: x is not a function'));
    await session.close();
  });

  test('DevTools errors surface as BrowserException', () async {
    final cdp = FakeCdp();
    cdp.respond = (message) => cdp.fail(message, 'no such target');
    final session = BrowserSession(cdp, const BrowserConfig());
    await expectLater(
      session.evaluate('1 + 1'),
      throwsA(
        isA<BrowserException>().having(
          (error) => error.message,
          'message',
          contains('no such target'),
        ),
      ),
    );
    await session.close();
  });
}

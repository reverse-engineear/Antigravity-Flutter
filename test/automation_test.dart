import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:antigravity_flutter/core/services/browser.dart';
import 'package:antigravity_flutter/core/services/computer.dart';
import 'package:antigravity_flutter/core/services/flags.dart';
import 'package:antigravity_flutter/core/services/hooks.dart';
import 'package:antigravity_flutter/core/services/inbox.dart';
import 'package:antigravity_flutter/core/services/memory.dart';
import 'package:antigravity_flutter/core/services/permissions.dart';
import 'package:antigravity_flutter/core/services/schedules.dart';
import 'package:antigravity_flutter/core/services/tools.dart';
import 'package:antigravity_flutter/core/state/automation_hub.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeCdp implements CdpTransport {
  final StreamController<Map<String, dynamic>> _controller =
      StreamController<Map<String, dynamic>>.broadcast(sync: true);
  final List<Map<String, dynamic>> sent = [];
  void Function(Map<String, dynamic>)? respond;

  @override
  Stream<Map<String, dynamic>> get messages => _controller.stream;

  @override
  void send(Map<String, dynamic> message) {
    sent.add(message);
    respond?.call(message);
  }

  void reply(
    Map<String, dynamic> message, [
    Map<String, dynamic> result = const {},
  ]) {
    _controller.add({'id': message['id'], 'result': result});
  }

  void event(String method, [Map<String, dynamic> params = const {}]) {
    _controller.add({'method': method, 'params': params});
  }

  List<Map<String, dynamic>> commands(String method) =>
      sent.where((m) => m['method'] == method).toList();

  @override
  Future<void> close() async {
    await _controller.close();
  }
}

void main() {
  group('permissions', () {
    test('remember, match prefixes, revoke and round-trip', () {
      final store = PermissionStore();
      store.remember('fs.write:/tmp/app', 'sandbox', true);
      final grant = store.lookup('fs.write:/tmp/app/src/main.dart');
      expect(grant, isNotNull);
      expect(grant!.decision, 'allow');
      expect(store.preauthorized('fs.read:/etc/passwd'), isNull);

      final json = store.toJson();
      final restored = PermissionStore()..load(json);
      expect(restored.grants.single.scope, 'fs.write:/tmp/app');
      expect(restored.lookup('fs.write:/tmp/app/a/b'), isNotNull);

      store.revokeAll();
      expect(store.grants, isEmpty);
    });

    test('denials and wildcards are honored', () {
      final store = PermissionStore();
      store.remember('command:rm', 'dangerous', false);
      expect(store.preauthorized('command:rm')!.allowed, isFalse);
      store.remember('fs.read:*', 'everything', true);
      expect(store.preauthorized('fs.read:/anywhere/x')!.allowed, isTrue);
    });

    test('scopeForTool maps tools to stable scopes', () {
      expect(
        scopeForTool('write_file', {'path': 'a/b.txt'}),
        'fs.write:a/b.txt',
      );
      expect(
        scopeForTool('run_command', {'command': 'git status'}),
        'command:git',
      );
      expect(scopeForTool('mcp__github__issues', {}), 'mcp:github');
      expect(scopeForTool('browser_click', {}), 'browser');
    });
  });

  group('schedules', () {
    test('create, due, recurring advance, cancel', () {
      final store = ScheduleStore();
      final past = DateTime.now().toUtc().subtract(const Duration(minutes: 1));
      final item = store.add(
        prompt: 'run tests',
        when: past,
        recurrence: 'daily',
      );
      expect(store.due(), hasLength(1));

      final now = DateTime.now().toUtc();
      final next = item.advance(now);
      expect(next.difference(now), const Duration(days: 1));

      final future = store.add(
        prompt: 'later',
        when: DateTime.now().toUtc().add(const Duration(hours: 2)),
      );
      expect(store.items, hasLength(2));
      // The daily item was advanced past now by the first due() call.
      expect(store.due(), isEmpty);
      expect(store.remove(future.id), isTrue);
      expect(store.items, hasLength(1));
    });

    test('parseWhen understands ISO and relative delays', () {
      final iso = parseWhen('2030-01-02T03:04:05Z');
      expect(iso, DateTime.utc(2030, 1, 2, 3, 4, 5).toUtc());
      expect(parseWhen('10m'), isNotNull);
      expect(parseWhen('nonsense'), isNull);
    });
  });

  group('memory', () {
    test('add, search by relevance, touch, consolidate, remove', () {
      final store = MemoryStore();
      final entry = store.add(
        'The API uses snake_case JSON responses.',
        tags: ['api', 'json'],
      );
      final hit = store.search('snake_case API json');
      expect(hit.first.entry.id, entry.id);
      store.touch(entry.id);
      expect(store.entries.first.uses, 1);

      store.add('The API uses snake_case JSON responses.');
      expect(store.consolidate(), 1);
      expect(store.entries, hasLength(1));
      expect(store.remove(store.entries.single.id), isTrue);
      expect(store.entries, isEmpty);
    });

    test('recall is scoped to the project, plus global notes', () {
      final store = MemoryStore();
      store.add('Project A uses a Makefile test target.', project: '/work/a');
      store.add('Project B uses pnpm workspaces.', project: '/work/b');
      store.add('The user prefers concise answers.', scope: 'user');
      store.add('Legacy note from before scoping existed.');

      final inA = store.search('answers makefile', project: '/work/a');
      final texts = inA.map((hit) => hit.entry.text).toList();
      expect(texts, contains('Project A uses a Makefile test target.'));
      expect(texts, isNot(contains('Project B uses pnpm workspaces.')));
      expect(texts, contains('The user prefers concise answers.'));
      // Legacy entries stay visible until their scope is edited.
      expect(
        store.search('scoping', project: '/work/a').single.entry.text,
        'Legacy note from before scoping existed.',
      );

      final globalOnly = store.search('pnpm', project: '/work/c');
      expect(globalOnly, isEmpty);
      expect(
        store.render('makefile', project: '/work/a'),
        contains('Makefile'),
      );
      expect(store.render('makefile', project: '/work/b'), isEmpty);
    });

    test('editing a note changes its text and tags', () {
      final store = MemoryStore();
      final entry = store.add('old wording', tags: ['a']);
      expect(
        store.update(entry.id, text: 'new wording', tags: ['b', 'c']),
        isTrue,
      );
      final updated = store.entries.single;
      expect(updated.text, 'new wording');
      expect(updated.tags, ['b', 'c']);
      expect(store.update('missing', text: 'x'), isFalse);
      // Empty text does not erase the note.
      expect(store.update(entry.id, text: '   '), isTrue);
      expect(store.entries.single.text, 'new wording');
    });

    test('scope labels hide the project path', () {
      expect(MemoryStore.scopeLabel('workspace@/work/a'), 'workspace');
      expect(MemoryStore.scopeLabel('global'), 'global');
    });
  });

  group('inbox', () {
    test('unread count, mark read, remove', () {
      final store = InboxStore();
      final item = store.add(
        title: 'Done',
        body: 'build finished',
        kind: 'result',
      );
      expect(store.unread, 1);
      store.markRead(item.id);
      expect(store.unread, 0);
      expect(store.items.single.read, isTrue);
      expect(store.remove(item.id), isTrue);
      expect(store.items, isEmpty);
    });
  });

  group('flags and usage', () {
    test('defaults, overrides and JSON persistence', () {
      final flags = FeatureFlags();
      final first = FeatureFlags.defaults.keys.first;
      expect(flags.isEnabled(first), FeatureFlags.defaults[first]);
      flags.set(first, !flags.isEnabled(first));
      final restored = FeatureFlags.fromJson(flags.toJson());
      expect(restored.isEnabled(first), flags.isEnabled(first));
      expect(restored.describe(), contains(first));
    });
  });

  group('imports organizer', () {
    test('sorts and de-duplicates a leading import block', () {
      const source = '''
library app;

import 'z.dart';
import 'a.dart';
import 'a.dart';

void main() {}
''';
      final organized = organizeDartImports(source);
      expect(
        organized,
        "library app;\n\nimport 'a.dart';\nimport 'z.dart';\n\nvoid main() {}\n",
      );
      expect(organizeDartImports(organized), organized);
    });

    test('leaves files without imports alone', () {
      expect(organizeDartImports('void main() {}'), 'void main() {}');
    });
  });

  group('tool runner additions', () {
    test('view_file numbers the requested range', () async {
      final dir = await Directory.systemTemp.createTemp('agy-tools');
      addTearDown(() => dir.delete(recursive: true));
      await File('${dir.path}/a.txt').writeAsString('one\ntwo\nthree\n');
      final runner = ToolRunner(dir.path);
      final result = await runner.run('view_file', {
        'path': 'a.txt',
        'start_line': 2,
        'end_line': 3,
      });
      expect(result.failed, isFalse);
      expect(result.output, '2: two\n3: three');
    });

    test('code_action organize_imports rewrites the file', () async {
      final dir = await Directory.systemTemp.createTemp('agy-tools');
      addTearDown(() => dir.delete(recursive: true));
      await File(
        '${dir.path}/a.dart',
      ).writeAsString("import 'z.dart';\nimport 'a.dart';\n\nvoid main() {}\n");
      final runner = ToolRunner(dir.path);
      final result = await runner.run('code_action', {
        'path': 'a.dart',
        'action': 'organize_imports',
      });
      expect(result.failed, isFalse);
      expect(result.diff, isNotNull);
      final text = await File('${dir.path}/a.dart').readAsString();
      expect(
        text.indexOf("import 'a.dart'"),
        lessThan(text.indexOf("import 'z.dart'")),
      );
    });
  });

  group('automation hub', () {
    test('routes memory, permissions and schedules', () async {
      final hub = AutomationHub();
      final tmp = await Directory.systemTemp.createTemp('agy-hub');
      addTearDown(() => tmp.delete(recursive: true));

      final remembered = await hub.handle(
        'remember',
        {'text': 'Deploys use make ship.', 'scope': 'workspace'},
        workspacePath: tmp.path,
        modelId: 'test',
      );
      expect(remembered!.failed, isFalse);
      final recalled = await hub.handle(
        'recall',
        {'query': 'how do deploys work?'},
        workspacePath: tmp.path,
        modelId: 'test',
      );
      expect(recalled!.output, contains('make ship'));

      final listed = await hub.handle(
        'list_permissions',
        {},
        workspacePath: tmp.path,
        modelId: 'test',
      );
      expect(listed!.output, contains('No stored permission'));

      final created = await hub.handle(
        'schedule',
        {'action': 'create', 'prompt': 'shipping check', 'when': '1h'},
        workspacePath: tmp.path,
        modelId: 'test',
      );
      expect(created!.output, contains('Scheduled'));
      final listedSchedules = await hub.handle(
        'schedule',
        {'action': 'list'},
        workspacePath: tmp.path,
        modelId: 'test',
      );
      expect(listedSchedules!.output, contains('shipping check'));

      final disabled = await hub.handle(
        'computer_status',
        {},
        workspacePath: tmp.path,
        modelId: 'test',
      );
      expect(disabled!.failed, isTrue);
      expect(disabled.output, contains('computer_use'));

      hub.flags.set('computer_use', true);
      final status = await hub.handle(
        'computer_status',
        {},
        workspacePath: tmp.path,
        modelId: 'test',
      );
      expect(status!.output, contains('·'));

      final unknown = await hub.handle(
        'not_a_tool',
        {},
        workspacePath: tmp.path,
        modelId: 'test',
      );
      expect(unknown, isNull);
    });
  });

  group('browser tabs and files', () {
    test('lists, selects, opens and closes tabs', () async {
      final cdp = FakeCdp();
      var created = 5;
      final pages = <Map<String, dynamic>>[
        {'targetId': 'tab-1', 'type': 'page', 'url': 'https://a', 'title': 'A'},
        {'targetId': 'tab-2', 'type': 'page', 'url': 'https://b', 'title': 'B'},
        {'targetId': 'worker', 'type': 'service_worker', 'url': ''},
      ];
      cdp.respond = (message) {
        switch (message['method']) {
          case 'Target.getTargets':
            cdp.reply(message, {'targetInfos': pages});
          case 'Target.attachToTarget':
            cdp.reply(message, {
              'sessionId': 's-${message['params']['targetId']}',
            });
          case 'Target.createTarget':
            created += 1;
            pages.add({
              'targetId': 'tab-$created',
              'type': 'page',
              'url': '',
              'title': '',
            });
            cdp.reply(message, {'targetId': 'tab-$created'});
          case 'Target.closeTarget':
            pages.removeWhere(
              (page) => page['targetId'] == message['params']['targetId'],
            );
            cdp.reply(message);
          default:
            cdp.reply(message);
        }
      };
      final session = BrowserSession(cdp, const BrowserConfig());
      await session.attach();

      final tabs = await session.tabs();
      // attach() itself created tab-6, so it is listed alongside the two pages.
      expect(tabs.map((t) => t.id), ['tab-1', 'tab-2', 'tab-6']);
      expect(tabs.first.label, 'A');

      final selected = await session.selectTab('B');
      expect(selected.id, 'tab-2');
      expect(session.targetId, 'tab-2');
      expect(cdp.commands('Target.getTargets').last['params'], isNull);

      final opened = await session.newTab('');
      expect(opened.id, 'tab-7');
      expect(session.targetId, 'tab-7');

      await session.closeTab('tab-7');
      expect(
        cdp.commands('Target.closeTarget').single['params']['targetId'],
        'tab-7',
      );

      await expectLater(
        session.selectTab('missing'),
        throwsA(isA<BrowserException>()),
      );
    });

    test('records download events and uploads real files', () async {
      final dir = await Directory.systemTemp.createTemp('agy-browser');
      addTearDown(() => dir.delete(recursive: true));
      final upload = File('${dir.path}/upload.txt')..writeAsStringSync('hi');
      final cdp = FakeCdp();
      cdp.respond = (message) {
        switch (message['method']) {
          case 'Target.createTarget':
            cdp.reply(message, {'targetId': 'tab-1'});
          case 'Target.attachToTarget':
            cdp.reply(message, {'sessionId': 'session-1'});
          case 'DOM.getDocument':
            cdp.reply(message, {
              'root': {'nodeId': 1},
            });
          case 'DOM.querySelector':
            cdp.reply(message, {'nodeId': 7});
          default:
            cdp.reply(message);
        }
      };
      final session = BrowserSession(cdp, const BrowserConfig());
      await session.attach();

      cdp.event('Browser.downloadWillBegin', {
        'guid': 'g1',
        'url': 'https://example.com/file.zip',
        'suggestedFilename': 'file.zip',
      });
      cdp.event('Browser.downloadProgress', {
        'guid': 'g1',
        'state': 'completed',
        'receivedBytes': 2048,
        'totalBytes': 2048,
      });
      expect(session.downloadsText(), contains('file.zip'));
      expect(session.downloadsText(), contains('completed'));

      await session.setDownloadDir('${dir.path}/downloads');
      expect(
        cdp
            .commands('Browser.setDownloadBehavior')
            .single['params']['downloadPath'],
        '${dir.path}/downloads',
      );

      await session.uploadFiles('input[type=file]', [upload.path]);
      expect(cdp.commands('DOM.setFileInputFiles').single['params']['files'], [
        upload.path,
      ]);

      await expectLater(
        session.uploadFiles('input', ['${dir.path}/missing.txt']),
        throwsA(isA<BrowserException>()),
      );
    });
  });

  test('hover, scroll, wait, select and network capture', () async {
    final cdp = FakeCdp();
    cdp.respond = (message) {
      switch (message['method']) {
        case 'Target.createTarget':
          cdp.reply(message, {'targetId': 'tab-1'});
        case 'Target.attachToTarget':
          cdp.reply(message, {'sessionId': 'session-1'});
        case 'Runtime.evaluate':
          final expression = message['params']['expression'] as String;
          String value = 'true';
          if (expression.contains('#missing')) {
            value = 'null';
          } else if (expression.contains('getBoundingClientRect')) {
            value = '{"x":10,"y":20}';
          } else if (expression.contains('el.value =')) {
            value = 'chosen';
          }
          cdp.reply(message, {
            'result': {'type': 'string', 'value': value},
          });
        default:
          cdp.reply(message);
      }
    };
    final session = BrowserSession(cdp, const BrowserConfig());
    await session.attach();

    await session.hover('#menu');
    expect(
      cdp.commands('Input.dispatchMouseEvent').single['params']['type'],
      'mouseMoved',
    );
    await session.scroll(deltaY: 300);
    expect(
      cdp.commands('Runtime.evaluate').last['params']['expression'],
      contains('300'),
    );
    expect(await session.waitFor(selector: '#ready'), contains('#ready'));
    expect(await session.selectOption('select', 'chosen'), 'chosen');

    cdp.event('Network.requestWillBeSent', {
      'requestId': 'r1',
      'type': 'Fetch',
      'request': {'method': 'GET', 'url': 'https://api.test/data'},
    });
    cdp.event('Network.responseReceived', {
      'requestId': 'r1',
      'response': {'status': 200, 'mimeType': 'application/json'},
    });
    expect(session.networkText(), contains('200 GET https://api.test/data'));

    await expectLater(
      session.hover('#missing'),
      throwsA(isA<BrowserException>()),
    );
  });

  group('hooks', () {
    test('parse, match and block on failure', () async {
      final dir = await Directory.systemTemp.createTemp('agy-hooks');
      addTearDown(() => dir.delete(recursive: true));
      await Directory('${dir.path}/.antigravity').create(recursive: true);
      await File('${dir.path}/.antigravity/hooks.json').writeAsString('''
{
  "before_tool": [
    {"match": "run_command", "command": "echo checking", "blocking": true},
    {"match": "run_command", "command": "exit 3", "blocking": true}
  ],
  "after_tool": [
    {"match": "write_*", "command": "echo wrote"}
  ]
}
''');
      final runner = HookRunner(dir.path);
      final hooks = await runner.load();
      expect(hooks, hasLength(3));
      expect(
        hooks
            .where((h) => h.event == 'after_tool')
            .single
            .appliesTo('write_file'),
        isTrue,
      );

      final before = await runner.run(hooks, 'before_tool', 'run_command');
      expect(before, isNotNull);
      expect(before!.blocked, isTrue);
      expect(before.output, contains('checking'));

      final after = await runner.run(hooks, 'after_tool', 'write_file');
      expect(after!.blocked, isFalse);
      expect(after.output, contains('wrote'));

      final none = await runner.run(hooks, 'before_tool', 'read_file');
      expect(none, isNull);
    });
  });

  test('live view: screenshot bytes, viewport and click at', () async {
    final cdp = FakeCdp();
    cdp.respond = (message) {
      switch (message['method']) {
        case 'Target.createTarget':
          cdp.reply(message, {'targetId': 'tab-1'});
        case 'Target.attachToTarget':
          cdp.reply(message, {'sessionId': 'session-1'});
        case 'Page.captureScreenshot':
          cdp.reply(message, {'data': base64Encode(utf8.encode('png!'))});
        case 'Page.getLayoutMetrics':
          cdp.reply(message, {
            'cssVisualViewport': {'clientWidth': 1000, 'clientHeight': 700},
          });
        case 'Runtime.evaluate':
          cdp.reply(message, {
            'result': {'type': 'string', 'value': 'https://example.com/a'},
          });
        default:
          cdp.reply(message);
      }
    };
    final session = BrowserSession(cdp, const BrowserConfig());
    await session.attach();

    expect(utf8.decode(await session.screenshotBytes()), 'png!');
    expect(
      cdp.commands('Page.captureScreenshot').single['params']['format'],
      'png',
    );
    expect(await session.currentUrl(), 'https://example.com/a');

    final viewport = await session.viewportSize();
    expect(viewport.width, 1000);
    expect(viewport.height, 700);

    await session.clickAt(12.5, 34.5);
    final clicks = cdp.commands('Input.dispatchMouseEvent');
    expect(clicks.map((c) => c['params']['type']), [
      'mousePressed',
      'mouseReleased',
    ]);
    expect(clicks.first['params']['x'], 12.5);
    expect(clicks.first['params']['y'], 34.5);
  });

  test('url policy blocks non-web schemes and normalizes hosts', () async {
    expect(BrowserUrlPolicy.allows('https://example.com/a'), isTrue);
    expect(BrowserUrlPolicy.allows('http://localhost:3000'), isTrue);
    expect(BrowserUrlPolicy.allows('example.com/docs'), isTrue);
    expect(BrowserUrlPolicy.allows('about:blank'), isTrue);
    expect(BrowserUrlPolicy.allows('file:///etc/passwd'), isFalse);
    expect(BrowserUrlPolicy.allows('chrome://settings'), isFalse);
    expect(BrowserUrlPolicy.allows('javascript:alert(1)'), isFalse);
    expect(BrowserUrlPolicy.allows('data:text/html,hi'), isFalse);
    expect(BrowserUrlPolicy.allows('   '), isFalse);
    expect(BrowserUrlPolicy.rejectReason('ftp://x'), contains('http'));

    expect(BrowserUrlPolicy.normalize('example.com'), 'https://example.com');
    expect(BrowserUrlPolicy.normalize('  '), 'about:blank');
    expect(
      BrowserUrlPolicy.normalize('https://example.com/a?b=1'),
      'https://example.com/a?b=1',
    );

    final cdp = FakeCdp();
    cdp.respond = (message) {
      if (message['method'] == 'Target.createTarget') {
        cdp.reply(message, {'targetId': 'tab-1'});
      } else if (message['method'] == 'Target.attachToTarget') {
        cdp.reply(message, {'sessionId': 'session-1'});
      } else {
        cdp.reply(message);
      }
    };
    final session = BrowserSession(cdp, const BrowserConfig());
    await session.attach();
    await expectLater(
      session.navigate('file:///etc/passwd'),
      throwsA(isA<BrowserException>()),
    );
    expect(cdp.commands('Page.navigate'), isEmpty);
    await expectLater(
      session.newTab('chrome://version'),
      throwsA(isA<BrowserException>()),
    );
  });

  test('screen geometry parses each platform and maps preview clicks', () {
    expect(ScreenGeometry.parseDisplayGeometry('1920 1080'), (
      width: 1920,
      height: 1080,
    ));
    expect(ScreenGeometry.parseDisplayGeometry('  3840\t2160\n'), (
      width: 3840,
      height: 2160,
    ));
    expect(ScreenGeometry.parseDisplayGeometry('not a size'), isNull);
    expect(ScreenGeometry.parseDisplayGeometry('0 0'), isNull);

    expect(ScreenGeometry.parseDesktopBounds('0, 0, 1440, 900'), (
      width: 1440,
      height: 900,
    ));
    expect(ScreenGeometry.parseDesktopBounds('-100, -50, 1820, 1030'), (
      width: 1920,
      height: 1080,
    ));
    expect(ScreenGeometry.parseDesktopBounds('1440, 900'), isNull);

    const screen = (width: 1920, height: 1080);
    final middle = ScreenGeometry.toScreen(
      (x: 320, y: 180),
      (width: 640, height: 360),
      screen,
    );
    expect(middle, (x: 960, y: 540));

    final bottomRight = ScreenGeometry.toScreen(
      (x: 2000, y: 2000),
      (width: 640, height: 360),
      screen,
    );
    expect(bottomRight, (x: 1919, y: 1079));

    expect(
      ScreenGeometry.toScreen((x: 10, y: 10), (width: 0, height: 0), screen),
      (x: 0, y: 0),
    );
  });
}

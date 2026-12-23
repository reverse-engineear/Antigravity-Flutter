import 'dart:async';
import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/browser.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeCdp implements CdpTransport {
  final StreamController<Map<String, dynamic>> _controller =
      StreamController<Map<String, dynamic>>.broadcast(sync: true);
  final List<Map<String, dynamic>> sent = [];

  @override
  Stream<Map<String, dynamic>> get messages => _controller.stream;

  @override
  void send(Map<String, dynamic> message) {
    sent.add(message);
    if (message['method'] == 'Browser.cancelDownload') {
      _controller.add({'id': message['id'], 'result': <String, dynamic>{}});
    }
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

Future<void> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  test('persistent profile settings survive a JSON round trip', () {
    final settings = AppSettings(
      browserPersistentProfile: true,
      browserProfileDir: '/tmp/profile',
    );
    final copy = AppSettings.fromJson(settings.toJson());
    expect(copy.browserPersistentProfile, isTrue);
    expect(copy.browserProfileDir, '/tmp/profile');
    expect(AppSettings.fromJson(const {}).browserPersistentProfile, isFalse);
  });

  test('approved download moves from staging into the workspace', () async {
    final cdp = FakeCdp();
    final staging = Directory.systemTemp.createTempSync('agy-stage-');
    final target = Directory.systemTemp.createTempSync('agy-target-');
    addTearDown(() {
      try {
        staging.deleteSync(recursive: true);
      } catch (_) {}
      try {
        target.deleteSync(recursive: true);
      } catch (_) {}
    });
    final session = BrowserSession(cdp, const BrowserConfig())
      ..stagingDownloadDir = staging.path
      ..approvedDownloadDir = target.path
      ..approveDownload = (_) async => true;

    cdp.event('Browser.downloadWillBegin', {
      'guid': 'g-1',
      'url': 'https://example.com/report.pdf',
      'suggestedFilename': 'report.pdf',
    });
    File('${staging.path}/g-1').writeAsStringSync('PDFDATA');
    cdp.event('Browser.downloadProgress', {
      'guid': 'g-1',
      'state': 'completed',
      'receivedBytes': 7,
      'totalBytes': 7,
    });
    await _waitFor(() => session.downloads.single.savedPath != null);

    final saved = File('${target.path}/report.pdf');
    expect(saved.existsSync(), isTrue);
    expect(saved.readAsStringSync(), 'PDFDATA');
    expect(session.downloads.single.savedPath, saved.path);
    expect(session.downloads.single.state, 'completed');

    // A second file with the same name gets a numeric suffix.
    cdp.event('Browser.downloadWillBegin', {
      'guid': 'g-2',
      'url': 'https://example.com/report.pdf',
      'suggestedFilename': 'report.pdf',
    });
    File('${staging.path}/g-2').writeAsStringSync('SECOND');
    cdp.event('Browser.downloadProgress', {
      'guid': 'g-2',
      'state': 'completed',
    });
    await _waitFor(() => File('${target.path}/report_1.pdf').existsSync());
    expect(File('${target.path}/report_1.pdf').existsSync(), isTrue);
    await session.close();
  });

  test('denied download is cancelled and never enters the workspace', () async {
    final cdp = FakeCdp();
    final staging = Directory.systemTemp.createTempSync('agy-stage-');
    final target = Directory.systemTemp.createTempSync('agy-target-');
    addTearDown(() {
      try {
        staging.deleteSync(recursive: true);
      } catch (_) {}
      try {
        target.deleteSync(recursive: true);
      } catch (_) {}
    });
    final session = BrowserSession(cdp, const BrowserConfig())
      ..stagingDownloadDir = staging.path
      ..approvedDownloadDir = target.path
      ..approveDownload = (_) async => false;

    cdp.event('Browser.downloadWillBegin', {
      'guid': 'g-bad',
      'url': 'https://example.com/evil.exe',
      'suggestedFilename': '../../evil.exe',
    });
    File('${staging.path}/g-bad').writeAsStringSync('STAGED');
    cdp.event('Browser.downloadProgress', {
      'guid': 'g-bad',
      'state': 'completed',
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(session.downloads.single.state, 'denied');
    expect(session.downloads.single.savedPath, isNull);
    expect(cdp.commands('Browser.cancelDownload'), hasLength(1));
    expect(target.listSync(), isEmpty);
    await session.close();
  });

  test('safe filename strips traversal and keeps the file in target', () async {
    final cdp = FakeCdp();
    final staging = Directory.systemTemp.createTempSync('agy-stage-');
    final parent = Directory.systemTemp.createTempSync('agy-target-');
    addTearDown(() {
      try {
        staging.deleteSync(recursive: true);
      } catch (_) {}
      try {
        parent.deleteSync(recursive: true);
      } catch (_) {}
    });
    final target = Directory('${parent.path}/downloads')..createSync();
    final session = BrowserSession(cdp, const BrowserConfig())
      ..stagingDownloadDir = staging.path
      ..approvedDownloadDir = target.path
      ..approveDownload = (_) async => true;

    cdp.event('Browser.downloadWillBegin', {
      'guid': 'g-trav',
      'url': 'https://example.com/x',
      'suggestedFilename': '../../escape.txt',
    });
    File('${staging.path}/g-trav').writeAsStringSync('DATA');
    cdp.event('Browser.downloadProgress', {
      'guid': 'g-trav',
      'state': 'completed',
    });
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(File('${target.path}/escape.txt').existsSync(), isTrue);
    expect(File('${parent.path}/escape.txt').existsSync(), isFalse);
    await session.close();
  });

  test(
    'close keeps a persistent profile directory but deletes staging',
    () async {
      final profile = Directory.systemTemp.createTempSync('agy-profile-');
      final staging = Directory.systemTemp.createTempSync('agy-stage-');
      addTearDown(() {
        try {
          profile.deleteSync(recursive: true);
        } catch (_) {}
      });
      final cdp = FakeCdp();
      final session = BrowserSession(
        cdp,
        const BrowserConfig(persistentProfile: true, profileDir: ''),
        userDataDir: profile,
        ownsUserDataDir: false,
      )..stagingDownloadDir = staging.path;
      await session.close();
      expect(profile.existsSync(), isTrue);
      expect(staging.existsSync(), isFalse);
    },
  );
}

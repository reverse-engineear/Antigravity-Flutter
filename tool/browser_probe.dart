// Host diagnostic for the browser runtime.
//
// The browser panel and the browser_* tools drive a real Chromium over the
// DevTools protocol. Whether that works is a property of the host (binary
// present, kernel permits it, sandbox flags), so it is checked by launching a
// browser rather than assumed. Exits 0 only when a page actually rendered.
//
// Usage: dart run tool/browser_probe.dart [--features] [executable]
import 'dart:async';
import 'dart:io';

import 'package:antigravity_flutter/core/services/browser.dart';

Future<void> main(List<String> args) async {
  final features = args.contains('--features');
  final positional = args.where((arg) => !arg.startsWith('-')).toList();
  final explicit = positional.isNotEmpty ? positional.first : '';
  final executable = await findBrowserExecutable(explicit);
  if (executable == null) {
    stderr.writeln('No Chromium/Chrome executable found.');
    stderr.writeln('Set ANTIGRAVITY_BROWSER or pass a path.');
    exit(2);
  }
  stdout.writeln('executable: $executable');

  var failed = false;
  var code = 0;
  // BrowserUrlPolicy rejects `data:`, so serve the probe page over loopback.
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) {
    if (request.uri.path == '/download') {
      request.response
        ..headers.contentType = ContentType.text
        ..headers.set(
          'content-disposition',
          'attachment; filename="report.txt"',
        )
        ..write('DOWNLOADED')
        ..close();
      return;
    }
    request.response
      ..headers.contentType = ContentType.html
      ..write(
        '<!doctype html><title>probe</title>'
            '<h1 id=t>probe ok</h1>'
            '<a id=d href="/download">download</a>'
            '<input id=f type=file>',
      )
      ..close();
  });
  final base = 'http://127.0.0.1:${server.port}';
  final probeUrl = '$base/?tab=1';

  BrowserSession? session;
  Directory? staging;
  Directory? target;
  Directory? tempFiles;
  try {
    session = await BrowserSession.launch(
      BrowserConfig(executable: executable, headless: true),
    );
    stdout.writeln('attached: ${session.targetId}');
    await session.navigate(probeUrl);
    final text = await session.evaluate(
      'document.getElementById("t").textContent',
    );
    final shot = await session.screenshotBytes();
    stdout.writeln('page text: $text');
    stdout.writeln('screenshot bytes: ${shot.length}');
    if (text.trim() != 'probe ok' || shot.isEmpty) {
      stderr.writeln('FAIL: the page did not render as expected.');
      failed = true;
      code = 1;
    } else {
      stdout.writeln('PASS: a real Chromium rendered, evaluated and painted.');
    }

    if (features && !failed) {
      // Tab switching.
      final firstId = session.targetId!;
      final second = await session.newTab('$base/?tab=2');
      final tabs = await session.tabs();
      if (tabs.length < 2) {
        throw const BrowserException('New tab was not listed.');
      }
      await session.selectTab(firstId);
      final firstSearch = await session.evaluate('location.search');
      await session.selectTab(second.id);
      final secondSearch = await session.evaluate('location.search');
      if (firstSearch != '?tab=1' || secondSearch != '?tab=2') {
        throw BrowserException(
          'Tab switching failed: first=$firstSearch second=$secondSearch',
        );
      }
      stdout.writeln('PASS: tabs can be created, listed and switched.');

      // Upload through DOM.setFileInputFiles.
      tempFiles = await Directory.systemTemp.createTemp('agy-probe-files-');
      final upload = File('${tempFiles.path}/upload.txt')
        ..writeAsStringSync('UPLOADED');
      await session.uploadFiles('#f', [upload.path]);
      final uploaded = await session.evaluate(
        'document.getElementById("f").files[0]?.name || ""',
      );
      if (uploaded != 'upload.txt') {
        throw BrowserException(
            'Upload failed: file input reports "$uploaded".');
      }
      stdout.writeln('PASS: a local file was attached to the page input.');

      // Download approval path: stage, approve, then move to the target dir.
      staging = await Directory.systemTemp.createTemp('agy-probe-stage-');
      target = await Directory.systemTemp.createTemp('agy-probe-target-');
      session
        ..stagingDownloadDir = staging.path
        ..approvedDownloadDir = target.path
        ..approveDownload = (_) async => true;
      await session.setDownloadDir(staging.path);
      await session.click('#d');
      final saved = File('${target.path}/report.txt');
      final deadline = DateTime.now().add(const Duration(seconds: 8));
      while (!saved.existsSync() && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      if (!saved.existsSync() ||
          saved.readAsStringSync() != 'DOWNLOADED') {
        throw const BrowserException(
          'Approved download did not reach the target directory.',
        );
      }
      stdout.writeln('PASS: an approved download reached the target folder.');
      await session.close();
      session = null;
    }

    if (features && !failed) {
      // Headful launch (desktop session required).
      session = await BrowserSession.launch(
        BrowserConfig(executable: executable, headless: false),
      );
      await session.navigate('$base/?headful=1');
      final check = await session.evaluate('location.search');
      if (check != '?headful=1') {
        throw BrowserException('Headful page did not load: "$check".');
      }
      stdout.writeln('PASS: headful Chromium launched and loaded a page.');
    }
  } on BrowserException catch (error) {
    stderr.writeln('FAIL: ${error.message}');
    failed = true;
    code = 1;
  } catch (error) {
    stderr.writeln('FAIL: $error');
    failed = true;
    code = 1;
  } finally {
    await session?.close().catchError((_) {});
    await server.close(force: true);
    for (final dir in [staging, target, tempFiles]) {
      if (dir == null) continue;
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }
  if (failed) exit(code);
}

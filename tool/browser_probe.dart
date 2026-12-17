// Host diagnostic for the browser runtime.
//
// The browser panel and the browser_* tools drive a real Chromium over the
// DevTools protocol. Whether that works is a property of the host (binary
// present, kernel permits it, sandbox flags), so it is checked by launching a
// browser rather than assumed. Exits 0 only when a page actually rendered.
//
// Usage: dart run tool/browser_probe.dart [executable]
import 'dart:io';

import 'package:antigravity_flutter/core/services/browser.dart';

Future<void> main(List<String> args) async {
  final explicit = args.isNotEmpty ? args.first : '';
  final executable = await findBrowserExecutable(explicit);
  if (executable == null) {
    stderr.writeln('No Chromium/Chrome executable found.');
    stderr.writeln('Set ANTIGRAVITY_BROWSER or pass a path.');
    exit(2);
  }
  stdout.writeln('executable: $executable');

  BrowserSession? session;
  try {
    session = await BrowserSession.launch(
      BrowserConfig(executable: executable, headless: true),
    );
    stdout.writeln('attached: ${session.targetId}');
    await session.navigate('data:text/html,<h1 id=t>probe ok</h1>');
    final text = await session.evaluate(
      'document.getElementById("t").textContent',
    );
    final shot = await session.screenshotBytes();
    stdout.writeln('page text: $text');
    stdout.writeln('screenshot bytes: ${shot.length}');
    if (text.trim() != 'probe ok' || shot.isEmpty) {
      stderr.writeln('FAIL: the page did not render as expected.');
      exit(1);
    }
    stdout.writeln('PASS: a real Chromium rendered, evaluated and painted.');
  } on BrowserException catch (error) {
    stderr.writeln('FAIL: ${error.message}');
    exit(1);
  } catch (error) {
    stderr.writeln('FAIL: $error');
    exit(1);
  } finally {
    await session?.close();
  }
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// UX-10 documents the single-window decision. This guard keeps the decision in
/// the repository and keeps the app's entry point single-window: one runApp,
/// one MaterialApp, one hub shell. It is not a behavior test for multi-window
/// (the feature does not exist); it fails if the documented decision is deleted
/// or the entry point quietly grows a second window.
void main() {
  test('the single-window decision is documented', () {
    final doc = File('docs/single-window.md');
    expect(doc.existsSync(), isTrue,
        reason: 'docs/single-window.md is the UX-10 deliverable');
    final text = doc.readAsStringSync().toLowerCase();
    expect(text, contains('single-window decision'));
    expect(text, contains('not implemented'));
    expect(text, contains('what multi-window would require'));
    expect(text, contains('one instance'));
  });

  test('the entry point runs one window', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect('runApp('.allMatches(main).length, 1,
        reason: 'a second runApp would be a second window/engine');
    expect('MaterialApp('.allMatches(main).length, 1);
    expect('HubShell('.allMatches(main).length, 1);
  });

  test('the release scope states the limitation', () {
    final readiness = File('RELEASE_READINESS.md').readAsStringSync();
    expect(readiness, contains('Single window'),
        reason: 'RELEASE_READINESS.md is the source of truth for limitations');
    expect(readiness, contains('docs/single-window.md'));
  });
}

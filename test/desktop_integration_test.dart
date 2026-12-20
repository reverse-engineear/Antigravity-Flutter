import 'dart:io';

import 'package:antigravity_flutter/core/services/launch.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('launch args accept http/https URLs, files and workspaces', () {
    final url = parseLaunchArgs(['https://example.com/docs?q=1']);
    expect(url.url, 'https://example.com/docs?q=1');
    expect(url.isEmpty, isFalse);
    final http = parseLaunchArgs(['http://localhost:8080/a']);
    expect(http.url, 'http://localhost:8080/a');

    final file = parseLaunchArgs(['/work/lib/a.dart:12:3']);
    expect(file.url, isNull);
    expect(file.file, '/work/lib/a.dart');
    expect(file.line, 12);
    expect(file.column, 3);

    final mixed = parseLaunchArgs(['-w', '/work', 'https://example.com/x']);
    expect(mixed.workspace, '/work');
    expect(mixed.url, 'https://example.com/x');
    expect(const LaunchRequest().isEmpty, isTrue);
  });

  test('a URL launch fails gracefully when the browser is disabled', () async {
    final dir = Directory.systemTemp.createTempSync('agy-launch-url-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    state.settings
      ..workspacePath = dir.path
      ..browserEnabled = false
      ..resumeInterruptedRuns = false;
    state.applyLaunchRequest(
      const LaunchRequest(url: 'https://example.com/page'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(state.launchUrlStatus, contains('Could not open'));
    expect(state.launchUrlStatus, contains('https://example.com/page'));
  });

  test('the Linux desktop entry advertises URL and file handling', () {
    final desktop = File('packaging/antigravity.desktop').readAsStringSync();
    expect(desktop, contains('Exec=antigravity %U'));
    expect(desktop, contains('x-scheme-handler/http'));
    expect(desktop, contains('x-scheme-handler/https'));
    expect(desktop, contains('inode/directory'));
    expect(desktop, contains('StartupWMClass=antigravity_flutter'));
  });

  test('Windows and macOS runners expose taskbar, file and URL metadata', () {
    final mainCpp = File('windows/runner/main.cpp').readAsStringSync();
    expect(mainCpp, contains('SetCurrentProcessExplicitAppUserModelID'));
    expect(mainCpp, contains('com.example.antigravity_flutter'));
    expect(mainCpp, contains('L"Antigravity"'));
    final rc = File('windows/runner/Runner.rc').readAsStringSync();
    expect(rc, contains('Antigravity'));
    final manifest =
    File('windows/runner/runner.exe.manifest').readAsStringSync();
    expect(manifest, contains('longPathAware'));
    final register =
    File('packaging/windows_register.ps1').readAsStringSync();
    expect(register, contains('OpenWithProgids'));
    expect(register, contains('Directory\\shell\\Antigravity'));
    expect(register, contains('AppUserModelId'));
    final plist = File('macos/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('CFBundleDocumentTypes'));
    expect(plist, contains('public.folder'));
    expect(plist, contains('CFBundleURLTypes'));
  });
}

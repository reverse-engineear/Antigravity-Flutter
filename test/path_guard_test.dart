import 'dart:io';

import 'package:antigravity_flutter/core/services/path_guard.dart';
import 'package:antigravity_flutter/core/services/workspace.dart';
import 'package:antigravity_flutter/core/services/workspace_fs.dart';
import 'package:flutter_test/flutter_test.dart';

/// Symlink creation needs Developer Mode or an elevated token on Windows;
/// skip the link-shaped cases only when the host refuses to make one.
final String? _symlinkSkip = () {
  final probe = Directory.systemTemp.createTempSync('agy-symlink-probe-');
  try {
    Link('${probe.path}/link').createSync(probe.path);
    return null;
  } catch (_) {
    return 'Creating symlinks is not permitted on this host.';
  } finally {
    try {
      probe.deleteSync(recursive: true);
    } catch (_) {}
  }
}();

void main() {
  late Directory root;
  late Directory outside;

  setUp(() {
    root = Directory.systemTemp.createTempSync('agy-guard-');
    outside = Directory.systemTemp.createTempSync('agy-guard-out-');
    File('${outside.path}/secret.txt').writeAsStringSync('private');
  });

  tearDown(() {
    forceNoFollowWalk = false;
    for (final dir in [root, outside]) {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  test('Linux guard reports openat2 and can force the O_NOFOLLOW walk', () {
    if (!Platform.isLinux) return;
    forceNoFollowWalk = false;
    expect(
      pathGuardBackend,
      anyOf('openat2(RESOLVE_BENEATH)', 'openat(O_NOFOLLOW walk)'),
    );
    forceNoFollowWalk = true;
    expect(pathGuardBackend, 'openat(O_NOFOLLOW walk)');
    forceNoFollowWalk = false;
  });

  test(
    'nested write/read round-trips and binary/large/missing checks hold',
    () async {
      expect(await writeWorkspaceText(root.path, 'a/b/c.txt', 'hello'), isNull);
      expect((await readWorkspaceText(root.path, 'a/b/c.txt')).text, 'hello');
      expect(
        (await readWorkspaceText(root.path, 'missing.txt')).error,
        'File not found.',
      );
      await File('${root.path}/blob.bin').writeAsBytes([0, 1, 2]);
      expect(
        (await readWorkspaceText(root.path, 'blob.bin')).error,
        'Binary file.',
      );
      await File('${root.path}/big.txt').writeAsString('x' * 50);
      expect(
        (await readWorkspaceText(root.path, 'big.txt', maxBytes: 10)).error,
        contains('too large'),
      );
      expect(
        await writeWorkspaceText(root.path, '../escape.txt', 'x'),
        isNotNull,
      );
      expect(
        await writeWorkspaceText(root.path, '/tmp/escape.txt', 'x'),
        isNotNull,
      );
      expect(File('${outside.path}/escape.txt').existsSync(), isFalse);
    },
  );

  test(
    'symlinked parent and final file escapes are refused in both backends',
    () async {
      for (final fallback in [false, true]) {
        forceNoFollowWalk = fallback;
        Link('${root.path}/linkdir').createSync(outside.path);
        Link('${root.path}/linkfile').createSync('${outside.path}/secret.txt');
        try {
          final readParent = await readWorkspaceText(
            root.path,
            'linkdir/secret.txt',
          );
          expect(readParent.text, isNull);
          expect(readParent.error, contains('outside the workspace'));
          final writeParent = await writeWorkspaceText(
            root.path,
            'linkdir/pwned.txt',
            'x',
          );
          expect(writeParent, contains('outside the workspace'));
          expect(File('${outside.path}/pwned.txt').existsSync(), isFalse);

          final readFinal = await readWorkspaceText(root.path, 'linkfile');
          expect(readFinal.text, isNull);
          expect(readFinal.error, contains('outside the workspace'));
          final writeFinal = await writeWorkspaceText(
            root.path,
            'linkfile',
            'overwrite',
          );
          expect(writeFinal, contains('outside the workspace'));
          expect(
            File('${outside.path}/secret.txt').readAsStringSync(),
            'private',
          );
        } finally {
          Link('${root.path}/linkdir').deleteSync();
          Link('${root.path}/linkfile').deleteSync();
        }
      }
    },
    skip: _symlinkSkip,
  );

  test(
    'LocalWorkspaceFs only reads and writes inside the root after a swap',
    () async {
      final fs = LocalWorkspaceFs(root.path);
      await fs.write('real/file.txt', 'v1');
      expect((await fs.read('real/file.txt')).text, 'v1');
      Directory('${root.path}/real').deleteSync(recursive: true);
      Link('${root.path}/real').createSync(outside.path);
      expect((await fs.read('real/secret.txt')).text, isNull);
      final error = await fs.write('real/secret.txt', 'mutated');
      expect(error, contains('outside the workspace'));
      expect(File('${outside.path}/secret.txt').readAsStringSync(), 'private');
    },
    skip: _symlinkSkip,
  );
}

import 'dart:io';

import 'package:archive/archive.dart';

/// Result of handing a verified bundle to its own installer.
class UpdateInstallResult {
  final bool ok;
  final String detail;
  final String prefix;
  const UpdateInstallResult({
    required this.ok,
    required this.detail,
    required this.prefix,
  });
}

/// Installs a downloaded, verified release tarball by extracting it and running
/// the `install.sh` that ships inside it.
///
/// The installer owns the versioned layout (`versions/<version>` + a `current`
/// symlink + a launcher wrapper that rolls back a version that fails to start).
/// This class only unpacks and invokes it; it never copies program files itself,
/// so a manual install and an in-app update take the same path.
class UpdateInstaller {
  /// Where the running executable lives, mapped back to the install prefix.
  ///
  /// Layouts recognised:
  /// - `PREFIX/versions/<version>/antigravity_flutter` (current versioned layout)
  /// - `PREFIX/antigravity_flutter` with `PREFIX/VERSION` and `PREFIX/bin`
  ///   (pre-versioned layout)
  ///
  /// Returns null for a development build (for example
  /// `build/linux/x64/release/bundle`), where no prefix exists. The caller must
  /// then tell the user to install the bundle themselves instead of guessing.
  static String? inferPrefix(String executable) {
    final dir = File(executable).parent;
    final parent = dir.parent;
    if (_basename(parent.path) == 'versions') {
      return parent.parent.path;
    }
    if (File('${dir.path}/VERSION').existsSync() &&
        Directory('${dir.path}/bin').existsSync()) {
      return dir.path;
    }
    return null;
  }

  static String _basename(String path) {
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    return parts.isEmpty ? '' : parts.last;
  }

  /// Extracts [tarball] into a temporary directory, finds the bundle root and
  /// runs its `install.sh --prefix [prefix]`.
  ///
  /// Extraction paths are validated: an entry with an absolute name or a `..`
  /// segment aborts the install instead of writing outside the staging folder.
  /// Symlinks are recreated as links, and executable bits are restored so the
  /// bundle's own check (`[ -x antigravity_flutter ]`) passes.
  Future<UpdateInstallResult> install({
    required String tarball,
    required String prefix,
    Duration timeout = const Duration(minutes: 5),
    void Function(String line)? onLine,
  }) async {
    if (!File(tarball).existsSync()) {
      return UpdateInstallResult(
        ok: false,
        detail: 'The downloaded file is gone.',
        prefix: prefix,
      );
    }
    if (!prefix.startsWith('/')) {
      return UpdateInstallResult(
        ok: false,
        detail: 'The install prefix is not absolute.',
        prefix: prefix,
      );
    }
    Directory staging = await Directory.systemTemp.createTemp(
      'antigravity-update-',
    );
    try {
      final files = TarDecoder().decodeBytes(
        GZipDecoder().decodeBytes(await File(tarball).readAsBytes()),
      );
      final executables = <String>[];
      for (final entry in files) {
        final name = entry.name.replaceAll('\\', '/');
        final segments = name.split('/');
        if (name.startsWith('/') ||
            segments.contains('..') ||
            name.trim().isEmpty) {
          return UpdateInstallResult(
            ok: false,
            detail: 'The update contains an unsafe path: $name',
            prefix: prefix,
          );
        }
        final target = '${staging.path}/$name';
        if (!entry.isFile && !entry.isSymbolicLink) {
          await Directory(target).create(recursive: true);
          continue;
        }
        await Directory(File(target).parent.path).create(recursive: true);
        if (entry.isSymbolicLink) {
          try {
            await Link(target).create(entry.nameOfLinkedFile);
          } catch (error) {
            return UpdateInstallResult(
              ok: false,
              detail: 'Could not create a link for $name: $error',
              prefix: prefix,
            );
          }
          continue;
        }
        await File(target).writeAsBytes(entry.content, flush: true);
        if (entry.unixPermissions & 0x49 != 0) {
          executables.add(target);
        }
      }
      if (!Platform.isWindows && executables.isNotEmpty) {
        // `chmod` is not in dart:io; one call restores every executable bit.
        final chmod = await Process.run('chmod', ['+x', ...executables]);
        if (chmod.exitCode != 0) {
          onLine?.call('chmod failed: ${chmod.stderr}');
        }
      }

      final root = await _findBundleRoot(staging);
      if (root == null) {
        return UpdateInstallResult(
          ok: false,
          detail: 'The update does not contain install.sh next to the binary.',
          prefix: prefix,
        );
      }
      final script = File('$root/install.sh');
      if (!Platform.isWindows && !script.existsSync()) {
        return UpdateInstallResult(
          ok: false,
          detail: 'The update is missing install.sh.',
          prefix: prefix,
        );
      }
      final result = await Process.run('bash', [
        script.path,
        '--prefix',
        prefix,
      ], workingDirectory: root).timeout(timeout);
      final output = '${result.stdout}${result.stderr}'.trim();
      for (final line in output.split('\n')) {
        if (line.trim().isNotEmpty) onLine?.call(line);
      }
      if (result.exitCode != 0) {
        return UpdateInstallResult(
          ok: false,
          detail: output.isEmpty
              ? 'install.sh exited ${result.exitCode}.'
              : 'install.sh exited ${result.exitCode}: $output',
          prefix: prefix,
        );
      }
      return UpdateInstallResult(
        ok: true,
        detail: output.isEmpty ? 'Installed to $prefix.' : output,
        prefix: prefix,
      );
    } catch (error) {
      return UpdateInstallResult(ok: false, detail: '$error', prefix: prefix);
    } finally {
      try {
        await staging.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// The bundle root is the directory holding `install.sh` and the binary.
  Future<String?> _findBundleRoot(Directory staging) async {
    final candidates = <Directory>[staging];
    await for (final entity in staging.list(followLinks: false)) {
      if (entity is Directory) candidates.add(entity);
    }
    for (final dir in candidates) {
      if (File('${dir.path}/install.sh').existsSync() &&
          File('${dir.path}/antigravity_flutter').existsSync()) {
        return dir.path;
      }
    }
    return null;
  }
}

import 'dart:io';

import 'package:file_selector/file_selector.dart';

/// Signature for a native path dialog. Tests can inject a fake through
/// [NativeDialog.pickFileOverride] / [NativeDialog.pickFolderOverride].
typedef NativePathPicker =
    Future<String?> Function({
      required String title,
      String? initialDirectory,
      String? confirmLabel,
    });

/// Native file and folder pickers backed by Flutter's `file_selector` plugin,
/// which uses the Windows shell dialogs (no console window involved).
class NativeDialog {
  NativeDialog._();

  static NativePathPicker? pickFileOverride;
  static NativePathPicker? pickFolderOverride;

  static bool get _desktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  static bool get supportsFilePicker => pickFileOverride != null || _desktop;

  static bool get supportsFolderPicker =>
      pickFolderOverride != null || _desktop;

  static Future<String?> pickFile({
    String title = 'Open',
    String? initialDirectory,
    String? confirmLabel,
  }) async {
    final override = pickFileOverride;
    if (override != null) {
      return override(
        title: title,
        initialDirectory: initialDirectory,
        confirmLabel: confirmLabel,
      );
    }
    if (!_desktop) return null;
    try {
      final file = await openFile(
        initialDirectory: _cleanDirectory(initialDirectory),
        confirmButtonText: confirmLabel,
      );
      return file?.path;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> pickFolder({
    String title = 'Open workspace',
    String? initialDirectory,
    String? confirmLabel = 'Select Folder',
  }) async {
    final override = pickFolderOverride;
    if (override != null) {
      return override(
        title: title,
        initialDirectory: initialDirectory,
        confirmLabel: confirmLabel,
      );
    }
    if (!_desktop) return null;
    try {
      return await getDirectoryPath(
        initialDirectory: _cleanDirectory(initialDirectory),
        confirmButtonText: confirmLabel,
      );
    } catch (_) {
      return null;
    }
  }

  static String? _cleanDirectory(String? path) {
    final trimmed = path?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    return Directory(trimmed).existsSync() ? trimmed : null;
  }
}

import 'dart:io';

import '../models/models.dart';
import './tools.dart';
import './workspace_fs.dart';

/// Result of rolling a conversation back to a checkpoint.
class CheckpointRestoreResult {
  final int restored;
  final int deleted;
  final List<String> skipped;

  CheckpointRestoreResult({
    required this.restored,
    required this.deleted,
    required this.skipped,
  });

  String get summary {
    final parts = <String>[];
    if (restored > 0) parts.add('$restored restored');
    if (deleted > 0) parts.add('$deleted removed');
    if (skipped.isNotEmpty) parts.add('${skipped.length} skipped');
    return parts.isEmpty ? 'No file changes' : parts.join(', ');
  }
}

/// Captures and restores workspace state for conversation checkpoints.
///
/// Antigravity's checkpoints are shadow-copy based. This implementation uses
/// the same idea with bounded snapshots: files a tool is about to touch are
/// captured exactly, and shell commands (whose side effects are unknowable)
/// get a size- and count-limited workspace snapshot.
class CheckpointService {
  static const int maxFileBytes = 512 * 1024;
  static const int maxWorkspaceFiles = 250;
  static const int maxWorkspaceBytes = 2 * 1024 * 1024;

  static const Set<String> _skippedDirectories = {
    '.git',
    '.hg',
    '.svn',
    'node_modules',
    '.dart_tool',
    '.idea',
    '.vscode',
    'build',
    'dist',
    'target',
    '.gradle',
    'Pods',
    'venv',
    '.venv',
    '__pycache__',
  };

  static const Set<String> _skippedExtensions = {
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.ico',
    '.pdf',
    '.zip',
    '.gz',
    '.tar',
    '.7z',
    '.exe',
    '.dll',
    '.so',
    '.dylib',
    '.a',
    '.o',
    '.class',
    '.jar',
    '.mp4',
    '.mp3',
    '.wav',
    '.woff',
    '.woff2',
    '.ttf',
    '.otf',
  };

  static Future<CheckpointFile> captureFile(String path) async {
    final file = File(path);
    final normalized = file.absolute.path;
    try {
      if (!await file.exists()) {
        return CheckpointFile(path: normalized, existed: false);
      }
      final stat = await file.stat();
      if (stat.size > maxFileBytes) {
        return CheckpointFile(
          path: normalized,
          existed: true,
          complete: false,
        );
      }
      final content = await file.readAsString();
      return CheckpointFile(path: normalized, existed: true, content: content);
    } catch (_) {
      return CheckpointFile(path: normalized, existed: true, complete: false);
    }
  }

  static Future<Checkpoint> capture({
    required String label,
    required int messageIndex,
    required List<CheckpointFile> files,
    bool workspaceSnapshot = false,
    String? id,
  }) async {
    return Checkpoint(
      id: id ?? uniqueId(),
      label: label,
      messageIndex: messageIndex,
      createdAt: DateTime.now(),
      files: files,
      workspaceSnapshot: workspaceSnapshot,
    );
  }

  /// Captures pre-images from the journal and (optionally) the workspace.
  static Future<Checkpoint> build({
    required String label,
    required int messageIndex,
    required ChangeJournal journal,
    required String workspace,
    required bool includeWorkspaceSnapshot,
    List<CheckpointFile> extraFiles = const [],
    String? id,
  }) async {
    final files = <CheckpointFile>[...extraFiles];
    final seen = files.map((f) => f.path).toSet();
    for (final record in journal.records.values) {
      if (!seen.add(record.path)) continue;
      files.add(
        CheckpointFile(
          path: record.path,
          existed: record.existed,
          content: record.content ?? '',
          complete: record.complete,
        ),
      );
    }
    if (includeWorkspaceSnapshot) {
      final snapshot = await snapshotWorkspace(workspace);
      for (final file in snapshot) {
        if (seen.add(file.path)) files.add(file);
      }
    }
    files.sort((a, b) => a.path.compareTo(b.path));
    return Checkpoint(
      id: id ?? uniqueId(),
      label: label,
      messageIndex: messageIndex,
      createdAt: DateTime.now(),
      files: files,
      workspaceSnapshot: includeWorkspaceSnapshot,
    );
  }

  static Future<List<CheckpointFile>> snapshotWorkspace(
      String workspace) async {
    final root =
        Directory(workspace.isEmpty ? Directory.current.path : workspace);
    if (!await root.exists()) return [];
    final files = <CheckpointFile>[];
    var bytes = 0;
    try {
      await for (final entity
          in root.list(recursive: true, followLinks: false)) {
        if (files.length >= maxWorkspaceFiles || bytes >= maxWorkspaceBytes) {
          break;
        }
        if (entity is! File) continue;
        final path = entity.path;
        final segments = path.split(RegExp(r'[/\\]'));
        if (segments.any(_skippedDirectories.contains)) continue;
        final lower = path.toLowerCase();
        final extension =
            lower.contains('.') ? lower.substring(lower.lastIndexOf('.')) : '';
        if (_skippedExtensions.contains(extension)) continue;
        try {
          final stat = await entity.stat();
          if (stat.size > maxFileBytes) continue;
          if (bytes + stat.size > maxWorkspaceBytes) continue;
          final content = await entity.readAsString();
          files.add(
            CheckpointFile(
              path: File(path).absolute.path,
              existed: true,
              content: content,
            ),
          );
          bytes += content.length;
        } catch (_) {
          // Binary or unreadable; leave it out of the snapshot.
        }
      }
    } catch (_) {}
    return files;
  }

  /// Snapshot for a remote checkout: bounded by count and bytes, read through
  /// the workspace backend.
  static Future<List<CheckpointFile>> snapshotWorkspaceFs(WorkspaceFs fs) async {
    final files = <CheckpointFile>[];
    var bytes = 0;
    final paths = await fs.files(limit: maxWorkspaceFiles);
    for (final path in paths) {
      if (files.length >= maxWorkspaceFiles || bytes >= maxWorkspaceBytes) break;
      final segments = path.split('/');
      if (segments.any(_skippedDirectories.contains)) continue;
      final lower = path.toLowerCase();
      final extension =
          lower.contains('.') ? lower.substring(lower.lastIndexOf('.')) : '';
      if (_skippedExtensions.contains(extension)) continue;
      final read = await fs.read(path, maxBytes: maxFileBytes);
      final content = read.text;
      if (content == null) continue;
      if (bytes + content.length > maxWorkspaceBytes) continue;
      files.add(
        CheckpointFile(path: path, existed: true, content: content),
      );
      bytes += content.length;
    }
    return files;
  }

  static Future<CheckpointRestoreResult> restore(
    Checkpoint checkpoint, {
    WorkspaceFs? remoteFs,
  }) async {
    var restored = 0;
    var deleted = 0;
    final skipped = <String>[];
    for (final entry in checkpoint.files.reversed) {
      if (remoteFs != null) {
        try {
          if (!entry.existed) {
            if (await remoteFs.exists(entry.path)) {
              await remoteFs.delete(entry.path);
              deleted++;
            }
            continue;
          }
          if (!entry.complete) {
            skipped.add(entry.path);
            continue;
          }
          final current = (await remoteFs.read(entry.path)).text;
          if (current == entry.content) continue;
          final error = await remoteFs.write(entry.path, entry.content);
          if (error != null) {
            skipped.add(entry.path);
          } else {
            restored++;
          }
        } catch (_) {
          skipped.add(entry.path);
        }
        continue;
      }
      final file = File(entry.path);
      try {
        if (!entry.existed) {
          if (await file.exists()) {
            await file.delete();
            deleted++;
          }
          continue;
        }
        if (!entry.complete) {
          skipped.add(entry.path);
          continue;
        }
        final current = await file.exists() ? await file.readAsString() : null;
        if (current == entry.content) continue;
        await file.parent.create(recursive: true);
        await file.writeAsString(entry.content);
        restored++;
      } catch (_) {
        skipped.add(entry.path);
      }
    }
    return CheckpointRestoreResult(
      restored: restored,
      deleted: deleted,
      skipped: skipped,
    );
  }

  /// Rewinds a conversation to the checkpoint: restores files, truncates the
  /// message list at the checkpoint boundary, and drops newer checkpoints.
  static Future<CheckpointRestoreResult> rewind(
    Conversation conversation,
    Checkpoint checkpoint, {
    WorkspaceFs? remoteFs,
  }) async {
    final result = await restore(checkpoint, remoteFs: remoteFs);
    final index =
        checkpoint.messageIndex.clamp(0, conversation.messages.length);
    if (index < conversation.messages.length) {
      conversation.messages.removeRange(index, conversation.messages.length);
    }
    final position = conversation.checkpoints.indexOf(checkpoint);
    if (position >= 0) {
      conversation.checkpoints.removeRange(
        position,
        conversation.checkpoints.length,
      );
    } else {
      conversation.checkpoints.removeWhere(
        (c) => c.createdAt.isAfter(checkpoint.createdAt),
      );
    }
    conversation.updatedAt = DateTime.now();
    return result;
  }

  /// Keeps checkpoint persistence bounded: recent points are more useful than
  /// ancient ones, and snapshots can be large.
  static void prune(
    Conversation conversation, {
    int maxCheckpoints = 30,
    int maxBytes = 4 * 1024 * 1024,
  }) {
    final checkpoints = conversation.checkpoints;
    var total = checkpoints.fold<int>(0, (sum, c) => sum + c.byteSize);
    while (checkpoints.length > maxCheckpoints ||
        (total > maxBytes && checkpoints.length > 1)) {
      final removed = checkpoints.removeAt(0);
      total -= removed.byteSize;
    }
  }
}

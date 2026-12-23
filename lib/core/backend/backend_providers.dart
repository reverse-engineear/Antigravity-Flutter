import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'backend_models.dart';
import 'rust_backend_client.dart';

/// Resolves the bundled Rust backend once; can be overridden in tests.
final rustBackendExecutableProvider = Provider<String?>(
  (ref) => RustBackendClient.discoverExecutable(),
);

/// The process client is infrastructure, not UI state. Widgets and controllers
/// read the [AgentBackend] abstraction so a fake can replace it in tests.
final agentBackendProvider = Provider<AgentBackend>((ref) {
  final executable = ref.watch(rustBackendExecutableProvider);
  final client = RustBackendClient(executablePath: executable);
  ref.onDispose(() {
    unawaited(client.close());
  });
  return client;
});

/// Connection status shown by diagnostics/settings; kept immutable with
/// Freezed so transitions are explicit and easy to assert in tests.
class BackendStatusController extends Notifier<BackendStatus> {
  @override
  BackendStatus build() {
    return BackendStatus(
      phase: BackendPhase.stopped,
      executable: ref.watch(rustBackendExecutableProvider),
    );
  }

  Future<void> probe() async {
    final executable = ref.read(rustBackendExecutableProvider);
    state = BackendStatus(
      phase: BackendPhase.probing,
      executable: executable,
      info: state.info,
    );
    try {
      final info = await ref.read(agentBackendProvider).info();
      state = BackendStatus(
        phase: BackendPhase.ready,
        executable: executable,
        info: info,
      );
    } catch (error) {
      state = BackendStatus(
        phase: BackendPhase.failed,
        executable: executable,
        error: '$error',
      );
    }
  }

  void reset() {
    state = BackendStatus(
      phase: BackendPhase.stopped,
      executable: ref.watch(rustBackendExecutableProvider),
    );
  }
}

final backendStatusProvider =
    NotifierProvider<BackendStatusController, BackendStatus>(
      BackendStatusController.new,
    );

/// Workspace search controller backed by the Rust search implementation. The
/// controller owns async lifecycle and error state; the widget only renders
/// [WorkspaceSearchState].
class WorkspaceSearchController extends Notifier<WorkspaceSearchState> {
  int _generation = 0;

  @override
  WorkspaceSearchState build() => const WorkspaceSearchState();

  Future<void> search({
    required String root,
    required String query,
    bool regex = false,
    bool caseSensitive = false,
    List<String>? include,
    int? maxResults,
    String path = '',
  }) async {
    final trimmed = query.trim();
    final generation = ++_generation;
    if (trimmed.isEmpty) {
      state = const WorkspaceSearchState();
      return;
    }
    state = state.copyWith(query: trimmed, loading: true, error: null);
    try {
      final result = await ref
          .read(agentBackendProvider)
          .search(
            root: root,
            query: trimmed,
            regex: regex,
            caseSensitive: caseSensitive,
            include: include,
            maxResults: maxResults,
            path: path,
          );
      if (generation != _generation) return;
      state = WorkspaceSearchState(
        query: trimmed,
        matches: result.matches,
        truncated: result.truncated,
        searched: true,
      );
    } catch (error) {
      if (generation != _generation) return;
      state = WorkspaceSearchState(
        query: trimmed,
        searched: true,
        error: '$error',
      );
    }
  }

  void clear() {
    _generation++;
    state = const WorkspaceSearchState();
  }
}

final workspaceSearchProvider =
    NotifierProvider<WorkspaceSearchController, WorkspaceSearchState>(
      WorkspaceSearchController.new,
    );

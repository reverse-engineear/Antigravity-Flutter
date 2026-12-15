import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../services/launch.dart';
import '../services/storage.dart';
import '../services/subagent.dart';
import 'app_state.dart';

/// Long-lived infrastructure. Riverpod owns creation, disposal and substitution
/// so tests can override the stores without rebuilding the widget tree.
final storageProvider = Provider<Storage>((ref) => Storage());

final settingsStoreProvider = Provider<SettingsStore>(
  (ref) => SettingsStore(ref.watch(storageProvider)),
);

final conversationStoreProvider = Provider<ConversationStore>(
  (ref) => ConversationStore(ref.watch(storageProvider)),
);

/// The single agent engine. It is a [ChangeNotifier] because streaming tokens,
/// tool runs and checkpoints mutate it continuously; Riverpod exposes it as a
/// watched provider and disposes it with the app scope.
/// Set by `main` from the process arguments; overridden in tests.
final launchRequestProvider = Provider<LaunchRequest>(
  (ref) => const LaunchRequest(),
);

final appStateProvider = ChangeNotifierProvider<AppState>((ref) {
  final state = AppState(
    ref.watch(settingsStoreProvider),
    ref.watch(conversationStoreProvider),
    launchRequest: ref.watch(launchRequestProvider),
  );
  // ChangeNotifierProvider already disposes the notifier; registering it here
  // too would dispose the engine twice and trip the notifier's debug check.
  unawaited(state.init());
  return state;
});

/// Derived, read-only selectors used by the shell and the new panels.
final currentConversationProvider = Provider<Conversation?>(
  (ref) => ref.watch(appStateProvider).current,
);

final modelsProvider = Provider<List<ModelInfo>>(
  (ref) => ref.watch(appStateProvider).models,
);

final streamingProvider = Provider<bool>(
  (ref) => ref.watch(appStateProvider).streaming,
);

final estimatedTokensProvider = Provider<int>(
  (ref) => ref.watch(appStateProvider).estimatedTokens,
);

final subagentRunsProvider = Provider<List<SubagentRun>>(
  (ref) => ref.watch(appStateProvider).subagentRuns,
);

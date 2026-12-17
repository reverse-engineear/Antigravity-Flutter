import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/hub/hub_shell.dart';
import 'core/services/launch.dart';
import 'core/state/app_state.dart';
import 'core/state/providers.dart';
import 'core/theme.dart';

void main(List<String> args) {
  final request = parseLaunchArgs(args);
  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln(LaunchRequest.usage);
    // The Linux embedder runs a GTK main loop before Dart `main` returns, so a
    // plain `return` would print usage and then hang with a window open.
    exit(0);
  }
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    ProviderScope(
      overrides: [launchRequestProvider.overrideWithValue(request)],
      child: const AntigravityApp(),
    ),
  );
}

/// The app reads the engine from [appStateProvider]; the provider owns its
/// construction, asynchronous init and disposal.
class AntigravityApp extends ConsumerWidget {
  const AntigravityApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appStateProvider);
    return MaterialApp(
      title: 'Antigravity',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: AppScope(notifier: state, child: HubShell(state: state)),
    );
  }
}

/// Compatibility adapter for deep widgets that already depend on the engine
/// through the tree. New panels should read Riverpod providers directly.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required super.notifier, required super.child});

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope not found in the widget tree');
    return scope!.notifier!;
  }
}

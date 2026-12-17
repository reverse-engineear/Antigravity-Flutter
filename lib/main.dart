import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/hub/hub_shell.dart';
import 'core/models/models.dart';
import 'core/services/crash_reporter.dart';
import 'core/services/launch.dart';
import 'core/services/storage.dart';
import 'core/state/app_state.dart';
import 'core/state/providers.dart';
import 'core/theme.dart';

Future<void> main(List<String> args) async {
  final request = parseLaunchArgs(args);
  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln(LaunchRequest.usage);
    // The Linux embedder runs a GTK main loop before Dart `main` returns, so a
    // plain `return` would print usage and then hang with a window open.
    exit(0);
  }
  WidgetsFlutterBinding.ensureInitialized();

  // One Storage instance is shared with the provider tree so the crash file and
  // the settings live in the same directory. Resolve it before installing the
  // handler; a crash during startup then still has a place to write.
  final storage = Storage();
  await storage.ensureDirectory();
  CrashReporter.install(
    directory: storage.directoryPath ?? '',
    appVersion: kAppVersion,
  );
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    CrashReporter.record(
      details.exception,
      details.stack,
      kind: 'framework:${details.library}',
    );
    previous?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    CrashReporter.record(error, stack, kind: 'uncaught');
    // Let the default handler terminate: a half-initialised UI is not safe to
    // keep serving, and the report is shown on the next start.
    return false;
  };

  runApp(
    ProviderScope(
      overrides: [
        launchRequestProvider.overrideWithValue(request),
        storageProvider.overrideWithValue(storage),
      ],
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

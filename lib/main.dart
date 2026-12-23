import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/models/models.dart';
import 'core/services/crash_reporter.dart';
import 'core/services/launch.dart';
import 'core/services/locale.dart';
import 'core/services/startup.dart';
import 'core/services/storage.dart';
import 'core/services/window_chrome.dart';
import 'core/state/app_state.dart';
import 'core/state/providers.dart';
import 'core/theme.dart';
import 'features/hub/hub_shell.dart';
import 'features/hub/hub_ui.dart';
import 'features/hub/syntax.dart';
import 'l10n/generated/app_localizations.dart';

Future<void> main(List<String> args) async {
  StartupTrace.start();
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
///
/// The palette is process-global (see `AgColors`/`HubColors`) because one
/// desktop window renders one theme; this widget is the only place that
/// selects it. It rebuilds when the setting changes or the desktop flips
/// between light and dark, which rebuilds the tree with the new values.
class AntigravityApp extends ConsumerStatefulWidget {
  const AntigravityApp({super.key});

  @override
  ConsumerState<AntigravityApp> createState() => _AntigravityAppState();
}

class _AntigravityAppState extends ConsumerState<AntigravityApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      StartupTrace.recordFirstFrame();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    AppActivity.set(active);
    try {
      ref.read(appStateProvider).setAppActive(active);
    } catch (_) {
      // The provider may not have been read yet during startup.
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appStateProvider);
    final settings = state.settings;
    final platform =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    final dark = resolveDark(settings.themeMode, platform);
    final strong = settings.uiContrast.toLowerCase() == 'strong';

    AgColors.use(AgPalette.of(dark: dark, strong: strong));
    HubColors.use(HubPalette.of(dark: dark, strong: strong));
    SyntaxColors.use(dark: dark);
    hubFontFamily = settings.uiFont == 'System'
        ? 'Liberation Sans'
        : settings.uiFont;
    final scale = settings.uiFontSize.clamp(11, 20) / 13.0;
    // The main shell always draws the integrated desktop top bar.
    if (!windowOwnsTopBar.value) windowOwnsTopBar.value = true;

    return MaterialApp(
      title: 'Antigravity',
      debugShowCheckedModeBanner: false,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: localeForInterfaceLanguage(settings.interfaceLanguage),
      theme: buildTheme(),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        final media = MediaQuery.maybeOf(context);
        if (media == null) return child;
        return MediaQuery(
          data: applyDisplayPreferences(
            media,
            textScale: scale,
            reduceMotion: settings.reduceMotion,
          ),
          // Frameless window: HubShell draws its own top bar; first-run
          // screens get a slim strip, and every screen gets resize edges.
          child: WindowChromeFrame(child: child),
        );
      },
      // Always open directly into the main shell; onboarding and telemetry
      // consent screens are not shown in this build.
      home: AppScope(
        notifier: state,
        child: HubShell(state: state),
      ),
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

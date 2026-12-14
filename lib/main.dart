import 'package:flutter/material.dart';

import 'services/storage.dart';
import 'state/app_state.dart';
import 'theme.dart';
import 'ui/shell.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AntigravityApp());
}

class AntigravityApp extends StatefulWidget {
  const AntigravityApp({super.key});

  @override
  State<AntigravityApp> createState() => _AntigravityAppState();
}

class _AntigravityAppState extends State<AntigravityApp> {
  late final AppState state;

  @override
  void initState() {
    super.initState();
    final storage = Storage();
    state = AppState(SettingsStore(storage), ConversationStore(storage));
    state.init();
  }

  @override
  void dispose() {
    state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Antigravity',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: AppScope(notifier: state, child: const Shell()),
    );
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required super.notifier, required super.child});

  static AppState of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope not found in the widget tree');
    return scope!.notifier!;
  }
}

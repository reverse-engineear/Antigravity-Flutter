// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Antigravity';

  @override
  String get settings => 'Settings';

  @override
  String get newConversation => 'New conversation';

  @override
  String get search => 'Search';

  @override
  String get composerHint => 'Ask anything, @ to mention, / for actions';

  @override
  String emptyGreeting(String name) {
    return 'Hey $name, what should we build today?';
  }

  @override
  String emptyGreetingReturning(String name) {
    return 'Welcome back, $name. Where should we pick up?';
  }
}

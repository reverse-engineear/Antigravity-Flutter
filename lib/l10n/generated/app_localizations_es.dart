// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get appTitle => 'Antigravity';

  @override
  String get settings => 'Ajustes';

  @override
  String get newConversation => 'Nueva conversación';

  @override
  String get search => 'Buscar';

  @override
  String get composerHint =>
      'Pregunta lo que quieras, @ para mencionar, / para acciones';

  @override
  String emptyGreeting(String name) {
    return 'Hola $name, ¿qué construimos hoy?';
  }

  @override
  String emptyGreetingReturning(String name) {
    return 'Bienvenido de nuevo, $name. ¿Dónde seguimos?';
  }
}

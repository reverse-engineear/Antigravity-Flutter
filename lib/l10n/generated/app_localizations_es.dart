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

  @override
  String get newConversationTitle => 'Nueva conversación';

  @override
  String get hideSidebar => 'Ocultar barra lateral';

  @override
  String get showSidebar => 'Mostrar barra lateral';

  @override
  String get automations => 'Automatizaciones';

  @override
  String get plugins => 'Complementos';

  @override
  String get projects => 'Proyectos';

  @override
  String get conversations => 'Conversaciones';

  @override
  String get noConversations =>
      'Aún no hay conversaciones. Envía un mensaje o usa Nueva conversación para crear una a la que puedas volver.';

  @override
  String get projectActions => 'Acciones del proyecto';

  @override
  String get sortAndFilter => 'Ordenar y filtrar';

  @override
  String get autoPin => 'Fijar automáticamente';

  @override
  String get archivedOnly => 'Solo archivados';

  @override
  String get markAllAsRead => 'Marcar todo como leído';

  @override
  String get newProject => 'Nuevo proyecto';

  @override
  String get conversationActions => 'Acciones de la conversación';

  @override
  String get rename => 'Renombrar';

  @override
  String get duplicate => 'Duplicar';

  @override
  String get delete => 'Eliminar';

  @override
  String get renameConversation => 'Renombrar conversación';

  @override
  String get cancel => 'Cancelar';

  @override
  String get title => 'Título';

  @override
  String get retry => 'Reintentar';

  @override
  String get discard => 'Descartar';

  @override
  String get review => 'Revisar';

  @override
  String get copyReport => 'Copiar informe';

  @override
  String get saveBundle => 'Guardar paquete';

  @override
  String get close => 'Cerrar';

  @override
  String get toggleSidePanel => 'Mostrar u ocultar panel lateral';

  @override
  String get compactWindow => 'Ventana compacta';

  @override
  String get refreshChanges => 'Actualizar cambios';

  @override
  String get reloadFolder => 'Recargar carpeta';

  @override
  String get backToChanges => 'Volver a los cambios';

  @override
  String get working => 'Trabajando';

  @override
  String get goodResponse => 'Buena respuesta';

  @override
  String get badResponse => 'Mala respuesta';

  @override
  String get copy => 'Copiar';

  @override
  String get refreshModels => 'Actualizar modelos';

  @override
  String get addContext => 'Añadir contexto';

  @override
  String get copyCode => 'Copiar código';

  @override
  String get copyArguments => 'Copiar argumentos';

  @override
  String get copyOutput => 'Copiar salida';

  @override
  String get crashReport => 'Informe de error';

  @override
  String get crashReportCopied => 'Informe de error copiado.';

  @override
  String get approve => 'Aprobar';

  @override
  String get deny => 'Denegar';

  @override
  String waitingApproval(String tool) {
    return '$tool está esperando aprobación.';
  }
}

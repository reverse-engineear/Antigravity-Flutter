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
    return 'Me alegra verte, $name. ¿Qué sigue?';
  }

  @override
  String emptyGreetingReturning(String name) {
    return 'Bienvenido de nuevo, $name. ¿Por dónde seguimos?';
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

  @override
  String get onboardingTitle => 'Configurar Antigravity';

  @override
  String get onboardingSubtitle => 'Tres pasos y tu primera tarea.';

  @override
  String get onboardingLater => 'Configurar más tarde';

  @override
  String get back => 'Atrás';

  @override
  String get skipForNow => 'Omitir por ahora';

  @override
  String get startWithTask => 'Empezar con esta tarea';

  @override
  String get continueLabel => 'Continuar';

  @override
  String get chooseWorkspace => 'Elige un espacio de trabajo';

  @override
  String get chooseWorkspaceBody =>
      'Antigravity lee, edita y ejecuta comandos dentro de esta carpeta. Usa un proyecto en el que puedas hacer commits, no toda tu carpeta personal, salvo que ese sea el proyecto.';

  @override
  String get workspacePathHint => 'Ruta a una carpeta';

  @override
  String get workspaceStoredNote =>
      'Se guarda en los ajustes; el agente solo tiene herramientas dentro de esta carpeta salvo que añadas otra raíz.';

  @override
  String get createFolder => 'Crear carpeta';

  @override
  String currentWorkspace(String path) {
    return 'Espacio de trabajo actual: $path';
  }

  @override
  String get connectProvider => 'Conecta un proveedor de modelos';

  @override
  String get connectProviderBody =>
      'La clave se guarda en la bóveda local de secretos y en el archivo de ajustes. Puedes cambiarla en cualquier momento en Ajustes > Modelos. Probar la conexión es opcional; hace una pequeña solicitud.';

  @override
  String get providerGemini => 'Gemini';

  @override
  String get providerOpenAi => 'Compatible con OpenAI';

  @override
  String get providerLocal => 'Modelo local';

  @override
  String get localBaseNote =>
      'Por defecto es un servidor compatible con OpenAI en esta máquina. No se requiere clave API salvo que tu servidor la pida.';

  @override
  String get geminiApiKeyHint => 'Clave API de Gemini';

  @override
  String get apiKeyHint => 'Clave API';

  @override
  String get geminiKeyPrivacy =>
      'La clave solo se envía a generativelanguage.googleapis.com.';

  @override
  String get keyPrivacyBase => 'La clave solo se envía a la URL base anterior.';

  @override
  String get testingLabel => 'Probando…';

  @override
  String get testConnection => 'Probar conexión';

  @override
  String get noKeyYet => 'Aún no hay clave; puedes añadirla después.';

  @override
  String get startSample => 'Empieza con una tarea de ejemplo';

  @override
  String get startSampleBody =>
      'El mensaje se coloca en el redactor como borrador. No se envía nada hasta que pulsas Intro, así que puedes editarlo primero.';

  @override
  String get sampleFirstHint => '¿Qué debería hacer primero el agente?';

  @override
  String get summaryWorkspace => 'Espacio de trabajo';

  @override
  String get summaryWorkspaceNotSet => 'Sin configurar: elige uno en Ajustes';

  @override
  String get summaryProvider => 'Proveedor';

  @override
  String get summaryConnection => 'Conexión';

  @override
  String get summaryTestedOk => 'Conexión probada';

  @override
  String get summaryTestFailed => 'Prueba fallida: corrígela en Ajustes';

  @override
  String get summaryNotTested => 'Sin probar';

  @override
  String get summarySafety => 'Seguridad';

  @override
  String get summarySafetyValue =>
      'Las aprobaciones siguen activas; las herramientas peligrosas preguntan primero.';

  @override
  String providerLabelGemini(String model) {
    return 'Gemini ($model)';
  }

  @override
  String providerLabelOpenAi(String model) {
    return 'Compatible con OpenAI ($model)';
  }

  @override
  String providerLabelLocal(String url) {
    return 'Modelo local ($url)';
  }

  @override
  String get sampleExplainLabel => 'Explica este espacio de trabajo';

  @override
  String get sampleExplainPrompt =>
      'Explica la estructura de este espacio de trabajo, nombra los puntos de entrada principales y sugiere una pequeña mejora.';

  @override
  String get sampleTestsLabel => 'Ejecutar las pruebas';

  @override
  String get sampleTestsPrompt =>
      'Encuentra el comando de pruebas de este proyecto, ejecútalo y resume cualquier fallo con los archivos implicados.';

  @override
  String get sampleReadmeLabel => 'Escribir un README';

  @override
  String get sampleReadmePrompt =>
      'Escribe un README para este proyecto: qué hace, cómo instalarlo y cómo ejecutar las pruebas.';

  @override
  String get sampleBugLabel => 'Encontrar un error pequeño';

  @override
  String get sampleBugPrompt =>
      'Revisa este espacio de trabajo buscando un error pequeño y seguro de corregir. Explícalo antes de cambiar nada.';

  @override
  String get ignoreRulesTitle => 'Reglas de exclusión';

  @override
  String get ignoreRulesHelp =>
      'Un nombre o glob por línea (también vale coma). Un nombre simple omite esa carpeta en cualquier lugar; los globs coinciden con la ruta o el nombre de archivo. Las omisiones integradas (.git, build, node_modules, binarios, archivos grandes) siempre se aplican.';

  @override
  String get saveRules => 'Guardar reglas';

  @override
  String get searchWorkspaceHint => 'Buscar en el espacio de trabajo…';

  @override
  String get matchCase => 'Distinguir mayúsculas';

  @override
  String get useRegex => 'Usar expresión regular';

  @override
  String get showReplace => 'Mostrar reemplazo';

  @override
  String get allRoots => 'Todas las raíces';

  @override
  String get filesIncludeHint => 'archivos a incluir, p. ej. *.dart, *.ts';

  @override
  String get searchingLabel => 'Buscando…';

  @override
  String get replaceWithHint => 'Reemplazar por…';

  @override
  String replaceCount(String count) {
    return 'Reemplazar $count';
  }

  @override
  String get noResults => 'Sin resultados.';

  @override
  String get truncatedLabel => '· truncado';

  @override
  String get selectNone => 'No seleccionar ninguno';

  @override
  String get selectAll => 'Seleccionar todo';

  @override
  String filesScanned(String count) {
    return '$count archivos analizados';
  }

  @override
  String get searchThisWorkspace => 'Buscar en este espacio de trabajo';

  @override
  String get searchEmptyMessage =>
      'Escribe una consulta y pulsa Intro. Se omiten carpetas como .git, build y node_modules.';

  @override
  String get noMatches => 'Sin coincidencias';

  @override
  String noMatchesMessage(String query, String caseNote) {
    return 'Aquí nada coincide con «$query». ${caseNote}amplía el filtro de inclusión o edita las reglas de exclusión.';
  }

  @override
  String get caseSensitiveOn => 'La búsqueda distingue mayúsculas; ';

  @override
  String get remoteReplaceNote =>
      'Espacio remoto: el host realiza el reemplazo; aquí no hay vista previa por líneas.';

  @override
  String get noSelectedMatches =>
      'Ninguna coincidencia seleccionada sigue coincidiendo; no se escribirá nada.';

  @override
  String previewTruncated(String count) {
    return 'Vista previa limitada a $count líneas; los recuentos superiores cubren todas las coincidencias seleccionadas.';
  }

  @override
  String get messageToAgent => 'Mensaje al agente';

  @override
  String askAboutAttached(String name) {
    return 'Pregunta sobre $name';
  }

  @override
  String get addContextMenu => 'Añadir contexto';

  @override
  String get filesLabel => 'Archivos';

  @override
  String get folderLabel => 'Carpeta';

  @override
  String get mentionsLabel => 'Menciones';

  @override
  String get actionsLabel => 'Acciones';

  @override
  String get modelLabel => 'Modelo';

  @override
  String get viewUsage => 'Ver uso';

  @override
  String get setApiKey => 'Configurar clave API…';

  @override
  String get missingLabel => 'falta';

  @override
  String get projectLabel => 'Proyecto';

  @override
  String get thisComputer => 'Este equipo';

  @override
  String get openFolderEllipsis => 'Abrir carpeta…';

  @override
  String get openFolderTitle => 'Abrir carpeta';

  @override
  String get openFolderSubtitle =>
      'El agente lee y escribe dentro de esta carpeta.';

  @override
  String get openLabel => 'Abrir';

  @override
  String get addLabel => 'Añadir';

  @override
  String get pathToFileHint => 'ruta/al/archivo';

  @override
  String projectSemantics(String name) {
    return 'Proyecto: $name';
  }

  @override
  String modelSemantics(String name) {
    return 'Modelo: $name';
  }

  @override
  String get addContextDialogSubtitle =>
      'Haz referencia a un archivo dentro de la carpeta de trabajo.';

  @override
  String tokenSpeedReading(String speed) {
    return '$speed tok/s';
  }

  @override
  String tokenSpeedLiveTooltip(String speed) {
    return 'Velocidad de salida en vivo: $speed tok/s';
  }

  @override
  String tokenSpeedLastTooltip(String speed) {
    return 'Velocidad de la última respuesta: $speed tok/s';
  }

  @override
  String tokenSpeedSemantics(String speed) {
    return 'Velocidad de tokens $speed tokens por segundo';
  }

  @override
  String get copyMessage => 'Copiar mensaje';

  @override
  String get undoToHere => 'Deshacer hasta aquí';

  @override
  String get undoToThisPoint => 'Deshacer hasta este punto';

  @override
  String get confirmUndo => 'Confirmar deshacer';

  @override
  String get confirm => 'Confirmar';

  @override
  String get undoWillRestoreWorkspace =>
      'Deshacer restaura todo el espacio de trabajo a su estado en este punto.';

  @override
  String get undoWillChangeFiles =>
      'Confirmar esta acción de deshacer realizará los siguientes cambios:';

  @override
  String get undoNoCodeChanges =>
      'Esta acción de deshacer no realizará cambios en el código.';

  @override
  String get undoFilesWarning =>
      'Los archivos siguientes fueron modificados por el agente y se revertirán, pero otros archivos también pueden verse afectados si el espacio de trabajo cambió por otros motivos (p. ej., una sincronización) mientras tanto.';

  @override
  String get undoCannotSending =>
      'No se puede revertir un mensaje que se está enviando';

  @override
  String get undoCannotRunning =>
      'No se puede revertir un mensaje enviado mientras el agente se estaba ejecutando';

  @override
  String get undoCannotMessage => 'No se puede revertir este mensaje';

  @override
  String get create => 'Crear';

  @override
  String get modified => 'Modificado';

  @override
  String get undoComplete => 'Deshecho hasta este punto';
}

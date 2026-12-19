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

  @override
  String get newConversationTitle => 'New Conversation';

  @override
  String get hideSidebar => 'Hide sidebar';

  @override
  String get showSidebar => 'Show sidebar';

  @override
  String get automations => 'Automations';

  @override
  String get plugins => 'Plugins';

  @override
  String get projects => 'Projects';

  @override
  String get conversations => 'Conversations';

  @override
  String get noConversations =>
      'No conversations yet. Send a prompt, or use New conversation to start one you can come back to.';

  @override
  String get projectActions => 'Project actions';

  @override
  String get sortAndFilter => 'Sort and filter';

  @override
  String get autoPin => 'Auto Pin';

  @override
  String get archivedOnly => 'Archived Only';

  @override
  String get markAllAsRead => 'Mark All as Read';

  @override
  String get newProject => 'New project';

  @override
  String get conversationActions => 'Conversation actions';

  @override
  String get rename => 'Rename';

  @override
  String get duplicate => 'Duplicate';

  @override
  String get delete => 'Delete';

  @override
  String get renameConversation => 'Rename conversation';

  @override
  String get cancel => 'Cancel';

  @override
  String get title => 'Title';

  @override
  String get retry => 'Retry';

  @override
  String get discard => 'Discard';

  @override
  String get review => 'Review';

  @override
  String get copyReport => 'Copy report';

  @override
  String get saveBundle => 'Save bundle';

  @override
  String get close => 'Close';

  @override
  String get toggleSidePanel => 'Toggle side panel';

  @override
  String get compactWindow => 'Compact window';

  @override
  String get refreshChanges => 'Refresh changes';

  @override
  String get reloadFolder => 'Reload folder';

  @override
  String get backToChanges => 'Back to changes';

  @override
  String get working => 'Working';

  @override
  String get goodResponse => 'Good response';

  @override
  String get badResponse => 'Bad response';

  @override
  String get copy => 'Copy';

  @override
  String get refreshModels => 'Refresh models';

  @override
  String get addContext => 'Add context';

  @override
  String get copyCode => 'Copy code';

  @override
  String get copyArguments => 'Copy arguments';

  @override
  String get copyOutput => 'Copy output';

  @override
  String get crashReport => 'Crash report';

  @override
  String get crashReportCopied => 'Crash report copied.';

  @override
  String get approve => 'Approve';

  @override
  String get deny => 'Deny';

  @override
  String waitingApproval(String tool) {
    return '$tool is waiting for approval.';
  }
}

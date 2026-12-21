import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_es.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('es'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Antigravity'**
  String get appTitle;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @newConversation.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get newConversation;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// No description provided for @composerHint.
  ///
  /// In en, this message translates to:
  /// **'Ask anything, @ to mention, / for actions'**
  String get composerHint;

  /// No description provided for @emptyGreeting.
  ///
  /// In en, this message translates to:
  /// **'Hey {name}, what should we build today?'**
  String emptyGreeting(String name);

  /// No description provided for @emptyGreetingReturning.
  ///
  /// In en, this message translates to:
  /// **'Welcome back, {name}. Where should we pick up?'**
  String emptyGreetingReturning(String name);

  /// No description provided for @newConversationTitle.
  ///
  /// In en, this message translates to:
  /// **'New Conversation'**
  String get newConversationTitle;

  /// No description provided for @hideSidebar.
  ///
  /// In en, this message translates to:
  /// **'Hide sidebar'**
  String get hideSidebar;

  /// No description provided for @showSidebar.
  ///
  /// In en, this message translates to:
  /// **'Show sidebar'**
  String get showSidebar;

  /// No description provided for @automations.
  ///
  /// In en, this message translates to:
  /// **'Automations'**
  String get automations;

  /// No description provided for @plugins.
  ///
  /// In en, this message translates to:
  /// **'Plugins'**
  String get plugins;

  /// No description provided for @projects.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get projects;

  /// No description provided for @conversations.
  ///
  /// In en, this message translates to:
  /// **'Conversations'**
  String get conversations;

  /// No description provided for @noConversations.
  ///
  /// In en, this message translates to:
  /// **'No conversations yet. Send a prompt, or use New conversation to start one you can come back to.'**
  String get noConversations;

  /// No description provided for @projectActions.
  ///
  /// In en, this message translates to:
  /// **'Project actions'**
  String get projectActions;

  /// No description provided for @sortAndFilter.
  ///
  /// In en, this message translates to:
  /// **'Sort and filter'**
  String get sortAndFilter;

  /// No description provided for @autoPin.
  ///
  /// In en, this message translates to:
  /// **'Auto Pin'**
  String get autoPin;

  /// No description provided for @archivedOnly.
  ///
  /// In en, this message translates to:
  /// **'Archived Only'**
  String get archivedOnly;

  /// No description provided for @markAllAsRead.
  ///
  /// In en, this message translates to:
  /// **'Mark All as Read'**
  String get markAllAsRead;

  /// No description provided for @newProject.
  ///
  /// In en, this message translates to:
  /// **'New project'**
  String get newProject;

  /// No description provided for @conversationActions.
  ///
  /// In en, this message translates to:
  /// **'Conversation actions'**
  String get conversationActions;

  /// No description provided for @rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// No description provided for @duplicate.
  ///
  /// In en, this message translates to:
  /// **'Duplicate'**
  String get duplicate;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @renameConversation.
  ///
  /// In en, this message translates to:
  /// **'Rename conversation'**
  String get renameConversation;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @title.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get title;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @discard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get discard;

  /// No description provided for @review.
  ///
  /// In en, this message translates to:
  /// **'Review'**
  String get review;

  /// No description provided for @copyReport.
  ///
  /// In en, this message translates to:
  /// **'Copy report'**
  String get copyReport;

  /// No description provided for @saveBundle.
  ///
  /// In en, this message translates to:
  /// **'Save bundle'**
  String get saveBundle;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @toggleSidePanel.
  ///
  /// In en, this message translates to:
  /// **'Toggle side panel'**
  String get toggleSidePanel;

  /// No description provided for @compactWindow.
  ///
  /// In en, this message translates to:
  /// **'Compact window'**
  String get compactWindow;

  /// No description provided for @refreshChanges.
  ///
  /// In en, this message translates to:
  /// **'Refresh changes'**
  String get refreshChanges;

  /// No description provided for @reloadFolder.
  ///
  /// In en, this message translates to:
  /// **'Reload folder'**
  String get reloadFolder;

  /// No description provided for @backToChanges.
  ///
  /// In en, this message translates to:
  /// **'Back to changes'**
  String get backToChanges;

  /// No description provided for @working.
  ///
  /// In en, this message translates to:
  /// **'Working'**
  String get working;

  /// No description provided for @goodResponse.
  ///
  /// In en, this message translates to:
  /// **'Good response'**
  String get goodResponse;

  /// No description provided for @badResponse.
  ///
  /// In en, this message translates to:
  /// **'Bad response'**
  String get badResponse;

  /// No description provided for @copy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// No description provided for @refreshModels.
  ///
  /// In en, this message translates to:
  /// **'Refresh models'**
  String get refreshModels;

  /// No description provided for @addContext.
  ///
  /// In en, this message translates to:
  /// **'Add context'**
  String get addContext;

  /// No description provided for @copyCode.
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get copyCode;

  /// No description provided for @copyArguments.
  ///
  /// In en, this message translates to:
  /// **'Copy arguments'**
  String get copyArguments;

  /// No description provided for @copyOutput.
  ///
  /// In en, this message translates to:
  /// **'Copy output'**
  String get copyOutput;

  /// No description provided for @crashReport.
  ///
  /// In en, this message translates to:
  /// **'Crash report'**
  String get crashReport;

  /// No description provided for @crashReportCopied.
  ///
  /// In en, this message translates to:
  /// **'Crash report copied.'**
  String get crashReportCopied;

  /// No description provided for @approve.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get approve;

  /// No description provided for @deny.
  ///
  /// In en, this message translates to:
  /// **'Deny'**
  String get deny;

  /// No description provided for @waitingApproval.
  ///
  /// In en, this message translates to:
  /// **'{tool} is waiting for approval.'**
  String waitingApproval(String tool);

  /// No description provided for @onboardingTitle.
  ///
  /// In en, this message translates to:
  /// **'Set up Antigravity'**
  String get onboardingTitle;

  /// No description provided for @onboardingSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Three steps, then your first task.'**
  String get onboardingSubtitle;

  /// No description provided for @onboardingLater.
  ///
  /// In en, this message translates to:
  /// **'Set up later'**
  String get onboardingLater;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @skipForNow.
  ///
  /// In en, this message translates to:
  /// **'Skip for now'**
  String get skipForNow;

  /// No description provided for @startWithTask.
  ///
  /// In en, this message translates to:
  /// **'Start with this task'**
  String get startWithTask;

  /// No description provided for @continueLabel.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueLabel;

  /// No description provided for @chooseWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Choose a workspace'**
  String get chooseWorkspace;

  /// No description provided for @chooseWorkspaceBody.
  ///
  /// In en, this message translates to:
  /// **'Antigravity reads, edits and runs commands inside this folder. Use a project you can commit to, not your whole home directory, unless that is the project.'**
  String get chooseWorkspaceBody;

  /// No description provided for @workspacePathHint.
  ///
  /// In en, this message translates to:
  /// **'Path to a folder'**
  String get workspacePathHint;

  /// No description provided for @workspaceStoredNote.
  ///
  /// In en, this message translates to:
  /// **'Stored in settings; the agent gets tools only inside this folder unless you add another root.'**
  String get workspaceStoredNote;

  /// No description provided for @createFolder.
  ///
  /// In en, this message translates to:
  /// **'Create folder'**
  String get createFolder;

  /// No description provided for @currentWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Current workspace: {path}'**
  String currentWorkspace(String path);

  /// No description provided for @connectProvider.
  ///
  /// In en, this message translates to:
  /// **'Connect a model provider'**
  String get connectProvider;

  /// No description provided for @connectProviderBody.
  ///
  /// In en, this message translates to:
  /// **'A key is stored in the local secret vault and the settings file. You can change it any time in Settings > Models. Testing the connection is optional; it makes one small request.'**
  String get connectProviderBody;

  /// No description provided for @providerGemini.
  ///
  /// In en, this message translates to:
  /// **'Gemini'**
  String get providerGemini;

  /// No description provided for @providerOpenAi.
  ///
  /// In en, this message translates to:
  /// **'OpenAI-compatible'**
  String get providerOpenAi;

  /// No description provided for @providerLocal.
  ///
  /// In en, this message translates to:
  /// **'Local model'**
  String get providerLocal;

  /// No description provided for @localBaseNote.
  ///
  /// In en, this message translates to:
  /// **'The default is an OpenAI-compatible server on this machine. No API key is required unless your server asks for one.'**
  String get localBaseNote;

  /// No description provided for @geminiApiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Gemini API key'**
  String get geminiApiKeyHint;

  /// No description provided for @apiKeyHint.
  ///
  /// In en, this message translates to:
  /// **'API key'**
  String get apiKeyHint;

  /// No description provided for @geminiKeyPrivacy.
  ///
  /// In en, this message translates to:
  /// **'The key is sent only to generativelanguage.googleapis.com.'**
  String get geminiKeyPrivacy;

  /// No description provided for @keyPrivacyBase.
  ///
  /// In en, this message translates to:
  /// **'The key is sent only to the base URL above.'**
  String get keyPrivacyBase;

  /// No description provided for @testingLabel.
  ///
  /// In en, this message translates to:
  /// **'Testing…'**
  String get testingLabel;

  /// No description provided for @testConnection.
  ///
  /// In en, this message translates to:
  /// **'Test connection'**
  String get testConnection;

  /// No description provided for @noKeyYet.
  ///
  /// In en, this message translates to:
  /// **'No key yet — you can add one later.'**
  String get noKeyYet;

  /// No description provided for @startSample.
  ///
  /// In en, this message translates to:
  /// **'Start with a sample task'**
  String get startSample;

  /// No description provided for @startSampleBody.
  ///
  /// In en, this message translates to:
  /// **'The prompt is placed in the composer as a draft. Nothing is sent until you press Enter, so you can edit it first.'**
  String get startSampleBody;

  /// No description provided for @sampleFirstHint.
  ///
  /// In en, this message translates to:
  /// **'What should the agent do first?'**
  String get sampleFirstHint;

  /// No description provided for @summaryWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Workspace'**
  String get summaryWorkspace;

  /// No description provided for @summaryWorkspaceNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set — choose one in Settings'**
  String get summaryWorkspaceNotSet;

  /// No description provided for @summaryProvider.
  ///
  /// In en, this message translates to:
  /// **'Provider'**
  String get summaryProvider;

  /// No description provided for @summaryConnection.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get summaryConnection;

  /// No description provided for @summaryTestedOk.
  ///
  /// In en, this message translates to:
  /// **'Tested successfully'**
  String get summaryTestedOk;

  /// No description provided for @summaryTestFailed.
  ///
  /// In en, this message translates to:
  /// **'Test failed — fix it in Settings'**
  String get summaryTestFailed;

  /// No description provided for @summaryNotTested.
  ///
  /// In en, this message translates to:
  /// **'Not tested'**
  String get summaryNotTested;

  /// No description provided for @summarySafety.
  ///
  /// In en, this message translates to:
  /// **'Safety'**
  String get summarySafety;

  /// No description provided for @summarySafetyValue.
  ///
  /// In en, this message translates to:
  /// **'Tool approvals stay on; dangerous tools ask first.'**
  String get summarySafetyValue;

  /// No description provided for @providerLabelGemini.
  ///
  /// In en, this message translates to:
  /// **'Gemini ({model})'**
  String providerLabelGemini(String model);

  /// No description provided for @providerLabelOpenAi.
  ///
  /// In en, this message translates to:
  /// **'OpenAI-compatible ({model})'**
  String providerLabelOpenAi(String model);

  /// No description provided for @providerLabelLocal.
  ///
  /// In en, this message translates to:
  /// **'Local model ({url})'**
  String providerLabelLocal(String url);

  /// No description provided for @sampleExplainLabel.
  ///
  /// In en, this message translates to:
  /// **'Explain this workspace'**
  String get sampleExplainLabel;

  /// No description provided for @sampleExplainPrompt.
  ///
  /// In en, this message translates to:
  /// **'Explain the structure of this workspace, name the main entry points, and suggest one small improvement.'**
  String get sampleExplainPrompt;

  /// No description provided for @sampleTestsLabel.
  ///
  /// In en, this message translates to:
  /// **'Run the tests'**
  String get sampleTestsLabel;

  /// No description provided for @sampleTestsPrompt.
  ///
  /// In en, this message translates to:
  /// **'Find the test command for this project, run it, and summarize any failures with the files involved.'**
  String get sampleTestsPrompt;

  /// No description provided for @sampleReadmeLabel.
  ///
  /// In en, this message translates to:
  /// **'Write a README'**
  String get sampleReadmeLabel;

  /// No description provided for @sampleReadmePrompt.
  ///
  /// In en, this message translates to:
  /// **'Write a README for this project: what it does, how to install it, and how to run the tests.'**
  String get sampleReadmePrompt;

  /// No description provided for @sampleBugLabel.
  ///
  /// In en, this message translates to:
  /// **'Find a small bug'**
  String get sampleBugLabel;

  /// No description provided for @sampleBugPrompt.
  ///
  /// In en, this message translates to:
  /// **'Look through this workspace for one small, safe bug to fix. Explain it before changing anything.'**
  String get sampleBugPrompt;

  /// No description provided for @ignoreRulesTitle.
  ///
  /// In en, this message translates to:
  /// **'Ignore rules'**
  String get ignoreRulesTitle;

  /// No description provided for @ignoreRulesHelp.
  ///
  /// In en, this message translates to:
  /// **'One name or glob per line (comma also works). A bare name skips that folder anywhere; globs match the path or file name. Built-in skips (.git, build, node_modules, binaries, oversized files) always apply.'**
  String get ignoreRulesHelp;

  /// No description provided for @saveRules.
  ///
  /// In en, this message translates to:
  /// **'Save rules'**
  String get saveRules;

  /// No description provided for @searchWorkspaceHint.
  ///
  /// In en, this message translates to:
  /// **'Search the workspace…'**
  String get searchWorkspaceHint;

  /// No description provided for @matchCase.
  ///
  /// In en, this message translates to:
  /// **'Match case'**
  String get matchCase;

  /// No description provided for @useRegex.
  ///
  /// In en, this message translates to:
  /// **'Use a regular expression'**
  String get useRegex;

  /// No description provided for @showReplace.
  ///
  /// In en, this message translates to:
  /// **'Show replace'**
  String get showReplace;

  /// No description provided for @allRoots.
  ///
  /// In en, this message translates to:
  /// **'All roots'**
  String get allRoots;

  /// No description provided for @filesIncludeHint.
  ///
  /// In en, this message translates to:
  /// **'files to include, e.g. *.dart, *.ts'**
  String get filesIncludeHint;

  /// No description provided for @searchingLabel.
  ///
  /// In en, this message translates to:
  /// **'Searching…'**
  String get searchingLabel;

  /// No description provided for @replaceWithHint.
  ///
  /// In en, this message translates to:
  /// **'Replace with…'**
  String get replaceWithHint;

  /// No description provided for @replaceCount.
  ///
  /// In en, this message translates to:
  /// **'Replace {count}'**
  String replaceCount(String count);

  /// No description provided for @noResults.
  ///
  /// In en, this message translates to:
  /// **'No results.'**
  String get noResults;

  /// No description provided for @truncatedLabel.
  ///
  /// In en, this message translates to:
  /// **'· truncated'**
  String get truncatedLabel;

  /// No description provided for @selectNone.
  ///
  /// In en, this message translates to:
  /// **'Select none'**
  String get selectNone;

  /// No description provided for @selectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get selectAll;

  /// No description provided for @filesScanned.
  ///
  /// In en, this message translates to:
  /// **'{count} files scanned'**
  String filesScanned(String count);

  /// No description provided for @searchThisWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Search this workspace'**
  String get searchThisWorkspace;

  /// No description provided for @searchEmptyMessage.
  ///
  /// In en, this message translates to:
  /// **'Type a query and press Enter. Directories such as .git, build and node_modules are skipped.'**
  String get searchEmptyMessage;

  /// No description provided for @noMatches.
  ///
  /// In en, this message translates to:
  /// **'No matches'**
  String get noMatches;

  /// No description provided for @noMatchesMessage.
  ///
  /// In en, this message translates to:
  /// **'Nothing here matches “{query}”. {caseNote}widen the include filter or edit the ignore rules.'**
  String noMatchesMessage(String query, String caseNote);

  /// No description provided for @caseSensitiveOn.
  ///
  /// In en, this message translates to:
  /// **'Case-sensitive search is on; '**
  String get caseSensitiveOn;

  /// No description provided for @remoteReplaceNote.
  ///
  /// In en, this message translates to:
  /// **'Remote workspace: the host performs the replacement; a line preview is not available here.'**
  String get remoteReplaceNote;

  /// No description provided for @noSelectedMatches.
  ///
  /// In en, this message translates to:
  /// **'No selected occurrence still matches; nothing will be written.'**
  String get noSelectedMatches;

  /// No description provided for @previewTruncated.
  ///
  /// In en, this message translates to:
  /// **'Preview capped at {count} lines; the counts above cover every selected occurrence.'**
  String previewTruncated(String count);

  /// No description provided for @messageToAgent.
  ///
  /// In en, this message translates to:
  /// **'Message to agent'**
  String get messageToAgent;

  /// No description provided for @askAboutAttached.
  ///
  /// In en, this message translates to:
  /// **'Ask about {name}'**
  String askAboutAttached(String name);

  /// No description provided for @addContextMenu.
  ///
  /// In en, this message translates to:
  /// **'Add Context'**
  String get addContextMenu;

  /// No description provided for @filesLabel.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get filesLabel;

  /// No description provided for @folderLabel.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get folderLabel;

  /// No description provided for @mentionsLabel.
  ///
  /// In en, this message translates to:
  /// **'Mentions'**
  String get mentionsLabel;

  /// No description provided for @actionsLabel.
  ///
  /// In en, this message translates to:
  /// **'Actions'**
  String get actionsLabel;

  /// No description provided for @modelLabel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get modelLabel;

  /// No description provided for @viewUsage.
  ///
  /// In en, this message translates to:
  /// **'View Usage'**
  String get viewUsage;

  /// No description provided for @setApiKey.
  ///
  /// In en, this message translates to:
  /// **'Set API key…'**
  String get setApiKey;

  /// No description provided for @missingLabel.
  ///
  /// In en, this message translates to:
  /// **'missing'**
  String get missingLabel;

  /// No description provided for @projectLabel.
  ///
  /// In en, this message translates to:
  /// **'Project'**
  String get projectLabel;

  /// No description provided for @thisComputer.
  ///
  /// In en, this message translates to:
  /// **'This Computer'**
  String get thisComputer;

  /// No description provided for @openFolderEllipsis.
  ///
  /// In en, this message translates to:
  /// **'Open folder…'**
  String get openFolderEllipsis;

  /// No description provided for @openFolderTitle.
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get openFolderTitle;

  /// No description provided for @openFolderSubtitle.
  ///
  /// In en, this message translates to:
  /// **'The agent reads and writes inside this folder.'**
  String get openFolderSubtitle;

  /// No description provided for @openLabel.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get openLabel;

  /// No description provided for @addLabel.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get addLabel;

  /// No description provided for @pathToFileHint.
  ///
  /// In en, this message translates to:
  /// **'path/to/file'**
  String get pathToFileHint;

  /// No description provided for @projectSemantics.
  ///
  /// In en, this message translates to:
  /// **'Project: {name}'**
  String projectSemantics(String name);

  /// No description provided for @modelSemantics.
  ///
  /// In en, this message translates to:
  /// **'Model: {name}'**
  String modelSemantics(String name);

  /// No description provided for @addContextDialogSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Reference a file inside the working folder.'**
  String get addContextDialogSubtitle;

  /// No description provided for @tokenSpeedReading.
  ///
  /// In en, this message translates to:
  /// **'{speed} tok/s'**
  String tokenSpeedReading(String speed);

  /// No description provided for @tokenSpeedLiveTooltip.
  ///
  /// In en, this message translates to:
  /// **'Live output speed: {speed} tok/s'**
  String tokenSpeedLiveTooltip(String speed);

  /// No description provided for @tokenSpeedLastTooltip.
  ///
  /// In en, this message translates to:
  /// **'Last response speed: {speed} tok/s'**
  String tokenSpeedLastTooltip(String speed);

  /// No description provided for @tokenSpeedSemantics.
  ///
  /// In en, this message translates to:
  /// **'Token speed {speed} tokens per second'**
  String tokenSpeedSemantics(String speed);

  /// No description provided for @copyMessage.
  ///
  /// In en, this message translates to:
  /// **'Copy Message'**
  String get copyMessage;

  /// No description provided for @undoToHere.
  ///
  /// In en, this message translates to:
  /// **'Undo to Here'**
  String get undoToHere;

  /// No description provided for @undoToThisPoint.
  ///
  /// In en, this message translates to:
  /// **'Undo to this point'**
  String get undoToThisPoint;

  /// No description provided for @confirmUndo.
  ///
  /// In en, this message translates to:
  /// **'Confirm Undo'**
  String get confirmUndo;

  /// No description provided for @confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// No description provided for @undoWillRestoreWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Undo restores your entire workspace to its state at this point.'**
  String get undoWillRestoreWorkspace;

  /// No description provided for @undoWillChangeFiles.
  ///
  /// In en, this message translates to:
  /// **'Confirming this undo action will make the following changes:'**
  String get undoWillChangeFiles;

  /// No description provided for @undoNoCodeChanges.
  ///
  /// In en, this message translates to:
  /// **'This undo action will not make any code changes.'**
  String get undoNoCodeChanges;

  /// No description provided for @undoFilesWarning.
  ///
  /// In en, this message translates to:
  /// **'The files below were changed by the agent and will be reverted, but other files may also be affected if your workspace changed for other reasons (e.g. a sync) in the meantime.'**
  String get undoFilesWarning;

  /// No description provided for @undoCannotSending.
  ///
  /// In en, this message translates to:
  /// **'Cannot revert a message that is still being sent'**
  String get undoCannotSending;

  /// No description provided for @undoCannotRunning.
  ///
  /// In en, this message translates to:
  /// **'Cannot revert a message sent while the agent was running'**
  String get undoCannotRunning;

  /// No description provided for @undoCannotMessage.
  ///
  /// In en, this message translates to:
  /// **'Cannot revert this message'**
  String get undoCannotMessage;

  /// No description provided for @create.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get create;

  /// No description provided for @modified.
  ///
  /// In en, this message translates to:
  /// **'Modified'**
  String get modified;

  /// No description provided for @undoComplete.
  ///
  /// In en, this message translates to:
  /// **'Undid to this point'**
  String get undoComplete;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'es'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}

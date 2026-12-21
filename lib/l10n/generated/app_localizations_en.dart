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

  @override
  String get onboardingTitle => 'Set up Antigravity';

  @override
  String get onboardingSubtitle => 'Three steps, then your first task.';

  @override
  String get onboardingLater => 'Set up later';

  @override
  String get back => 'Back';

  @override
  String get skipForNow => 'Skip for now';

  @override
  String get startWithTask => 'Start with this task';

  @override
  String get continueLabel => 'Continue';

  @override
  String get chooseWorkspace => 'Choose a workspace';

  @override
  String get chooseWorkspaceBody =>
      'Antigravity reads, edits and runs commands inside this folder. Use a project you can commit to, not your whole home directory, unless that is the project.';

  @override
  String get workspacePathHint => 'Path to a folder';

  @override
  String get workspaceStoredNote =>
      'Stored in settings; the agent gets tools only inside this folder unless you add another root.';

  @override
  String get createFolder => 'Create folder';

  @override
  String currentWorkspace(String path) {
    return 'Current workspace: $path';
  }

  @override
  String get connectProvider => 'Connect a model provider';

  @override
  String get connectProviderBody =>
      'A key is stored in the local secret vault and the settings file. You can change it any time in Settings > Models. Testing the connection is optional; it makes one small request.';

  @override
  String get providerGemini => 'Gemini';

  @override
  String get providerOpenAi => 'OpenAI-compatible';

  @override
  String get providerLocal => 'Local model';

  @override
  String get localBaseNote =>
      'The default is an OpenAI-compatible server on this machine. No API key is required unless your server asks for one.';

  @override
  String get geminiApiKeyHint => 'Gemini API key';

  @override
  String get apiKeyHint => 'API key';

  @override
  String get geminiKeyPrivacy =>
      'The key is sent only to generativelanguage.googleapis.com.';

  @override
  String get keyPrivacyBase => 'The key is sent only to the base URL above.';

  @override
  String get testingLabel => 'Testing…';

  @override
  String get testConnection => 'Test connection';

  @override
  String get noKeyYet => 'No key yet — you can add one later.';

  @override
  String get startSample => 'Start with a sample task';

  @override
  String get startSampleBody =>
      'The prompt is placed in the composer as a draft. Nothing is sent until you press Enter, so you can edit it first.';

  @override
  String get sampleFirstHint => 'What should the agent do first?';

  @override
  String get summaryWorkspace => 'Workspace';

  @override
  String get summaryWorkspaceNotSet => 'Not set — choose one in Settings';

  @override
  String get summaryProvider => 'Provider';

  @override
  String get summaryConnection => 'Connection';

  @override
  String get summaryTestedOk => 'Tested successfully';

  @override
  String get summaryTestFailed => 'Test failed — fix it in Settings';

  @override
  String get summaryNotTested => 'Not tested';

  @override
  String get summarySafety => 'Safety';

  @override
  String get summarySafetyValue =>
      'Tool approvals stay on; dangerous tools ask first.';

  @override
  String providerLabelGemini(String model) {
    return 'Gemini ($model)';
  }

  @override
  String providerLabelOpenAi(String model) {
    return 'OpenAI-compatible ($model)';
  }

  @override
  String providerLabelLocal(String url) {
    return 'Local model ($url)';
  }

  @override
  String get sampleExplainLabel => 'Explain this workspace';

  @override
  String get sampleExplainPrompt =>
      'Explain the structure of this workspace, name the main entry points, and suggest one small improvement.';

  @override
  String get sampleTestsLabel => 'Run the tests';

  @override
  String get sampleTestsPrompt =>
      'Find the test command for this project, run it, and summarize any failures with the files involved.';

  @override
  String get sampleReadmeLabel => 'Write a README';

  @override
  String get sampleReadmePrompt =>
      'Write a README for this project: what it does, how to install it, and how to run the tests.';

  @override
  String get sampleBugLabel => 'Find a small bug';

  @override
  String get sampleBugPrompt =>
      'Look through this workspace for one small, safe bug to fix. Explain it before changing anything.';

  @override
  String get ignoreRulesTitle => 'Ignore rules';

  @override
  String get ignoreRulesHelp =>
      'One name or glob per line (comma also works). A bare name skips that folder anywhere; globs match the path or file name. Built-in skips (.git, build, node_modules, binaries, oversized files) always apply.';

  @override
  String get saveRules => 'Save rules';

  @override
  String get searchWorkspaceHint => 'Search the workspace…';

  @override
  String get matchCase => 'Match case';

  @override
  String get useRegex => 'Use a regular expression';

  @override
  String get showReplace => 'Show replace';

  @override
  String get allRoots => 'All roots';

  @override
  String get filesIncludeHint => 'files to include, e.g. *.dart, *.ts';

  @override
  String get searchingLabel => 'Searching…';

  @override
  String get replaceWithHint => 'Replace with…';

  @override
  String replaceCount(String count) {
    return 'Replace $count';
  }

  @override
  String get noResults => 'No results.';

  @override
  String get truncatedLabel => '· truncated';

  @override
  String get selectNone => 'Select none';

  @override
  String get selectAll => 'Select all';

  @override
  String filesScanned(String count) {
    return '$count files scanned';
  }

  @override
  String get searchThisWorkspace => 'Search this workspace';

  @override
  String get searchEmptyMessage =>
      'Type a query and press Enter. Directories such as .git, build and node_modules are skipped.';

  @override
  String get noMatches => 'No matches';

  @override
  String noMatchesMessage(String query, String caseNote) {
    return 'Nothing here matches “$query”. ${caseNote}widen the include filter or edit the ignore rules.';
  }

  @override
  String get caseSensitiveOn => 'Case-sensitive search is on; ';

  @override
  String get remoteReplaceNote =>
      'Remote workspace: the host performs the replacement; a line preview is not available here.';

  @override
  String get noSelectedMatches =>
      'No selected occurrence still matches; nothing will be written.';

  @override
  String previewTruncated(String count) {
    return 'Preview capped at $count lines; the counts above cover every selected occurrence.';
  }

  @override
  String get messageToAgent => 'Message to agent';

  @override
  String askAboutAttached(String name) {
    return 'Ask about $name';
  }

  @override
  String get addContextMenu => 'Add Context';

  @override
  String get filesLabel => 'Files';

  @override
  String get folderLabel => 'Folder';

  @override
  String get mentionsLabel => 'Mentions';

  @override
  String get actionsLabel => 'Actions';

  @override
  String get modelLabel => 'Model';

  @override
  String get viewUsage => 'View Usage';

  @override
  String get setApiKey => 'Set API key…';

  @override
  String get missingLabel => 'missing';

  @override
  String get projectLabel => 'Project';

  @override
  String get thisComputer => 'This Computer';

  @override
  String get openFolderEllipsis => 'Open folder…';

  @override
  String get openFolderTitle => 'Open folder';

  @override
  String get openFolderSubtitle =>
      'The agent reads and writes inside this folder.';

  @override
  String get openLabel => 'Open';

  @override
  String get addLabel => 'Add';

  @override
  String get pathToFileHint => 'path/to/file';

  @override
  String projectSemantics(String name) {
    return 'Project: $name';
  }

  @override
  String modelSemantics(String name) {
    return 'Model: $name';
  }

  @override
  String get addContextDialogSubtitle =>
      'Reference a file inside the working folder.';

  @override
  String tokenSpeedReading(String speed) {
    return '$speed tok/s';
  }

  @override
  String tokenSpeedLiveTooltip(String speed) {
    return 'Live output speed: $speed tok/s';
  }

  @override
  String tokenSpeedLastTooltip(String speed) {
    return 'Last response speed: $speed tok/s';
  }

  @override
  String tokenSpeedSemantics(String speed) {
    return 'Token speed $speed tokens per second';
  }

  @override
  String get copyMessage => 'Copy Message';

  @override
  String get undoToHere => 'Undo to Here';

  @override
  String get undoToThisPoint => 'Undo to this point';

  @override
  String get confirmUndo => 'Confirm Undo';

  @override
  String get confirm => 'Confirm';

  @override
  String get undoWillRestoreWorkspace =>
      'Undo restores your entire workspace to its state at this point.';

  @override
  String get undoWillChangeFiles =>
      'Confirming this undo action will make the following changes:';

  @override
  String get undoNoCodeChanges =>
      'This undo action will not make any code changes.';

  @override
  String get undoFilesWarning =>
      'The files below were changed by the agent and will be reverted, but other files may also be affected if your workspace changed for other reasons (e.g. a sync) in the meantime.';

  @override
  String get undoCannotSending =>
      'Cannot revert a message that is still being sent';

  @override
  String get undoCannotRunning =>
      'Cannot revert a message sent while the agent was running';

  @override
  String get undoCannotMessage => 'Cannot revert this message';

  @override
  String get create => 'Create';

  @override
  String get modified => 'Modified';

  @override
  String get undoComplete => 'Undid to this point';
}

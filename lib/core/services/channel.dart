import 'dart:io';

/// Release channel. Stable and beta use separate application ids and data
/// directories so both can be installed side by side on one machine.
enum AppChannel { stable, beta }

AppChannel parseAppChannel(String? raw) {
  return raw?.trim().toLowerCase() == 'beta'
      ? AppChannel.beta
      : AppChannel.stable;
}

/// Runtime channel: `ANTIGRAVITY_CHANNEL` environment variable, else the value
/// compiled in with `--dart-define=ANTIGRAVITY_CHANNEL=...` (default stable).
AppChannel currentAppChannel() {
  final env = Platform.environment['ANTIGRAVITY_CHANNEL'];
  if (env != null && env.trim().isNotEmpty) return parseAppChannel(env);
  return parseAppChannel(const String.fromEnvironment('ANTIGRAVITY_CHANNEL'));
}

/// Folder inside the platform support directory that holds settings, vault,
/// conversations, jobs and caches. Beta gets its own folder.
String appDataFolderName([AppChannel? channel]) {
  final resolved = channel ?? currentAppChannel();
  return resolved == AppChannel.beta
      ? 'antigravity_flutter_beta'
      : 'antigravity_flutter';
}

String appDisplayName([AppChannel? channel]) {
  return (channel ?? currentAppChannel()) == AppChannel.beta
      ? 'Antigravity Beta'
      : 'Antigravity';
}

String launcherName([AppChannel? channel]) {
  return (channel ?? currentAppChannel()) == AppChannel.beta
      ? 'antigravity-beta'
      : 'antigravity';
}

String desktopEntryName([AppChannel? channel]) {
  return (channel ?? currentAppChannel()) == AppChannel.beta
      ? 'antigravity-beta.desktop'
      : 'antigravity.desktop';
}

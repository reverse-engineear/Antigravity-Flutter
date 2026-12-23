import 'dart:io';

/// Desktop notifications without a Flutter plugin: each platform's native
/// helper is invoked directly.
class DesktopNotifier {
  /// Plays the platform's completion chime. [volume] is 0..1; Linux's
  /// `paplay --volume` takes 0..65535, macOS has no per-call volume so the
  /// system chime volume applies, and Windows uses the console beep.
  Future<String> play(double volume) async {
    final percent = (volume.clamp(0, 1) * 100).round();
    try {
      if (Platform.isLinux) {
        final candidates = [
          '/usr/share/sounds/freedesktop/stereo/complete.oga',
          '/usr/share/sounds/freedesktop/stereo/bell.oga',
          '/usr/share/sounds/gnome/default/alerts/glass.ogg',
        ];
        String? file;
        for (final candidate in candidates) {
          if (await File(candidate).exists()) {
            file = candidate;
            break;
          }
        }
        if (file == null) return 'No system sound file found.';
        final player = await Process.run('which', ['paplay']);
        if (player.exitCode != 0) return 'paplay is not installed.';
        final result = await Process.run('paplay', [
          '--volume=${(volume.clamp(0, 1) * 65535).round()}',
          file,
        ]);
        return result.exitCode == 0
            ? 'Played chime at $percent%.'
            : 'paplay failed: ${result.stderr}';
      }
      if (Platform.isMacOS) {
        final result = await Process.run('afplay', [
          '/System/Library/Sounds/Glass.aiff',
        ]);
        return result.exitCode == 0
            ? 'Played chime.'
            : 'afplay failed: ${result.stderr}';
      }
      if (Platform.isWindows) {
        final result = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          '[console]::beep(880,220)',
        ]);
        return result.exitCode == 0
            ? 'Played chime.'
            : 'PowerShell beep failed: ${result.stderr}';
      }
    } catch (error) {
      return 'Chime failed: $error';
    }
    return 'Sounds are not supported on this platform.';
  }

  Future<String> send(String title, String body, {bool sound = true}) async {
    final safeTitle = title.replaceAll('"', '');
    final safeBody = body.replaceAll('"', '');
    try {
      if (Platform.isLinux) {
        final check = await Process.run('which', ['notify-send']);
        if (check.exitCode != 0) return 'notify-send is not installed.';
        final result = await Process.run('notify-send', [safeTitle, safeBody]);
        return result.exitCode == 0
            ? 'Notification sent.'
            : 'notify-send failed: ${result.stderr}';
      }
      if (Platform.isMacOS) {
        final script =
            'display notification "$safeBody" with title "$safeTitle"';
        final result = await Process.run('osascript', ['-e', script]);
        return result.exitCode == 0
            ? 'Notification sent.'
            : 'osascript failed: ${result.stderr}';
      }
      if (Platform.isWindows) {
        final silentAudio = sound
            ? ''
            : '\$audio = \$t.CreateElement("audio");'
                  '\$audio.SetAttribute("silent","true");'
                  '\$t.DocumentElement.AppendChild(\$audio) > \$null;';
        final script =
            '[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] > \$null;'
            '\$t = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]::ToastText02);'
            '\$t.GetElementsByTagName("text").Item(0).AppendChild(\$t.CreateTextNode("$safeTitle")) > \$null;'
            '\$t.GetElementsByTagName("text").Item(1).AppendChild(\$t.CreateTextNode("$safeBody")) > \$null;'
            '$silentAudio'
            '[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier("Antigravity").Show([Windows.UI.Notifications.ToastNotification]::new(\$t));';
        final result = await Process.run('powershell', [
          '-NoProfile',
          '-Command',
          script,
        ]);
        return result.exitCode == 0
            ? 'Notification sent.'
            : 'PowerShell toast failed: ${result.stderr}';
      }
    } catch (error) {
      return 'Notification failed: $error';
    }
    return 'Notifications are not supported on this platform.';
  }
}

import 'dart:io';

/// Desktop notifications without a Flutter plugin: each platform's native
/// helper is invoked directly.
class DesktopNotifier {
  Future<String> send(String title, String body) async {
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
        final script =
            '[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] > \$null;'
            '\$t = [Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent([Windows.UI.Notifications.ToastTemplateType]::ToastText02);'
            '\$t.GetElementsByTagName("text").Item(0).AppendChild(\$t.CreateTextNode("$safeTitle")) > \$null;'
            '\$t.GetElementsByTagName("text").Item(1).AppendChild(\$t.CreateTextNode("$safeBody")) > \$null;'
            '[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier("Antigravity").Show([Windows.UI.Notifications.ToastNotification]::new(\$t));';
        final result = await Process.run('powershell', ['-NoProfile', '-Command', script]);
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

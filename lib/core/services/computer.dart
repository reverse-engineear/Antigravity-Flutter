import 'dart:convert';
import 'dart:io';

/// Screen + input driver used by the computer-use agent. Each platform drives
/// its native automation surface; availability is probed rather than assumed.
abstract class ComputerDriver {
  String get platformName;
  Future<bool> available();
  Future<({int width, int height})> screenSize();
  Future<String> screenshot(String path);
  Future<void> move(int x, int y);
  Future<void> click(int x, int y, {String button = 'left'});
  Future<void> typeText(String text);
  Future<void> key(String combination);
}

Future<bool> _has(String binary) async {
  if (Platform.isWindows) {
    final result = await Process.run('where', [binary]);
    return result.exitCode == 0;
  }
  final result = await Process.run('which', [binary]);
  return result.exitCode == 0;
}

/// Parsers for the platform geometry commands. They are pure so the mapping
/// between screen pixels and the on-screen preview can be tested without X11.
class ScreenGeometry {
  /// `xdotool getdisplaygeometry` prints "1920 1080".
  static ({int width, int height})? parseDisplayGeometry(String output) {
    final match = RegExp(r'(\d+)\s+(\d+)').firstMatch(output.trim());
    if (match == null) return null;
    final width = int.tryParse(match.group(1)!);
    final height = int.tryParse(match.group(2)!);
    if (width == null || height == null || width <= 0 || height <= 0) {
      return null;
    }
    return (width: width, height: height);
  }

  /// AppleScript returns "0, 0, 1920, 1080" for the desktop bounds.
  static ({int width, int height})? parseDesktopBounds(String output) {
    final numbers = RegExp(r'-?\d+')
        .allMatches(output)
        .map((m) => int.tryParse(m.group(0)!) ?? 0)
        .toList();
    if (numbers.length < 4) return null;
    final width = numbers[2] - numbers[0];
    final height = numbers[3] - numbers[1];
    if (width <= 0 || height <= 0) return null;
    return (width: width, height: height);
  }

  /// PowerShell prints "$width $height", matching the same shape as xdotool.
  static ({int width, int height})? parseWindowsBounds(String output) =>
      parseDisplayGeometry(output);

  /// Maps a point inside a preview of [preview] size back to screen pixels.
  static ({int x, int y}) toScreen(
    ({double x, double y}) local,
    ({double width, double height}) preview,
    ({int width, int height}) screen,
  ) {
    if (preview.width <= 0 || preview.height <= 0) {
      return (x: 0, y: 0);
    }
    final x = (local.x / preview.width * screen.width).round();
    final y = (local.y / preview.height * screen.height).round();
    return (
      x: x.clamp(0, screen.width - 1),
      y: y.clamp(0, screen.height - 1),
    );
  }
}

class ComputerUnavailable implements Exception {
  final String message;
  ComputerUnavailable(this.message);
  @override
  String toString() => message;
}

ComputerDriver createComputerDriver() {
  if (Platform.isLinux) return LinuxComputerDriver();
  if (Platform.isMacOS) return MacComputerDriver();
  if (Platform.isWindows) return WindowsComputerDriver();
  return UnsupportedComputerDriver();
}

class LinuxComputerDriver implements ComputerDriver {
  @override
  String get platformName => 'Linux X11';

  Future<String> _captureTool() async {
    for (final tool in ['scrot', 'import']) {
      if (await _has(tool)) return tool;
    }
    throw ComputerUnavailable(
      'Screen capture needs scrot or ImageMagick import on Linux.',
    );
  }

  @override
  Future<bool> available() async =>
      (await _has('xdotool')) &&
      (await _has('scrot') || await _has('import'));

  @override
  Future<({int width, int height})> screenSize() async {
    final result = await Process.run('xdotool', ['getdisplaygeometry']);
    if (result.exitCode != 0) {
      throw ComputerUnavailable('xdotool getdisplaygeometry failed.');
    }
    return ScreenGeometry.parseDisplayGeometry('${result.stdout}') ??
        (width: 1920, height: 1080);
  }

  @override
  Future<String> screenshot(String path) async {
    final tool = await _captureTool();
    final result = tool == 'scrot'
        ? await Process.run('scrot', ['-o', '-z', path])
        : await Process.run('import', ['-window', 'root', path]);
    if (result.exitCode != 0) {
      throw ComputerUnavailable('Screenshot failed: ${result.stderr}');
    }
    return path;
  }

  @override
  Future<void> move(int x, int y) async {
    await Process.run('xdotool', ['mousemove', '$x', '$y']);
  }

  @override
  Future<void> click(int x, int y, {String button = 'left'}) async {
    final index = switch (button) {
      'right' => '3',
      'middle' => '2',
      _ => '1',
    };
    await Process.run('xdotool', ['mousemove', '$x', '$y', 'click', index]);
  }

  @override
  Future<void> typeText(String text) async {
    await Process.run('xdotool', ['type', '--clearmodifiers', '--', text]);
  }

  @override
  Future<void> key(String combination) async {
    await Process.run('xdotool', ['key', '--clearmodifiers', combination]);
  }
}

class MacComputerDriver implements ComputerDriver {
  @override
  String get platformName => 'macOS';

  @override
  Future<bool> available() async => true;

  @override
  Future<({int width, int height})> screenSize() async {
    final result = await Process.run(
      'osascript',
      [
        '-e',
        'tell application "Finder" to get bounds of window of desktop',
      ],
    );
    return ScreenGeometry.parseDesktopBounds('${result.stdout}') ??
        (width: 1440, height: 900);
  }

  @override
  Future<String> screenshot(String path) async {
    final result = await Process.run('screencapture', ['-x', path]);
    if (result.exitCode != 0) {
      throw ComputerUnavailable('screencapture failed: ${result.stderr}');
    }
    return path;
  }

  Future<void> _apple(String script) async {
    final result = await Process.run('osascript', ['-e', script]);
    if (result.exitCode != 0) {
      throw ComputerUnavailable(
        'System Events rejected the action (accessibility permission?): '
        '${result.stderr}',
      );
    }
  }

  @override
  Future<void> move(int x, int y) async {
    // AppleScript has no reliable move primitive; a click at the destination
    // is the sane approximation agents use.
    await click(x, y);
  }

  @override
  Future<void> click(int x, int y, {String button = 'left'}) async {
    await _apple('tell application "System Events" to click at {$x, $y}');
  }

  @override
  Future<void> typeText(String text) async {
    final escaped = text.replaceAll('\\', '\\\\').replaceAll('"', '\\"');
    await _apple('tell application "System Events" to keystroke "$escaped"');
  }

  @override
  Future<void> key(String combination) async {
    final parts = combination.split('+');
    final keyName = parts.last;
    final modifiers = <String>[];
    for (final part in parts.take(parts.length - 1)) {
      modifiers.add(switch (part.toLowerCase()) {
        'cmd' || 'meta' || 'command' => 'command down',
        'ctrl' || 'control' => 'control down',
        'alt' || 'option' => 'option down',
        _ => 'shift down',
      });
    }
    final using = modifiers.isEmpty ? '' : ' using {${modifiers.join(', ')}}';
    await _apple(
      'tell application "System Events" to keystroke "$keyName"$using',
    );
  }
}

class WindowsComputerDriver implements ComputerDriver {
  @override
  String get platformName => 'Windows';

  Future<String> _powershellOutput(String script) async {
    final result = await Process.run(
      'powershell',
      ['-NoProfile', '-NonInteractive', '-Command', script],
    );
    if (result.exitCode != 0) {
      throw ComputerUnavailable('PowerShell failed: ${result.stderr}');
    }
    return '${result.stdout}';
  }

  @override
  Future<({int width, int height})> screenSize() async {
    final output = await _powershellOutput(
      'Add-Type -AssemblyName System.Windows.Forms;'
      '\$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds;'
      '"\$(\$b.Width) \$(\$b.Height)"',
    );
    return ScreenGeometry.parseWindowsBounds(output) ??
        (width: 1920, height: 1080);
  }

  Future<void> _powershell(String script) async {
    final result = await Process.run(
      'powershell',
      ['-NoProfile', '-NonInteractive', '-Command', script],
    );
    if (result.exitCode != 0) {
      throw ComputerUnavailable('PowerShell failed: ${result.stderr}');
    }
  }

  @override
  Future<bool> available() async => true;

  @override
  Future<String> screenshot(String path) async {
    await _powershell(
      'Add-Type -AssemblyName System.Windows.Forms,System.Drawing;'
      '\$b=[System.Windows.Forms.SystemInformation]::VirtualScreen;'
      '\$bmp=New-Object System.Drawing.Bitmap \$b.Width,\$b.Height;'
      '\$g=[System.Drawing.Graphics]::FromImage(\$bmp);'
      '\$g.CopyFromScreen(\$b.Location,[System.Drawing.Point]::Empty,\$b.Size);'
      '\$bmp.Save("$path",[System.Drawing.Imaging.ImageFormat]::Png);',
    );
    return path;
  }

  @override
  Future<void> move(int x, int y) async {
    await _powershell(
      "Add-Type -TypeDefinition 'using System.Runtime.InteropServices;"
      'public class M{[DllImport("user32.dll")]public static extern bool '
      "SetCursorPos(int x,int y);}';"
          '[M]::SetCursorPos($x,$y)',
    );
  }

  @override
  Future<void> click(int x, int y, {String button = 'left'}) async {
    final flag = button == 'right'
        ? '0x0008'
        : button == 'middle'
        ? '0x0020'
        : '0x0002';
    final upFlag = flag == '0x0008'
        ? '0x0010'
        : flag == '0x0020'
        ? '0x0040'
        : '0x0004';
    await move(x, y);
    await _powershell(
      "Add-Type -TypeDefinition 'using System.Runtime.InteropServices;"
          'public class M{[DllImport("user32.dll")]public static extern void '
          "mouse_event(int f,int x,int y,int d,int e);}';"
          '[M]::mouse_event($flag,0,0,0,0);[M]::mouse_event($upFlag,0,0,0,0)',
    );
  }

  @override
  Future<void> typeText(String text) async {
    // Pass the text as base64 so quotes, `$`, backticks and newlines cannot
    // break out of the PowerShell script or inject commands.
    final encoded = base64Encode(utf8.encode(text));
    await _powershell(
      'Add-Type -AssemblyName System.Windows.Forms;'
          '\$t=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String("$encoded"));'
          '[System.Windows.Forms.SendKeys]::SendWait(\$t)',
    );
  }

  @override
  Future<void> key(String combination) async {
    final parts = combination
        .split('+')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) return;
    final modifiers = parts
        .take(parts.length - 1)
        .map((p) => switch (p.toLowerCase()) {
              'ctrl' || 'control' => '^',
              'alt' || 'option' => '%',
      'shift' => '+',
      _ => '',
            })
        .join();
    final rawKey = parts.last;
    final lower = rawKey.toLowerCase();
    final keyName = switch (lower) {
      'enter' || 'return' => '{ENTER}',
      'tab' => '{TAB}',
      'esc' || 'escape' => '{ESC}',
      'backspace' || 'bksp' => '{BACKSPACE}',
      'delete' || 'del' => '{DELETE}',
      'up' => '{UP}',
      'down' => '{DOWN}',
      'left' => '{LEFT}',
      'right' => '{RIGHT}',
      'home' => '{HOME}',
      'end' => '{END}',
      'pageup' || 'pgup' => '{PGUP}',
      'pagedown' || 'pgdn' => '{PGDN}',
      'space' => ' ',
      _ when RegExp(r'^f([1-9]|1[0-2])$').hasMatch(lower) =>
      '{${lower.toUpperCase()}}',
      _ => rawKey,
    };
    final sequence = base64Encode(utf8.encode('$modifiers$keyName'));
    await _powershell(
      'Add-Type -AssemblyName System.Windows.Forms;'
          '\$k=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String("$sequence"));'
          '[System.Windows.Forms.SendKeys]::SendWait(\$k)',
    );
  }
}

class UnsupportedComputerDriver implements ComputerDriver {
  @override
  String get platformName => Platform.operatingSystem;

  @override
  Future<bool> available() async => false;

  @override
  Future<({int width, int height})> screenSize() async => (width: 0, height: 0);

  @override
  Future<String> screenshot(String path) async =>
      throw ComputerUnavailable('Computer use is not supported here.');

  @override
  Future<void> move(int x, int y) async =>
      throw ComputerUnavailable('Computer use is not supported here.');

  @override
  Future<void> click(int x, int y, {String button = 'left'}) async =>
      throw ComputerUnavailable('Computer use is not supported here.');

  @override
  Future<void> typeText(String text) async =>
      throw ComputerUnavailable('Computer use is not supported here.');

  @override
  Future<void> key(String combination) async =>
      throw ComputerUnavailable('Computer use is not supported here.');
}

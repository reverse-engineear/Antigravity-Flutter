// Windows host diagnostic for notifications and computer use.
// Usage: dart run tool/windows_probe.dart [--notify] [--input]
import 'dart:async';
import 'dart:io';

import 'package:antigravity_flutter/core/services/computer.dart';
import 'package:antigravity_flutter/core/services/notify.dart';

Future<void> main(List<String> args) async {
  if (!Platform.isWindows) {
    stderr.writeln('This probe is for Windows hosts.');
    exit(2);
  }
  if (args.contains('--notify')) {
    final result = await DesktopNotifier().send(
      'Antigravity probe',
      'Notification delivery check',
    );
    stdout.writeln('notify: $result');
  }
  final driver = createComputerDriver();
  stdout.writeln('driver: ${driver.platformName}');
  final available = await driver.available();
  stdout.writeln('available: $available');
  final size = await driver.screenSize();
  stdout.writeln('screen: ${size.width}x${size.height}');
  final dir = await Directory.systemTemp.createTemp('agy-win-probe-');
  final shotPath = '${dir.path}/screen.png';
  try {
    final saved = await driver.screenshot(shotPath);
    final bytes = await File(saved).length();
    stdout.writeln('screenshot: $bytes bytes');
    if (bytes < 100) {
      stderr.writeln('FAIL: screenshot is too small.');
      exit(1);
    }
    if (args.contains('--input')) {
      final resultFile = File('${dir.path}/typed.txt');
      final script =
          'Add-Type -AssemblyName System.Windows.Forms;'
          '\$f=New-Object System.Windows.Forms.Form;'
          '\$f.Text="Antigravity input probe";'
          '\$f.Width=420;\$f.Height=180;'
          '\$f.StartPosition="CenterScreen";\$f.TopMost=\$true;'
          '\$t=New-Object System.Windows.Forms.TextBox;'
          '\$t.Multiline=\$true;\$t.Dock="Fill";'
          '\$t.Add_TextChanged({[IO.File]::WriteAllText("${resultFile.path}", \$t.Text)});'
          '\$f.Controls.Add(\$t);'
          '\$f.Add_Shown({\$f.Activate();\$t.Focus()});'
          '[void]\$f.ShowDialog();';
      final form = await Process.start('powershell', [
        '-NoProfile',
        '-STA',
        '-Command',
        script,
      ]);
      unawaited(form.stdout.drain<void>());
      unawaited(form.stderr.drain<void>());
      try {
        await Future<void>.delayed(const Duration(milliseconds: 1800));
        await driver.click(size.width ~/ 2, size.height ~/ 2);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await driver.typeText('probe TEXT 123');
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final typed = resultFile.existsSync()
            ? resultFile.readAsStringSync()
            : '';
        if (!typed.contains('probe TEXT 123')) {
          stderr.writeln('FAIL: typed text was "$typed".');
          exitCode = 1;
        } else {
          stdout.writeln('input type: "$typed"');
          await driver.key('backspace');
          await Future<void>.delayed(const Duration(milliseconds: 400));
          final afterKey = resultFile.existsSync()
              ? resultFile.readAsStringSync()
              : '';
          if (afterKey != 'probe TEXT 12') {
            stderr.writeln('FAIL: backspace key gave "$afterKey".');
            exitCode = 1;
          } else {
            stdout.writeln('input key: "$afterKey"');
            await driver.typeText('3');
            await Future<void>.delayed(const Duration(milliseconds: 400));
            final finalText = resultFile.readAsStringSync();
            if (finalText != 'probe TEXT 123') {
              stderr.writeln('FAIL: follow-up type gave "$finalText".');
              exitCode = 1;
            } else {
              stdout.writeln('PASS: move, click, type and key reached the UI.');
            }
          }
        }
      } finally {
        form.kill();
      }
    }
  } finally {
    try {
      await dir.delete(recursive: true);
    } catch (_) {}
  }
  if (exitCode == 0) {
    stdout.writeln(
      'PASS: Windows computer backend is available, reports geometry and '
      'captures the desktop.',
    );
  }
}

import 'dart:io';

import 'package:antigravity_flutter/core/services/channel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('channel helpers separate beta and stable identifiers', () {
    expect(parseAppChannel('beta'), AppChannel.beta);
    expect(parseAppChannel('BETA'), AppChannel.beta);
    expect(parseAppChannel('stable'), AppChannel.stable);
    expect(parseAppChannel(''), AppChannel.stable);
    expect(parseAppChannel(null), AppChannel.stable);

    expect(appDataFolderName(AppChannel.stable), 'antigravity_flutter');
    expect(appDataFolderName(AppChannel.beta), 'antigravity_flutter_beta');
    expect(appDisplayName(AppChannel.stable), 'Antigravity');
    expect(appDisplayName(AppChannel.beta), 'Antigravity Beta');
    expect(launcherName(AppChannel.stable), 'antigravity');
    expect(launcherName(AppChannel.beta), 'antigravity-beta');
    expect(desktopEntryName(AppChannel.stable), 'antigravity.desktop');
    expect(desktopEntryName(AppChannel.beta), 'antigravity-beta.desktop');
  });

  test('the beta desktop entry and package metadata are distinct', () {
    final desktop = File(
      'packaging/antigravity-beta.desktop',
    ).readAsStringSync();
    expect(desktop, contains('Name=Antigravity Beta'));
    expect(desktop, contains('Exec=antigravity-beta %U'));
    expect(desktop, contains('Icon=antigravity-beta'));
    expect(desktop, contains('x-scheme-handler/https'));

    final pkg = File('tool/package_linux.sh').readAsStringSync();
    expect(pkg, contains(r'antigravity-beta-${version}-linux'));
    expect(pkg, contains('antigravity-beta-flutter'));
    expect(pkg, contains(r'antigravity-beta_${version}'));
    expect(pkg, contains('CHANNEL'));

    final install = File('packaging/install.sh').readAsStringSync();
    expect(install, contains('antigravity-beta'));
    expect(install, contains('export ANTIGRAVITY_CHANNEL'));
  });

  test('current channel defaults to stable without the env variable', () {
    if (Platform.environment['ANTIGRAVITY_CHANNEL'] == null) {
      expect(currentAppChannel(), AppChannel.stable);
    }
  });
}

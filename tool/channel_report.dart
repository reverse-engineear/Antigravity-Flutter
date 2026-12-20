// Prints the effective release channel, data folder and desktop identifiers.
// Usage: dart run tool/channel_report.dart   (respects ANTIGRAVITY_CHANNEL)
// ignore_for_file: avoid_print
import 'package:antigravity_flutter/core/services/channel.dart';

void main() {
  final channel = currentAppChannel();
  print('channel=${channel.name}');
  print('dataFolder=${appDataFolderName(channel)}');
  print('displayName=${appDisplayName(channel)}');
  print('launcher=${launcherName(channel)}');
  print('desktop=${desktopEntryName(channel)}');
}

import 'dart:convert';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('projects and the new settings pages survive a save/load round-trip', () {
    final settings = AppSettings(
      projects: [
        ProjectInfo(id: 'p1', name: 'Demo', path: '/tmp/demo'),
        ProjectInfo(
          id: 'p2',
          name: 'Old',
          path: '/tmp/old',
          archived: true,
        ),
      ],
      activeProjectId: 'p1',
      interfaceLayout: 'Knowledge Work',
      automaticUpdates: false,
      keepInMenuBar: true,
      preventSleep: true,
      interfaceLanguage: 'Deutsch (Deutschland)',
      notificationsEnabled: false,
      notificationSounds: false,
      notificationVolume: 0.25,
    );

    final decoded =
        AppSettings.fromJson(jsonDecode(settings.encode()) as Map<String, dynamic>);

    expect(decoded.projects, hasLength(2));
    expect(decoded.projects.first.name, 'Demo');
    expect(decoded.projects.first.path, '/tmp/demo');
    expect(decoded.projects.last.archived, isTrue);
    expect(decoded.activeProjectId, 'p1');
    expect(decoded.interfaceLayout, 'Knowledge Work');
    expect(decoded.automaticUpdates, isFalse);
    expect(decoded.keepInMenuBar, isTrue);
    expect(decoded.preventSleep, isTrue);
    expect(decoded.interfaceLanguage, 'Deutsch (Deutschland)');
    expect(decoded.notificationsEnabled, isFalse);
    expect(decoded.notificationSounds, isFalse);
    expect(decoded.notificationVolume, 0.25);
  });

  test('settings without the new keys keep their shipped defaults', () {
    final decoded = AppSettings.fromJson(const <String, dynamic>{});
    expect(decoded.projects, isEmpty);
    expect(decoded.activeProjectId, isEmpty);
    expect(decoded.interfaceLayout, 'Software Engineering');
    expect(decoded.automaticUpdates, isTrue);
    expect(decoded.notificationsEnabled, isTrue);
    expect(decoded.notificationSounds, isTrue);
    expect(decoded.notificationVolume, 0.6);
  });

  test('ProjectInfo.copy is independent of the original', () {
    final project = ProjectInfo(id: 'p1', name: 'Demo', path: '/tmp/demo');
    final copy = project.copy()..name = '${project.name} copy';
    expect(copy.id, 'p1');
    expect(copy.name, 'Demo copy');
    expect(copy.path, '/tmp/demo');
    expect(project.name, 'Demo');
  });
}

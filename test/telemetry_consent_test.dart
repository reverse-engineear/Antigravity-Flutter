import 'dart:io';

import 'package:antigravity_flutter/core/models/models.dart';
import 'package:antigravity_flutter/core/services/storage.dart';
import 'package:antigravity_flutter/core/state/app_state.dart';
import 'package:antigravity_flutter/features/help/privacy_dialog.dart';
import 'package:antigravity_flutter/features/onboarding/telemetry_consent.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('telemetry consent defaults to undecided and round-trips', () {
    expect(AppSettings().telemetryConsent, isEmpty);
    final settings = AppSettings(telemetryConsent: 'granted');
    expect(AppSettings.fromJson(settings.toJson()).telemetryConsent, 'granted');
    expect(
      AppSettings.fromJson({'telemetryConsent': 'denied'}).telemetryConsent,
      'denied',
    );
  });

  testWidgets('the consent screen records both answers', (tester) async {
    final dir = Directory.systemTemp.createTempSync('agy-consent-');
    final storage = Storage(directory: dir, enforcePermissions: false);
    final state = AppState(SettingsStore(storage), ConversationStore(storage));
    addTearDown(() {
      state.dispose();
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });
    state.settings
      ..onboardingComplete = true
      ..telemetryConsent = '';

    await tester.pumpWidget(
      MaterialApp(home: TelemetryConsentScreen(state: state)),
    );
    expect(find.text('Diagnostics and privacy'), findsOneWidget);
    expect(find.textContaining('sends no telemetry'), findsOneWidget);

    await tester.tap(find.text('No thanks'));
    await tester.pump();
    expect(state.settings.telemetryConsent, 'denied');

    state.settings.telemetryConsent = '';
    await tester.pump();
    await tester.tap(find.text('Allow diagnostics'));
    await tester.pump();
    expect(state.settings.telemetryConsent, 'granted');
    // Let the debounced settings save fire so no timer outlives the test.
    await tester.pump(const Duration(milliseconds: 500));
  });

  testWidgets('the privacy policy dialog shows the policy text', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => showPrivacyPolicyDialog(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Privacy policy'), findsOneWidget);
    expect(find.textContaining('local-first'), findsWidgets);
    expect(
      find.textContaining('What is sent over the network'),
      findsOneWidget,
    );
  });
}

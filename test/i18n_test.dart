import 'package:antigravity_flutter/core/services/locale.dart';
import 'package:antigravity_flutter/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('interface language labels map to Flutter locales', () {
    expect(localeForInterfaceLanguage('System default'), isNull);
    expect(
      localeForInterfaceLanguage('English (United States)'),
      const Locale('en'),
    );
    expect(localeForInterfaceLanguage('Español (España)'), const Locale('es'));
    expect(
      localeForInterfaceLanguage('Deutsch (Deutschland)'),
      const Locale('de'),
    );
    expect(localeForInterfaceLanguage('Français (France)'), const Locale('fr'));
    expect(localeForInterfaceLanguage('日本語 (日本)'), const Locale('ja'));
    expect(localeForInterfaceLanguage('한국어 (대한민국)'), const Locale('ko'));
    expect(localeForInterfaceLanguage('中文 (中国)'), const Locale('zh'));
    expect(localeForInterfaceLanguage(''), isNull);
  });

  test('ARB pipeline ships English and Spanish strings', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final es = lookupAppLocalizations(const Locale('es'));
    expect(en.settings, 'Settings');
    expect(es.settings, 'Ajustes');
    expect(en.newConversation, 'New conversation');
    expect(es.newConversation, 'Nueva conversación');
    expect(es.composerHint, contains('@'));
    expect(es.emptyGreeting('Ana'), contains('Ana'));
    expect(es.emptyGreetingReturning('Ana'), contains('Ana'));
    expect(
      AppLocalizations.supportedLocales.map((l) => l.languageCode),
      containsAll(['en', 'es']),
    );
  });

  testWidgets(
    'localized context resolves Spanish and bare test trees fall back to English',
    (tester) async {
      String hint = '';
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('es'),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                hint = appL10n(context).composerHint;
                return Text(hint);
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(hint, contains('Pregunta'));

      String fallback = '';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                fallback = appL10n(context).settings;
                return Text(fallback);
              },
            ),
          ),
        ),
      );
      await tester.pump();
      expect(fallback, 'Settings');
    },
  );
}

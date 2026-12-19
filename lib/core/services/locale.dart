import 'dart:ui';

import 'package:flutter/widgets.dart';

import '../../l10n/generated/app_localizations.dart';

/// Maps the Settings > Application > Interface Language label to a Flutter
/// locale. `System default` returns null so the OS locale is used; languages
/// without shipped ARB translations fall back to English.
Locale? localeForInterfaceLanguage(String label) {
  final value = label.trim().toLowerCase();
  if (value.isEmpty || value == 'system default') return null;
  if (value.startsWith('español') || value.startsWith('spanish')) {
    return const Locale('es');
  }
  if (value.startsWith('english')) return const Locale('en');
  if (value.startsWith('deutsch') || value.startsWith('german')) {
    return const Locale('de');
  }
  if (value.startsWith('français') || value.startsWith('french')) {
    return const Locale('fr');
  }
  if (value.startsWith('日本語') || value.startsWith('japanese')) {
    return const Locale('ja');
  }
  if (value.startsWith('한국어') || value.startsWith('korean')) {
    return const Locale('ko');
  }
  if (value.startsWith('中文') || value.startsWith('chinese')) {
    return const Locale('zh');
  }
  return null;
}

/// Display names for the languages this pipeline ships translations for.
const Map<String, String> kShippedLanguageNames = {
  'en': 'English',
  'es': 'Español',
};

/// Localizations lookup that also works in isolated widget tests (which mount
/// a bare MaterialApp without the app's delegates) by falling back to English.
AppLocalizations appL10n(BuildContext context) {
  final localized = Localizations.of<AppLocalizations>(
    context,
    AppLocalizations,
  );
  return localized ?? lookupAppLocalizations(const Locale('en'));
}

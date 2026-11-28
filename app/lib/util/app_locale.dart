import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:hiiko/i18n/app_localizations.dart';

/// The one locale rule for texts built without a `BuildContext` (SOS, push,
/// notifications): the user's chosen language when the app has it, else the
/// phone's language when the app has it, else English.
///
/// Both [chosen] and [device] are matched by language code against
/// [AppLocalizations.supportedLocales], so `ro_RO` resolves to `ro`.
Locale resolveAppLocale(Locale? chosen, Locale device) {
  return _supported(chosen) ?? _supported(device) ?? const Locale('en');
}

Locale? _supported(Locale? locale) {
  if (locale == null) return null;
  final code = locale.languageCode.toLowerCase();
  for (final supported in AppLocalizations.supportedLocales) {
    if (supported.languageCode == code) return supported;
  }
  return null;
}

/// The texts for [locale] under [resolveAppLocale] (English when unsupported).
AppLocalizations l10nFor(Locale locale) =>
    lookupAppLocalizations(resolveAppLocale(locale, const Locale('en')));

/// Whether [locale] is Romanian. Only Romanian gets Romanian-only texts;
/// every other language reads English.
bool isRomanianLocale(Locale locale) =>
    locale.languageCode.toLowerCase() == 'ro';

/// The phone's language.
Locale currentDeviceLocale() => PlatformDispatcher.instance.locale;

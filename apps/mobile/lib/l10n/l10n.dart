import 'dart:ui';

import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../core/constants.dart';
import 'app_localizations.dart';

/// The app's words in the language it is showing. English and French live in
/// `app_en.arb` and `app_fr.arb`, and every text a person sees belongs there.
///
/// Not tied to a screen, because errors, alerts and calls answered on a locked
/// phone need words too. `FamilyLineApp` redraws every screen when it changes.
AppLocalizations get l10n => _l10n;

AppLocalizations _l10n = _load(languageOf(PlatformDispatcher.instance.locales));

/// `fr` for a phone whose first language we have is French, otherwise `en`.
String languageOf(List<Locale> phoneLocales) {
  for (final locale in phoneLocales) {
    if (locale.languageCode == 'fr' || locale.languageCode == 'en') {
      return locale.languageCode;
    }
  }
  return 'en';
}

/// For Flutter's own words, such as the date picker's.
Locale localeFor(String language) =>
    language == 'fr' ? const Locale('fr', 'CA') : const Locale('en', 'US');

void useLanguage(String language) => _l10n = _load(language);

AppLocalizations _load(String language) {
  final locale = localeFor(language);
  initializeDateFormatting();
  Intl.defaultLocale = locale.toString();
  timeago.setLocaleMessages('fr', timeago.FrMessages());
  timeago.setDefaultLocale(language);
  return lookupAppLocalizations(locale);
}

/// Words FamilyLine saved with a chat, always in English because the other
/// person may read another language. Anything a person wrote is left alone.
String savedChatText(String text) => switch (text) {
      '🎤 Voice message' => l10n.voiceMessagePreview,
      '📷 Photo' => l10n.photoPreview,
      '🎬 Video' => l10n.videoPreview,
      'Message' => l10n.message,
      'You' => l10n.you,
      _ => savedMessageText(text),
    };

/// The same for a whole message, where "You" or "Message" is what a person wrote.
String savedMessageText(String text) => switch (text) {
      comingMessage => l10n.comingMessage,
      laterMessage => l10n.laterMessage,
      _ => text,
    };

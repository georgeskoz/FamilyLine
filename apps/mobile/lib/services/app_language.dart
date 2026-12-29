import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';

const _channel = MethodChannel('familyline/language');

/// The language picked in the app on this phone, read before the app starts.
/// Null follows the phone.
final savedLanguageProvider = Provider<String?>((_) => null);

final appLanguageProvider = NotifierProvider<AppLanguage, String>(AppLanguage.new);

/// `en` or `fr`. The phone's language, until someone picks the other one here.
///
/// The phone keeps the choice, not Firestore, because the ringing screen needs
/// it when the app is closed and it applies before anyone signs in. An iPhone
/// treats it as the app's language in the Settings app and starts the app in
/// it, so there [saved] is null.
class AppLanguage extends Notifier<String> {
  bool _picked = false;

  static Future<String?> saved() async {
    try {
      return await _channel.invokeMethod<String>('get').timeout(const Duration(seconds: 2));
    } catch (_) {
      return null; // Not a phone, or it can't say: follow its language.
    }
  }

  @override
  String build() {
    final saved = ref.watch(savedLanguageProvider);
    _picked = saved != null;
    final language = saved ?? languageOf(PlatformDispatcher.instance.locales);
    useLanguage(language);
    return language;
  }

  Future<void> choose(String language) async {
    _picked = true;
    _show(language);
    try {
      await _channel.invokeMethod<void>('set', language);
    } catch (e) {
      // ignore: avoid_print
      print('[AppLanguage] could not keep the choice: $e');
    }
  }

  void followPhone(List<Locale> phoneLocales) {
    if (!_picked) _show(languageOf(phoneLocales));
  }

  void _show(String language) {
    useLanguage(language);
    state = language;
  }
}

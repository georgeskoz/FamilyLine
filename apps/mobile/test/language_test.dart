import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:familyline/app.dart';
import 'package:familyline/core/constants.dart';
import 'package:familyline/l10n/l10n.dart';
import 'package:familyline/models/announcement_event_details.dart';
import 'package:familyline/services/auth_service.dart';
import 'package:familyline/services/callkit_coordinator.dart';
import 'package:familyline/services/notification_service.dart';
import 'package:familyline/providers/call_provider.dart';
import 'package:familyline/providers/doorbell_provider.dart';
import 'package:familyline/services/phone_directory.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Quiet implements CallKitCoordinator, NotificationService {
  @override
  void Function(String)? onShowCall;
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

Map<String, dynamic> _words(String language) =>
    jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync()) as Map<String, dynamic>
      ..removeWhere((key, _) => key.startsWith('@'));

Set<String> _blanks(Object? text) =>
    RegExp(r'\{(\w+)\}').allMatches('$text').map((m) => m[1]!).toSet();

void main() {
  tearDown(() => useLanguage('en'));

  test('follows the first phone language the app has', () {
    expect(languageOf(const [Locale('fr', 'CA')]), 'fr');
    expect(languageOf(const [Locale('fr', 'FR'), Locale('en')]), 'fr');
    expect(languageOf(const [Locale('en', 'CA'), Locale('fr', 'CA')]), 'en');
    expect(languageOf(const [Locale('ar'), Locale('fr')]), 'fr');
    expect(languageOf(const [Locale('ar')]), 'en');
    expect(languageOf(const []), 'en');
  });

  test('every text is in both languages, with the same blanks', () {
    final english = _words('en');
    final french = _words('fr');
    expect(french.keys.toSet(), english.keys.toSet());
    for (final key in english.keys) {
      expect(_blanks(french[key]), _blanks(english[key]), reason: key);
    }
  });

  test('opens the public pages in the same language', () {
    List<String> pages() => [privacyUrl, termsUrl, supportUrl, rulesUrl];
    final english = pages();
    useLanguage('fr');
    final french = pages();
    expect(french, [for (final url in english) url.replaceFirst('$siteUrl/', '$siteUrl/fr/')]);
    for (final url in [...english, ...french]) {
      expect(File('../../site${url.substring(siteUrl.length)}.html').existsSync(), isTrue,
          reason: url);
    }
  });

  test('screens keep no words of their own', () {
    final words = RegExp(
      r'''(?:Text\(|(?:label|labelText|helperText|hintText|tooltip|title|message|fallback|Exception\()\s*:?\s*)\s*['"]([A-Z][^'"]*)''',
    );
    // 'Please add a title' is an example in a comment, and 'ABC123' is a code.
    const names = {'FamilyLine', 'OK', 'English', 'Français', 'ABC123', 'Please add a title'};
    final found = [
      for (final file in Directory('lib').listSync(recursive: true).whereType<File>())
        if (file.path.endsWith('.dart') && !file.path.contains('lib/l10n/'))
          for (final match in words.allMatches(file.readAsStringSync()))
            if (!names.contains(match[1])) '${file.path}: ${match[1]}',
    ];
    expect(found, isEmpty, reason: 'Put these in lib/l10n/app_en.arb and app_fr.arb');
  });

  test('dates and saved previews are in the chosen language', () {
    final day = DateTime(2027, 1, 16).millisecondsSinceEpoch;
    expect(formatAnnouncementDate(day), 'Jan 16, 2027');
    useLanguage('fr');
    expect(formatAnnouncementDate(day), '16 janv. 2027');
    expect(savedChatText('🎤 Voice message'), '🎤 Message vocal');
    expect(savedChatText('Bonjour'), 'Bonjour');
    expect(savedChatText(comingMessage), startsWith('Je ne peux pas'));
    expect(savedMessageText(laterMessage), startsWith('Je ne suis pas'));
    expect(savedMessageText('You'), 'You');
  });

  testWidgets('switching redraws the screen and is kept on the phone', (tester) async {
    const channel = MethodChannel('familyline/language');
    final kept = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'set') kept.add(call.arguments);
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
    );
    final quiet = _Quiet();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((_) => Stream.value(null)),
          currentUserProfileProvider.overrideWith((_) => Stream.value(null)),
          incomingCallsProvider.overrideWith((_) => Stream.value(const [])),
          incomingDoorbellProvider.overrideWithValue(null),
          directoryListingProvider.overrideWith((_) async => null),
          callKitCoordinatorProvider.overrideWithValue(quiet),
          notificationServiceProvider.overrideWithValue(quiet),
        ],
        child: const FamilyLineApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);

    await tester.ensureVisible(find.text('Français'));
    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();
    expect(find.text('Se connecter'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
    expect(kept, ['fr']);

    // The phone changing its own language no longer matters.
    tester.platformDispatcher.localesTestValue = const [Locale('en')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    await tester.pumpAndSettle();
    expect(find.text('Se connecter'), findsOneWidget);
  });
}

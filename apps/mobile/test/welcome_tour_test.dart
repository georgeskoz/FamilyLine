import 'dart:io';

import 'package:familyline/core/router.dart';
import 'package:familyline/l10n/l10n.dart';
import 'package:familyline/screens/auth/login_screen.dart';
import 'package:familyline/screens/auth/signup_screen.dart';
import 'package:familyline/screens/welcome/welcome_tour_screen.dart';
import 'package:familyline/services/auth_service.dart';
import 'package:familyline/services/welcome_tour.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _User extends Fake implements User {
  @override
  String get uid => 'sam';
}

const _paths = MethodChannel('plugins.flutter.io/path_provider');
late Directory _phone;

Future<ProviderContainer> _open(
  WidgetTester tester, {
  bool seen = false,
  Stream<User?>? auth,
}) async {
  final container = ProviderContainer(
    overrides: [
      tourSeenAtStartProvider.overrideWithValue(seen),
      authStateProvider.overrideWith((_) => auth ?? Stream.value(null)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: Consumer(
        builder: (_, ref, __) => MaterialApp.router(routerConfig: ref.watch(routerProvider)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUp(() {
    _phone = Directory.systemTemp.createTempSync('tour');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_paths, (_) async => _phone.path);
  });
  tearDown(() {
    useLanguage('en');
    _phone.deleteSync(recursive: true);
  });

  testWidgets('greets a new person, and leads to sign-up and back to sign-in', (tester) async {
    final container = await _open(tester);
    expect(find.text('Your family, all in one place'), findsOneWidget);

    await tester.tap(find.text('See how it works'));
    await tester.pumpAndSettle();
    expect(find.text('One code brings everyone in'), findsOneWidget);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Your family, all in one place'), findsOneWidget);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Your photos stay in the family'), findsOneWidget);
    expect(container.read(welcomeTourProvider), isFalse);

    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    expect(find.byType(SignupScreen), findsOneWidget);
    expect(container.read(welcomeTourProvider), isTrue);
    await tester.ensureVisible(find.text('Already have an account? Sign in'));
    await tester.tap(find.text('Already have an account? Sign in'));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('is not shown again', (tester) async {
    await _open(tester, seen: true);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('waits until the phone knows whether someone is signed in', (tester) async {
    await _open(tester, auth: const Stream.empty());
    expect(find.byType(WelcomeTourScreen), findsNothing);
  });

  test('the phone remembers it, also for someone who just signs in', () async {
    expect(await WelcomeTour.seen(), isFalse);
    final container = ProviderContainer(
      overrides: [
        tourSeenAtStartProvider.overrideWithValue(false),
        authStateProvider.overrideWith((_) => Stream.value(_User())),
      ],
    );
    addTearDown(container.dispose);
    container.listen(welcomeTourProvider, (_, __) {});
    await container.read(authStateProvider.future);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(container.read(welcomeTourProvider), isTrue);
    expect(await WelcomeTour.seen(), isTrue);
  });

  for (final (name, size, scale) in const [
    ('small phone', Size(320, 568), 1.0),
    ('phone with large text', Size(390, 844), 2.0),
    ('tablet', Size(1032, 1376), 1.0),
  ]) {
    testWidgets('fits a $name in both languages', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final language in ['en', 'fr']) {
        useLanguage(language);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          ProviderScope(
            overrides: [authStateProvider.overrideWith((_) => Stream.value(null))],
            child: const MaterialApp(home: WelcomeTourScreen()),
          ),
        );
        await tester.pumpAndSettle();
        for (var page = 1; page < 7; page++) {
          await tester.tap(find.text(page == 1 ? l10n.seeHowItWorks : l10n.next));
          await tester.pumpAndSettle();
        }
        expect(find.text(l10n.iAlreadyHaveAnAccount), findsOneWidget);
      }
    });
  }
}

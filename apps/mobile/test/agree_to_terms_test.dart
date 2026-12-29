import 'package:familyline/core/constants.dart';
import 'package:familyline/core/router.dart';
import 'package:familyline/models/user_model.dart';
import 'package:familyline/providers/chat_provider.dart';
import 'package:familyline/screens/auth/signup_screen.dart';
import 'package:familyline/services/auth_service.dart';
import 'package:familyline/services/firestore_service.dart';
import 'package:familyline/widgets/date_of_birth_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Firestore extends Fake implements FirestoreService {
  String? agreed;

  @override
  Future<void> acceptTerms(String uid) async => agreed = uid;
}

class _Auth extends Fake implements AuthService {
  int signUps = 0;

  @override
  Future<UserModel> signUpWithEmail({
    required String email,
    required String password,
    required String displayName,
    String phone = '',
    String dateOfBirth = '',
  }) async {
    signUps++;
    throw Exception('stop here');
  }
}

UserModel _profile(String? terms) =>
    UserModel.fromFirestore({'displayName': 'Sam', 'acceptedTerms': terms}, 'sam');

Future<_Firestore> _openApp(WidgetTester tester, String? terms) async {
  final firestore = _Firestore();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      firestoreServiceProvider.overrideWithValue(firestore),
      unreadChatCountProvider.overrideWithValue(0),
      currentUserProfileProvider.overrideWith((_) => Stream.value(_profile(terms))),
    ],
    child: const MaterialApp(home: AppShell(currentIndex: 0, child: Text('The app'))),
  ));
  await tester.pumpAndSettle();
  return firestore;
}

void main() {
  for (final terms in [null, '2020-01-01']) {
    testWidgets('someone who agreed to ${terms ?? 'nothing'} is asked first', (tester) async {
      final firestore = await _openApp(tester, terms);
      expect(find.text('The app'), findsNothing);

      await tester.tap(find.text('Continue'));
      expect(firestore.agreed, isNull);

      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await tester.pump();
      expect(firestore.agreed, 'sam');
    });
  }

  testWidgets('someone who agreed to these terms goes straight in', (tester) async {
    await _openApp(tester, termsVersion);
    expect(find.text('The app'), findsOneWidget);
  });

  test('the agreement is saved with a new profile', () {
    expect(_profile(termsVersion).toFirestore(), containsPair('acceptedTerms', termsVersion));
    expect(_profile(null).toFirestore().keys, isNot(contains('acceptedTermsAt')));
  });

  testWidgets('no account is made until the box is ticked', (tester) async {
    tester.view.physicalSize = const Size(1200, 3600);
    addTearDown(tester.view.reset);
    final auth = _Auth();
    await tester.pumpWidget(ProviderScope(
      overrides: [authServiceProvider.overrideWithValue(auth)],
      child: const MaterialApp(home: SignupScreen()),
    ));
    await tester.enterText(find.widgetWithText(TextField, 'Your name'), 'Sam');
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'sam@example.com');
    await tester.enterText(find.byType(TextField).at(2), 'a long password');
    final date = tester.widget<DateOfBirthField>(find.byType(DateOfBirthField));
    date.onChanged('1980-01-01');
    await tester.pump();

    await tester.tap(find.widgetWithText(ElevatedButton, 'Create account'));
    await tester.pump();
    expect(find.text('Please tick the box to agree to the terms.'), findsOneWidget);
    expect(auth.signUps, 0);

    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Create account'));
    await tester.pump();
    expect(auth.signUps, 1);
  });
}

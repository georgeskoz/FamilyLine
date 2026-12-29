import 'dart:async';

import 'package:familyline/core/content_filter.dart';
import 'package:familyline/models/report_model.dart';
import 'package:familyline/models/user_model.dart';
import 'package:familyline/screens/auth/login_screen.dart';
import 'package:familyline/screens/settings/delete_account_screen.dart';
import 'package:familyline/services/auth_service.dart';
import 'package:familyline/services/callkit_coordinator.dart';
import 'package:familyline/services/firestore_service.dart';
import 'package:familyline/widgets/safety_actions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _User extends Fake implements User {
  @override
  String get uid => 'me';
}

class _Firestore extends Fake implements FirestoreService {
  final calls = <String>[];

  @override
  Future<void> sendReport({
    required String reporterUid,
    required ReportTarget target,
    required ReportReason reason,
    String note = '',
  }) async =>
      calls.add('report ${target.type.name} ${target.id} ${reason.name} $note');

  @override
  Future<void> blockPerson(String uid, String otherUid, String name) async =>
      calls.add('block $otherUid $name');

  @override
  Future<void> unblockPerson(String uid, String otherUid) async => calls.add('unblock $otherUid');
}

class _Auth extends Fake implements AuthService {
  _Auth({this.hasPassword = true, this.error});

  @override
  final bool hasPassword;
  final Object? error;
  final deletedWith = <String?>[];

  @override
  Future<void> deleteAccount({String? password}) async {
    deletedWith.add(password);
    if (error case final error?) throw error;
  }
}

class _CallKit extends Fake implements CallKitCoordinator {
  @override
  Future<void> unregister() async {}
}

const _moment = ReportTarget(
  type: ReportType.moment,
  id: 'm1',
  personUid: 'sam',
  personName: 'Sam',
);

Future<_Firestore> _openMenu(
  WidgetTester tester, {
  ReportTarget target = _moment,
  Map<String, String> blocked = const {},
  VoidCallback? onDone,
}) async {
  final firestore = _Firestore();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authStateProvider.overrideWith((_) => Stream.value(_User())),
      currentUserProfileProvider.overrideWith(
        (_) => Stream.value(UserModel.fromFirestore({'blockedPeople': blocked}, 'me')),
      ),
      firestoreServiceProvider.overrideWithValue(firestore),
    ],
    child: MaterialApp(
      home: Scaffold(body: SafetyMenu(target: target, onDone: onDone)),
    ),
  ));
  await tester.pumpAndSettle();
  final menu = find.byTooltip('Report or block');
  if (menu.evaluate().isNotEmpty) {
    await tester.tap(menu);
    await tester.pumpAndSettle();
  }
  return firestore;
}

Future<void> _openDelete(WidgetTester tester, _Auth auth) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authServiceProvider.overrideWithValue(auth),
      callKitCoordinatorProvider.overrideWithValue(_CallKit()),
    ],
    child: const MaterialApp(home: DeleteAccountScreen()),
  ));
}

Future<void> _tapDelete(WidgetTester tester) async {
  final button = find.widgetWithText(ElevatedButton, 'Delete my account');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  test('offensive text is refused and ordinary family talk is not', () {
    for (final text in ['send nudes', 'I’ll kill you', 'KYS', 'va-t-en, sale arabe']) {
      expect(isOffensiveText(text), isTrue, reason: text);
    }
    for (final text in [
      'This curry is spicy',
      'I could kill for a coffee',
      'Damn, we missed the bus',
      'The dress is chinked with gold',
      'Skype me later',
    ]) {
      expect(isOffensiveText(text), isFalse, reason: text);
    }
    expect(() => refuseOffensiveText(['fine', 'send nudes']), throwsException);
  });

  testWidgets('something shared can be reported with a reason', (tester) async {
    var hidden = false;
    final firestore = await _openMenu(tester, onDone: () => hidden = true);
    await tester.tap(find.text('Report'));
    await tester.pumpAndSettle();

    final send = find.widgetWithText(ElevatedButton, 'Send report');
    expect(tester.widget<ElevatedButton>(send).onPressed, isNull);
    await tester.tap(find.text('Nudity or sexual content'));
    await tester.enterText(find.byType(TextField), 'Please check');
    await tester.pumpAndSettle();
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(firestore.calls, ['report moment m1 sexual Please check']);
    expect(hidden, isTrue);
  });

  testWidgets('someone can be blocked and unblocked', (tester) async {
    var firestore = await _openMenu(tester);
    await tester.tap(find.text('Block Sam'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Block'));
    await tester.pumpAndSettle();
    expect(firestore.calls, ['block sam Sam']);

    await tester.pumpWidget(const SizedBox());
    firestore = await _openMenu(tester, blocked: {'sam': 'Sam'});
    await tester.tap(find.text('Unblock Sam'));
    await tester.pumpAndSettle();
    expect(firestore.calls, ['unblock sam']);
  });

  testWidgets('there is nothing to report on your own things', (tester) async {
    await _openMenu(
      tester,
      target: const ReportTarget(
        type: ReportType.moment,
        id: 'm2',
        personUid: 'me',
        personName: 'Me',
      ),
    );
    expect(find.byTooltip('Report or block'), findsNothing);
  });

  testWidgets('deleting an account needs the password and a second yes', (tester) async {
    final auth = _Auth();
    await _openDelete(tester, auth);
    await _tapDelete(tester);
    expect(find.text('Please enter your password.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'secret');
    await _tapDelete(tester);
    await tester.tap(find.text('Keep it'));
    await tester.pumpAndSettle();
    expect(auth.deletedWith, isEmpty);

    await _tapDelete(tester);
    await tester.tap(find.text('Delete'));
    await tester.pump();
    expect(auth.deletedWith, ['secret']);
  });

  testWidgets('without a password, an old sign-in must be renewed first', (tester) async {
    final auth = _Auth(
      hasPassword: false,
      error: FirebaseAuthException(code: 'requires-recent-login'),
    );
    await _openDelete(tester, auth);
    expect(find.byType(TextField), findsNothing);
    await _tapDelete(tester);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sign in again'), findsOneWidget);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('${platform.name} does not offer Google, which is not set up', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      await tester.pumpWidget(const ProviderScope(child: MaterialApp(home: LoginScreen())));
      expect(find.text('Continue with Google'), findsNothing);
      expect(find.text('Terms'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });
  }
}

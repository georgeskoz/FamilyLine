import 'package:familyline/models/family_group_model.dart';
import 'package:familyline/models/family_member_model.dart';
import 'package:familyline/providers/groups_provider.dart';
import 'package:familyline/screens/dashboard/widgets/group_action_sheets.dart';
import 'package:familyline/services/auth_service.dart';
import 'package:familyline/services/firestore_service.dart';
import 'package:familyline/services/phone_contacts.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

FamilyMemberModel _relative(String uid, String name, String? phone, {String groupId = 'g1'}) =>
    FamilyMemberModel(
      id: '${uid}__$groupId',
      groupId: groupId,
      uid: uid,
      displayName: name,
      relationship: Relationship.sibling,
      phone: phone,
    );

class _FakeFirestore implements FirestoreService {
  _FakeFirestore(this.rosters);

  final Map<String, List<FamilyMemberModel>> rosters;

  @override
  Stream<List<FamilyMemberModel>> watchMembers(String groupId) {
    final roster = rosters[groupId];
    return roster == null ? Stream.error(Exception('offline')) : Stream.value(roster);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

FamilyGroupModel _group(String id, String code) => FamilyGroupModel(
      id: id,
      name: 'Haddad Family',
      adminUid: 'me',
      memberUids: const ['me'],
      inviteCode: code,
      createdAt: 0,
    );

Future<void> _openSheet(
  WidgetTester tester, {
  required PickPhoneContact pick,
  required Map<String, List<FamilyMemberModel>> rosters,
}) async {
  final router = GoRouter(routes: [
    GoRoute(
      path: '/',
      builder: (_, __) => Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showInviteFamilySheet(
              context,
              groupName: 'Haddad Family',
              inviteCode: 'ABC234',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
    GoRoute(
      path: '/conversation/:uid',
      builder: (_, state) => Text(
        'chat ${state.pathParameters['uid']} in ${state.uri.queryParameters['groupId']}',
      ),
    ),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authStateProvider.overrideWith((_) => Stream.value(null)),
      userGroupsProvider.overrideWith((_) => Stream.value([_group('g2', 'XYZ789'), _group('g1', 'ABC234')])),
      firestoreServiceProvider.overrideWithValue(_FakeFirestore(rosters)),
      pickPhoneContactProvider.overrideWithValue(pick),
    ],
    child: Consumer(
      builder: (_, ref, __) {
        ref.watch(userGroupsProvider);
        return MaterialApp.router(routerConfig: router);
      },
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Choose from my contacts'));
  await tester.pumpAndSettle();
}

void main() {
  test('the same phone is recognised however the number was saved', () {
    expect(isSamePhone('+961 3 123 456', '03 123 456'), isTrue);
    expect(isSamePhone('+1 (514) 555-0142', '514-555-0142'), isTrue);
    expect(isSamePhone('0044 20 7946 0958', '+44 (0)20 7946 0958'), isTrue);
  });

  test('different or unusable numbers are not taken for the same phone', () {
    expect(isSamePhone('+1 514 555 0142', '+1 514 555 0143'), isFalse);
    expect(isSamePhone('+961 3 123 456', '+1 961 3123456'), isFalse);
    expect(isSamePhone('', ''), isFalse);
    expect(isSamePhone('911', '+1 514 555 0911'), isFalse);
  });

  test('an invite says where to get the app and which code to type', () {
    final message = inviteMessage('Haddad Family', 'ABC234');
    expect(message, contains('https://testflight.apple.com/join/SaKfyFZH'));
    expect(message, contains('ABC234'));
  });

  test('the text is addressed and filled in for each kind of phone', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(
      textMessageUri('Your code & more', number: '+1 (514) 555-0142').toString(),
      'sms:+15145550142&body=Your%20code%20%26%20more',
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(textMessageUri('Hi', number: '03 123').toString(), 'sms:03123?body=Hi');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a contact in another of my families can be messaged there', (tester) async {
    await _openSheet(
      tester,
      pick: () async => const PhoneContact(name: 'Samir', numbers: ['514-555-0142']),
      rosters: {
        'g1': [_relative('nadia', 'Nadia Haddad', null)],
        'g2': [_relative('samir', 'Samir Haddad', '+15145550142', groupId: 'g2')],
      },
    );
    expect(find.text('Already on FamilyLine'), findsOneWidget);

    await tester.tap(find.text('Message'));
    await tester.pumpAndSettle();
    expect(find.text('chat samir in g2'), findsOneWidget);
  });

  testWidgets('someone in another of my families can still be invited to this one', (tester) async {
    final samir = _relative('samir', 'Samir Haddad', '+15145550142', groupId: 'g2');
    await _openSheet(
      tester,
      pick: () async => const PhoneContact(name: 'Samir', numbers: ['514-555-0142']),
      rosters: {'g1': [], 'g2': [samir]},
    );
    await tester.tap(find.text('Invite them to Haddad Family'));
    await tester.pumpAndSettle();
    expect(find.text('Text 514-555-0142'), findsOneWidget);
  });

  testWidgets('someone already in this family is not invited again', (tester) async {
    await _openSheet(
      tester,
      pick: () async => const PhoneContact(name: 'Samir', numbers: ['514-555-0142']),
      rosters: {
        'g1': [_relative('samir', 'Samir Haddad', '+15145550142')],
        'g2': [_relative('samir', 'Samir Haddad', '+15145550142', groupId: 'g2')],
      },
    );
    expect(find.text('Already on FamilyLine'), findsOneWidget);
    expect(find.text('Invite them to Haddad Family'), findsNothing);
  });

  testWidgets('anyone else is offered an invite to each of their numbers', (tester) async {
    await _openSheet(
      tester,
      pick: () async => const PhoneContact(name: 'Maria', numbers: ['555-0100', '555-0101']),
      rosters: const {}, // Families that fail to load don't block the invite.
    );
    expect(find.text('Invite Maria'), findsOneWidget);
    expect(find.text('Text 555-0100'), findsOneWidget);
    expect(find.text('Text 555-0101'), findsOneWidget);
  });

  testWidgets('closing the contact list, or failing to open it, keeps the code', (tester) async {
    var fail = false;
    await _openSheet(
      tester,
      pick: () async => fail ? throw Exception('no picker') : null,
      rosters: const {},
    );
    expect(find.text('ABC234'), findsOneWidget);

    fail = true;
    await tester.tap(find.text('Choose from my contacts'));
    await tester.pumpAndSettle();
    expect(find.textContaining('couldn’t open your contacts'), findsOneWidget);
    expect(find.text('ABC234'), findsOneWidget);
  });
}

import 'package:familyline/l10n/l10n.dart';
import 'package:familyline/models/conversation_model.dart';
import 'package:familyline/models/doorbell_event_model.dart';
import 'package:familyline/models/family_group_model.dart';
import 'package:familyline/models/family_member_model.dart';
import 'package:familyline/providers/chat_provider.dart';
import 'package:familyline/providers/doorbell_provider.dart';
import 'package:familyline/providers/groups_provider.dart';
import 'package:familyline/providers/members_provider.dart';
import 'package:familyline/providers/safety_provider.dart';
import 'package:familyline/screens/dashboard/dashboard_screen.dart';
import 'package:familyline/screens/dashboard/widgets/connect_requests_inbox.dart';
import 'package:familyline/screens/dashboard/widgets/member_tile.dart';
import 'package:familyline/services/auth_service.dart';
import 'package:familyline/services/firestore_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _User extends Fake implements User {
  @override
  String get uid => 'me';
}

class _Service extends Fake implements FirestoreService {
  @override
  dynamic noSuchMethod(Invocation invocation) => const Stream<Never>.empty();
}

FamilyMemberModel _person(String uid, String name, Relationship rel, {bool pending = false}) =>
    FamilyMemberModel(
      id: uid,
      groupId: 'g',
      uid: uid,
      displayName: name,
      relationship: rel,
      relationshipPending: pending,
    );

final _family = [
  _person('me', 'Emma Bennett', Relationship.daughter),
  _person('rose', 'Rose Bennett', Relationship.mother),
  _person('marcus', 'Marcus Alexander Reid-Bennett', Relationship.brotherInLaw),
  _person('zoe', 'Zoe Park', Relationship.other, pending: true),
];

Widget _home({List<FamilyMemberModel>? members, DoorbellEventModel? bell}) => ProviderScope(
      overrides: [
        authStateProvider.overrideWith((_) => Stream.value(_User())),
        firestoreServiceProvider.overrideWithValue(_Service()),
        blockedUidsProvider.overrideWithValue(const {}),
        userGroupsProvider.overrideWith((_) => Stream.value([
              const FamilyGroupModel(
                id: 'g',
                name: 'The Bennetts',
                adminUid: 'me',
                memberUids: ['me', 'rose', 'marcus', 'zoe'],
                inviteCode: 'ROSE70',
                createdAt: 0,
              ),
            ])),
        groupMembersProvider.overrideWith((_) => Stream.value(members ?? _family)),
        doorbellEventsProvider.overrideWithValue(const AsyncData([])),
        myDoorbellProvider.overrideWithValue(bell),
        conversationsProvider.overrideWith((_) => Stream.value([
              ConversationModel.fromFirestore(const {
                'participantUids': ['me', 'rose'],
                'unreadCounts': {'me': 2},
              }, 'me_rose'),
            ])),
      ],
      child: const MaterialApp(home: DashboardScreen()),
    );

void main() {
  tearDown(() => useLanguage('en'));

  void screen(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('shows everyone else, how they are related and who wrote', (tester) async {
    screen(tester, const Size(390, 1400));
    await tester.pumpWidget(_home());
    await tester.pumpAndSettle();

    expect(find.byType(MemberTile), findsNWidgets(3));
    expect(find.text('Emma Bennett'), findsNothing);
    expect(find.text('Mother'), findsOneWidget);
    expect(find.text('Brother-in-law'), findsOneWidget);
    expect(find.text('2 new messages'), findsOneWidget);
    expect(find.text('New members'), findsOneWidget);
    expect(find.byTooltip('Call Rose Bennett'), findsOneWidget);
    expect(find.byType(ConnectRequestsInbox), findsOneWidget);
  });

  testWidgets('a tap on a photo offers a call, a video call and a message', (tester) async {
    screen(tester, const Size(390, 1400));
    await tester.pumpWidget(_home());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rose Bennett'));
    await tester.pumpAndSettle();
    for (final label in ['Call', 'Video', 'Message']) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('calling everyone asks for voice or video first', (tester) async {
    screen(tester, const Size(390, 1400));
    await tester.pumpWidget(_home());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Call everyone'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Calls each person in turn'), findsOneWidget);
    expect(find.text('Video'), findsOneWidget);
  });

  testWidgets('a ringing bell can be stopped', (tester) async {
    await tester.pumpWidget(_home(
      bell: DoorbellEventModel(
        id: 'bell',
        groupId: 'g',
        groupName: 'The Bennetts',
        ringerUid: 'me',
        ringerName: 'Emma',
        createdAt: DateTime.now().millisecondsSinceEpoch,
        status: DoorbellStatus.ringing,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Ring doorbell'), findsNothing);
    expect(find.text('Stop'), findsOneWidget);
    expect(find.text('Waiting for someone to answer…'), findsOneWidget);
  });

  testWidgets('someone alone is invited to add people, not to call them', (tester) async {
    await tester.pumpWidget(_home(members: [_family.first]));
    await tester.pumpAndSettle();
    expect(find.text('Call everyone'), findsNothing);
    expect(find.text('Ring doorbell'), findsOneWidget);
    expect(find.text('Invite someone'), findsOneWidget);
  });

  for (final language in ['en', 'fr']) {
    testWidgets('fits a small phone with large text ($language)', (tester) async {
      useLanguage(language);
      screen(tester, const Size(320, 2400));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(_home());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Rose Bennett'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}

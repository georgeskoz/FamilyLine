import 'package:familyline/models/family_group_model.dart';
import 'package:familyline/models/family_member_model.dart';
import 'package:familyline/providers/groups_provider.dart';
import 'package:familyline/providers/members_provider.dart';
import 'package:familyline/screens/settings/family_people_screen.dart';
import 'package:familyline/services/auth_service.dart';
import 'package:familyline/services/firestore_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeUser extends Fake implements User {
  _FakeUser(this.uid);

  @override
  final String uid;
}

class _FakeService extends Fake implements FirestoreService {
  _FakeService(this.people);

  final List<FamilyMemberModel> people;
  final calls = <String>[];

  @override
  Future<List<FamilyMemberModel>> fetchMembers(FamilyGroupModel group) async => people;

  @override
  Future<void> transferFamilyAdmin({
    required String groupId,
    required String adminUid,
    required String newAdminUid,
  }) async =>
      calls.add('admin $newAdminUid');

  @override
  Future<void> removeFamilyMember({
    required String groupId,
    required String adminUid,
    required String memberUid,
  }) async =>
      calls.add('remove $memberUid');

  @override
  Future<void> leaveFamilyGroup({
    required FamilyGroupModel group,
    required String uid,
    String? newAdminUid,
  }) async =>
      calls.add('leave $uid, new admin $newAdminUid');
}

FamilyMemberModel _person(String uid, String name) => FamilyMemberModel(
      id: uid,
      groupId: 'g',
      uid: uid,
      displayName: name,
      relationship: Relationship.cousin,
    );

Future<_FakeService> _open(
  WidgetTester tester, {
  required String as,
  List<FamilyMemberModel>? people,
}) async {
  final everyone = people ?? [_person('ann', 'Ann'), _person('bob', 'Bob'), _person('cy', 'Cy')];
  final service = _FakeService(everyone);
  final group = FamilyGroupModel(
    id: 'g',
    name: 'Haddad family',
    adminUid: 'ann',
    memberUids: [for (final p in everyone) p.uid],
    inviteCode: 'ABC234',
    createdAt: 0,
  );
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authStateProvider.overrideWith((_) => Stream.value(_FakeUser(as))),
      firestoreServiceProvider.overrideWithValue(service),
      userGroupsProvider.overrideWith((_) => Stream.value([group])),
      familyPeopleProvider.overrideWith((_, __) => Stream.value(everyone)),
    ],
    child: const MaterialApp(home: FamilyPeopleScreen(groupId: 'g')),
  ));
  await tester.pumpAndSettle();
  return service;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('only the admin manages people, and anyone can report or block', (tester) async {
    await _open(tester, as: 'bob');
    expect(find.text('Family admin'), findsOneWidget);
    expect(find.byTooltip('Choices for Bob'), findsNothing);
    await _tap(tester, find.byTooltip('Choices for Ann'));
    expect(find.text('Report'), findsOneWidget);
    expect(find.text('Block'), findsOneWidget);
    expect(find.text('Remove from family'), findsNothing);
    expect(find.text('Make family admin'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await _open(tester, as: 'ann');
    expect(find.byTooltip('Choices for Ann'), findsNothing);
    expect(find.byType(PopupMenuButton<void>), findsNWidgets(2));
  });

  testWidgets('removing and handing over happen only after a yes', (tester) async {
    final service = await _open(tester, as: 'ann');
    await _tap(tester, find.byTooltip('Choices for Bob'));
    await _tap(tester, find.text('Remove from family'));
    await _tap(tester, find.text('Cancel'));
    expect(service.calls, isEmpty);

    await _tap(tester, find.byTooltip('Choices for Bob'));
    await _tap(tester, find.text('Remove from family'));
    await _tap(tester, find.text('Remove'));
    await _tap(tester, find.byTooltip('Choices for Cy'));
    await _tap(tester, find.text('Make family admin'));
    await _tap(tester, find.text('Make admin'));
    expect(service.calls, ['remove bob', 'admin cy']);
  });

  testWidgets('a member can leave without choosing anyone', (tester) async {
    final service = await _open(tester, as: 'bob');
    await _tap(tester, find.text('Leave this family'));
    await _tap(tester, find.text('Leave'));
    expect(service.calls, ['leave bob, new admin null']);
  });

  testWidgets('an admin must choose who takes over before leaving', (tester) async {
    final service = await _open(tester, as: 'ann');
    await _tap(tester, find.text('Leave this family'));
    expect(find.text('Who should be the new admin?'), findsOneWidget);
    await _tap(tester, find.text('Cy').last);
    expect(service.calls, isEmpty);
    await _tap(tester, find.text('Leave'));
    expect(service.calls, ['leave ann, new admin cy']);
  });

  testWidgets('the last person is told the family will close', (tester) async {
    final service = await _open(tester, as: 'ann', people: [_person('ann', 'Ann')]);
    await _tap(tester, find.text('Leave this family'));
    expect(find.text('Leave and close Haddad family?'), findsOneWidget);
    await _tap(tester, find.text('Leave and close'));
    expect(service.calls, ['leave ann, new admin null']);
  });
}

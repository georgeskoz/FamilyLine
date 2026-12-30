import 'dart:async';

import 'package:familyline/core/try_again.dart';
import 'package:familyline/models/call_session_model.dart';
import 'package:familyline/models/doorbell_event_model.dart';
import 'package:familyline/models/family_group_model.dart';
import 'package:familyline/models/family_member_model.dart';
import 'package:familyline/providers/call_provider.dart';
import 'package:familyline/providers/doorbell_provider.dart';
import 'package:familyline/providers/groups_provider.dart';
import 'package:familyline/providers/members_provider.dart';
import 'package:familyline/providers/safety_provider.dart';
import 'package:familyline/services/auth_service.dart';
import 'package:familyline/services/firestore_service.dart';
import 'package:familyline/services/webrtc_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _User extends Fake implements User {
  @override
  String get uid => 'me';
  @override
  String? get displayName => 'Me';
}

class _WebRtc extends Fake implements WebRtcService {
  @override
  Future<void> registerParticipants(String callId, List<String> uids) async {}
}

class _Service extends Fake implements FirestoreService {
  final called = <String>[];
  int listens = 0;
  Set<String> refused = {'bob'};

  @override
  Stream<List<DoorbellEventModel>> watchDoorbellEvents(String groupId) => Stream.value([
        if (groupId == 'second')
          DoorbellEventModel(
            id: 'bell',
            groupId: groupId,
            groupName: 'Second',
            ringerUid: 'ann',
            ringerName: 'Ann',
            createdAt: DateTime.now().millisecondsSinceEpoch,
            status: DoorbellStatus.ringing,
          ),
      ]);

  @override
  Stream<List<CallSessionModel>> watchIncomingCalls(String uid) =>
      ++listens == 1 ? Stream.error('lost') : Stream.value(const []);

  @override
  Future<String> createCallSession(CallSessionModel session) async {
    called.add(session.receiverUid!);
    if (refused.contains(session.receiverUid)) throw Exception('refused');
    return session.id;
  }
}

FamilyGroupModel _family(String id) => FamilyGroupModel(
      id: id,
      name: id,
      adminUid: 'me',
      memberUids: const ['me'],
      inviteCode: 'ABC234',
      createdAt: 0,
    );

FamilyMemberModel _person(String uid) => FamilyMemberModel(
      id: uid,
      groupId: 'first',
      uid: uid,
      displayName: uid,
      relationship: Relationship.cousin,
    );

void main() {
  late _Service service;
  late ProviderContainer container;

  setUp(() {
    service = _Service();
    container = ProviderContainer(overrides: [
      authStateProvider.overrideWith((_) => Stream.value(_User())),
      firestoreServiceProvider.overrideWithValue(service),
      webRtcServiceProvider.overrideWithValue(_WebRtc()),
      blockedUidsProvider.overrideWithValue(const {}),
      userGroupsProvider
          .overrideWith((_) => Stream.value([_family('first'), _family('second')])),
      groupMembersProvider
          .overrideWith((_) => Stream.value([_person('bob'), _person('ghada')])),
    ]);
    addTearDown(container.dispose);
  });

  test('the bell rings for a family that is not showing on Home', () async {
    container.listen(incomingDoorbellProvider, (_, __) {});
    await pumpEventQueue();
    expect(container.read(selectedGroupProvider)?.id, 'first');
    expect(container.read(incomingDoorbellProvider)?.id, 'bell');
  });

  test('calling everyone goes on when one person cannot be called', () async {
    container.listen(groupMembersProvider, (_, __) {});
    container.listen(selectedGroupProvider, (_, __) {});
    container.listen(authStateProvider, (_, __) {});
    await pumpEventQueue();
    final queue = container.read(callQueueProvider.notifier);
    await queue.startFamilyCall(CallType.voice);
    expect(service.called, ['bob', 'ghada']);
    final state = container.read(callQueueProvider);
    expect(state.currentMember?.uid, 'ghada');
    expect(state.statuses['bob'], CallQueueMemberStatus.skipped);
  });

  test('calling everyone says so when nobody can be called', () async {
    service.refused = {'bob', 'ghada'};
    container.listen(groupMembersProvider, (_, __) {});
    container.listen(selectedGroupProvider, (_, __) {});
    container.listen(authStateProvider, (_, __) {});
    await pumpEventQueue();
    final queue = container.read(callQueueProvider.notifier);
    await expectLater(queue.startFamilyCall(CallType.voice), throwsException);
    expect(container.read(callQueueProvider).isActive, isFalse);
  });

  testWidgets('listens for calls again after an error', (tester) async {
    container.listen(incomingCallsProvider, (_, __) {}, onError: (_, __) {});
    const moment = Duration(milliseconds: 10);
    for (var i = 0; i < 5; i++) {
      await tester.pump(moment);
    }
    expect(container.read(incomingCallsProvider).hasError, isTrue);
    await tester.pump(tryAgainDelay);
    for (var i = 0; i < 5; i++) {
      await tester.pump(moment);
    }
    expect(service.listens, greaterThan(1));
    expect(container.read(incomingCallsProvider).hasError, isFalse);
    container.dispose();
  });
}

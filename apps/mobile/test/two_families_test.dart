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
  @override
  Future<void> removeSignals(String callId) async {}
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

  final sessions = <String, CallSessionModel>{};
  final _changes = <String, StreamController<CallSessionModel?>>{};
  final closed = <String, String>{};
  Completer<void>? slow;

  @override
  Stream<CallSessionModel?> watchCallSession(String callId) =>
      (_changes[callId] = StreamController()).stream;

  /// The other phone answers or declines.
  void change(String uid, CallSessionStatus status) {
    final session = sessions[uid]!;
    _changes[session.id]!.add(
      CallSessionModel.fromFirestore({...session.toFirestore(), 'status': status.name}, session.id),
    );
  }

  @override
  Future<void> updateCallSession(String callId, Map<String, dynamic> patch) async =>
      closed[callId] = patch['status'] as String;

  @override
  Future<String> createCallSession(CallSessionModel session) async {
    called.add(session.receiverUid!);
    await slow?.future;
    if (refused.contains(session.receiverUid)) throw Exception('refused');
    sessions[session.receiverUid!] = session;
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

  Future<CallQueueNotifier> ready() async {
    container.listen(groupMembersProvider, (_, __) {});
    container.listen(selectedGroupProvider, (_, __) {});
    container.listen(authStateProvider, (_, __) {});
    await pumpEventQueue();
    return container.read(callQueueProvider.notifier);
  }

  test('calling everyone rings all phones, even if one person cannot be called', () async {
    await (await ready()).startFamilyCall(CallType.voice);
    await pumpEventQueue();
    expect(service.called, ['bob', 'ghada']);
    final state = container.read(callQueueProvider);
    expect(state.isActive, isTrue);
    expect(state.currentCallId, isNull);
    expect(state.statuses['bob'], CallQueueMemberStatus.skipped);
    expect(state.statuses['ghada'], CallQueueMemberStatus.calling);
  });

  test('the first to answer gets the call and the others stop ringing', () async {
    service.refused = {};
    await (await ready()).startFamilyCall(CallType.voice);
    await pumpEventQueue();
    service.change('ghada', CallSessionStatus.active);
    await pumpEventQueue();
    final state = container.read(callQueueProvider);
    expect(state.currentMember?.uid, 'ghada');
    expect(state.currentCallId, service.sessions['ghada']!.id);
    expect(service.closed, {service.sessions['bob']!.id: 'skipped'});
    service.change('bob', CallSessionStatus.active);
    await pumpEventQueue();
    expect(container.read(callQueueProvider).currentMember?.uid, 'ghada');
  });

  test('one person declining leaves the others ringing', () async {
    service.refused = {};
    await (await ready()).startFamilyCall(CallType.voice);
    await pumpEventQueue();
    service.change('bob', CallSessionStatus.ended);
    await pumpEventQueue();
    expect(container.read(callQueueProvider).isActive, isTrue);
    service.change('ghada', CallSessionStatus.ended);
    await pumpEventQueue();
    expect(container.read(callQueueProvider).isComplete, isTrue);
  });

  test('stopping silences every phone, also one that was about to ring', () async {
    service.refused = {};
    service.slow = Completer();
    final queue = await ready();
    unawaited(queue.startFamilyCall(CallType.voice));
    await pumpEventQueue();
    queue.stopCalling();
    service.slow!.complete();
    await pumpEventQueue();
    expect(service.closed.length, 2);
    expect(container.read(callQueueProvider).isComplete, isTrue);
  });

  test('calling everyone says so when nobody can be called', () async {
    service.refused = {'bob', 'ghada'};
    final queue = await ready();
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

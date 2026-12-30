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
  late List<FamilyMemberModel> members;

  setUp(() {
    service = _Service();
    members = [_person('bob'), _person('ghada')];
    container = ProviderContainer(overrides: [
      authStateProvider.overrideWith((_) => Stream.value(_User())),
      firestoreServiceProvider.overrideWithValue(service),
      webRtcServiceProvider.overrideWithValue(_WebRtc()),
      blockedUidsProvider.overrideWithValue(const {}),
      userGroupsProvider
          .overrideWith((_) => Stream.value([_family('first'), _family('second')])),
      groupMembersProvider
          .overrideWith((_) => Stream.value(members)),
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

  CallQueueState queue() => container.read(callQueueProvider);

  Future<CallQueueNotifier> start({Set<String> refused = const {}}) async {
    service.refused = refused;
    final notifier = await ready();
    await notifier.startFamilyCall(CallType.voice);
    await pumpEventQueue();
    return notifier;
  }

  test('calling everyone skips a person who cannot be called', () async {
    await start(refused: {'bob'});
    expect(service.called, ['bob', 'ghada']);
    expect(queue().statuses['bob'], CallQueueMemberStatus.skipped);
    expect(queue().currentMember?.uid, 'ghada');
  });

  test('after an answered call, the next person is called', () async {
    final notifier = await start();
    expect(service.called, ['bob']);
    service.change('bob', CallSessionStatus.active);
    await pumpEventQueue();
    final callId = queue().currentCallId;
    expect(callId, service.sessions['bob']!.id);

    notifier.callFinished(callId!);
    expect(queue().currentCallId, isNull);
    expect(queue().nextMember?.uid, 'ghada');
    expect(service.called, ['bob'], reason: 'the caller can still stop');

    await notifier.callNext();
    expect(service.called, ['bob', 'ghada']);
    expect(queue().statuses['bob'], CallQueueMemberStatus.answered);
  });

  test('stopping after an answered call rings nobody else', () async {
    final notifier = await start();
    service.change('bob', CallSessionStatus.active);
    await pumpEventQueue();
    notifier.callFinished(queue().currentCallId!);
    notifier.stopCalling();
    await notifier.callNext();
    expect(service.called, ['bob']);
    expect(queue().isComplete, isTrue);
  });

  test('declining moves on, and the list ends after the last person', () async {
    await start();
    service.change('bob', CallSessionStatus.ended);
    await pumpEventQueue();
    expect(service.called, ['bob', 'ghada']);
    service.change('ghada', CallSessionStatus.ended);
    await pumpEventQueue();
    expect(queue().isComplete, isTrue);
  });

  test('picking someone stops the ringing phone, then goes on down the list', () async {
    final notifier = await start();
    await notifier.callNow(_person('ghada'));
    await pumpEventQueue();
    expect(service.closed, {service.sessions['bob']!.id: 'skipped'});
    expect(queue().currentMember?.uid, 'ghada');
    await notifier.callNow(_person('bob'));
    expect(service.called, ['bob', 'ghada', 'bob']);
  });

  test('someone jumped over is still called at the end', () async {
    members = [_person('ann'), _person('bob'), _person('ghada')];
    final notifier = await start();
    await notifier.callNow(_person('ghada'));
    await notifier.callNext();
    expect(service.called, ['ann', 'ghada', 'bob']);
  });

  test('stopping silences a phone that was about to ring', () async {
    service.slow = Completer();
    final notifier = await ready();
    service.refused = {};
    unawaited(notifier.startFamilyCall(CallType.voice));
    await pumpEventQueue();
    notifier.stopCalling();
    service.slow!.complete();
    await pumpEventQueue();
    expect(service.called, ['bob']);
    expect(service.closed.length, 1);
    expect(queue().isComplete, isTrue);
  });

  test('calling everyone says so when nobody can be called', () async {
    await expectLater(start(refused: {'bob', 'ghada'}), throwsException);
    expect(queue().isActive, isFalse);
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

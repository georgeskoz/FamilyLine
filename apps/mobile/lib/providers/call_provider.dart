import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/constants.dart';
import '../core/try_again.dart';
import '../l10n/l10n.dart';
import '../models/call_session_model.dart';
import '../models/family_member_model.dart';
import '../providers/groups_provider.dart';
import '../providers/members_provider.dart';
import '../providers/safety_provider.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../services/phone_directory.dart';
import '../services/ring_phones.dart';
import '../services/webrtc_service.dart';

enum CallQueueMemberStatus {
  waiting,
  calling,
  answered,
  skipped,
  noAnswer,
}

class CallQueueState {
  const CallQueueState({
    this.members = const [],
    this.currentIndex = 0,
    this.currentCallId,
    this.nextIndex,
    this.queueSessionId,
    this.statuses = const {},
    this.isActive = false,
    this.isComplete = false,
    this.callType = CallType.voice,
    this.groupId = '',
  });

  final List<FamilyMemberModel> members;
  /// Who is being called, or was called last.
  final int currentIndex;

  /// The answered call. Null while a phone rings.
  final String? currentCallId;

  /// Who is called in a moment, during the pause after an answered call.
  final int? nextIndex;
  final String? queueSessionId;
  final Map<String, CallQueueMemberStatus> statuses;
  final bool isActive;
  final bool isComplete;
  final CallType callType;
  final String groupId;

  FamilyMemberModel? get currentMember =>
      currentIndex < members.length ? members[currentIndex] : null;

  FamilyMemberModel? get nextMember =>
      nextIndex == null ? null : members[nextIndex!];

  /// The next person down the list who hasn't been called yet. After the end
  /// come the people the caller jumped over.
  int? get nextWaiting {
    for (var step = 1; step < members.length; step++) {
      final index = (currentIndex + step) % members.length;
      if (statuses[members[index].uid] == CallQueueMemberStatus.waiting) return index;
    }
    return null;
  }

  int get answeredCount =>
      statuses.values.where((s) => s == CallQueueMemberStatus.answered).length;

  int get skippedCount => statuses.values
      .where((s) =>
          s == CallQueueMemberStatus.skipped ||
          s == CallQueueMemberStatus.noAnswer)
      .length;

  CallQueueState copyWith({
    List<FamilyMemberModel>? members,
    int? currentIndex,
    String? Function()? currentCallId,
    int? Function()? nextIndex,
    String? queueSessionId,
    Map<String, CallQueueMemberStatus>? statuses,
    bool? isActive,
    bool? isComplete,
    CallType? callType,
    String? groupId,
  }) {
    return CallQueueState(
      members: members ?? this.members,
      currentIndex: currentIndex ?? this.currentIndex,
      currentCallId: currentCallId == null ? this.currentCallId : currentCallId(),
      nextIndex: nextIndex == null ? this.nextIndex : nextIndex(),
      queueSessionId: queueSessionId ?? this.queueSessionId,
      statuses: statuses ?? this.statuses,
      isActive: isActive ?? this.isActive,
      isComplete: isComplete ?? this.isComplete,
      callType: callType ?? this.callType,
      groupId: groupId ?? this.groupId,
    );
  }
}

final callQueueProvider =
    StateNotifierProvider<CallQueueNotifier, CallQueueState>((ref) {
  return CallQueueNotifier(ref);
});

final incomingCallsProvider = StreamProvider<List<CallSessionModel>>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  if (uid == null) return Stream.value([]);
  tryAgainAfterError(ref);
  final blocked = ref.watch(blockedUidsProvider);
  return ref.watch(firestoreServiceProvider).watchIncomingCalls(uid).map(
        (calls) => [
          for (final call in calls)
            if (!blocked.contains(call.callerUid)) call,
        ],
      );
});

final callHistoryProvider = StreamProvider<List<CallSessionModel>>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  if (uid == null) return Stream.value([]);
  return ref.watch(firestoreServiceProvider).watchCallHistory(uid);
});

/// What the server said about ringing the other phone for the latest call.
final ringOutcomeProvider =
    StateProvider<({String callId, String outcome})?>((ref) => null);

final activeCallProvider = StateProvider<CallSessionModel?>((ref) => null);

class CallQueueNotifier extends StateNotifier<CallQueueState> {
  CallQueueNotifier(this.ref) : super(const CallQueueState());

  final Ref ref;
  /// Ends the ringing, or the pause before the next person.
  Timer? _timer;

  /// The family call's phone that rings.
  String? _ringingCallId;
  StreamSubscription<CallSessionModel?>? _watching;

  /// Counts the moves down the list, so late work can tell it is too late.
  int _turn = 0;

  /// Whether this family call has reached anyone's phone.
  bool _rangSomeone = false;
  final _uuid = const Uuid();

  List<FamilyMemberModel> _orderMembers(List<FamilyMemberModel> members) {
    final group = ref.read(selectedGroupProvider);
    final selfUid = ref.read(authStateProvider).valueOrNull?.uid;
    if (group == null || selfUid == null) return members;

    final blocked = ref.read(blockedUidsProvider);
    final others =
        members.where((m) => m.uid != selfUid && !blocked.contains(m.uid)).toList();
    final ordered = <FamilyMemberModel>[];
    final seen = <String>{};

    for (final rel in relationshipOrder) {
      final chunk = others.where((m) {
        if (m.relationshipPending == true || seen.contains(m.uid)) return false;
        final role = m.resolveRole(group.adminUid);
        if (rel == Relationship.admin) return role == FamilyGroupRole.admin;
        return m.relationship == rel && role != FamilyGroupRole.admin;
      }).toList()
        ..sort((a, b) => a.displayName.compareTo(b.displayName));
      for (final m in chunk) {
        ordered.add(m);
        seen.add(m.uid);
      }
    }

    for (final m in others) {
      if (!seen.contains(m.uid)) ordered.add(m);
    }

    return ordered.take(maxFamilyCallQueueSize).toList();
  }

  /// Calls the family one after another, whether or not anyone answers, until
  /// the list ends or the caller stops. Returns once the first phone is being
  /// rung, and throws if nobody can be called.
  Future<void> startFamilyCall(CallType type) async {
    final group = ref.read(selectedGroupProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    final members = ref.read(groupMembersProvider).valueOrNull ?? [];
    if (group == null || user == null) return;

    final ordered = _orderMembers(members);
    if (ordered.isEmpty) return;

    _rangSomeone = false;
    state = CallQueueState(
      members: ordered,
      queueSessionId: _uuid.v4(),
      statuses: {for (final m in ordered) m.uid: CallQueueMemberStatus.waiting},
      isActive: true,
      callType: type,
      groupId: group.id,
    );
    await _callPerson(0);
  }

  /// The caller picked someone from the list, out of turn or again.
  Future<void> callNow(FamilyMemberModel member) async {
    final index = state.members.indexWhere((m) => m.uid == member.uid);
    if (index < 0 || !state.isActive || state.currentCallId != null) return;
    if (state.statuses[member.uid] == CallQueueMemberStatus.calling) return;
    await _callPerson(index);
  }

  /// Leaves the person being called, or ends the pause.
  Future<void> callNext() => _moveOn(CallQueueMemberStatus.skipped);

  Future<void> _moveOn(CallQueueMemberStatus result) async {
    if (!state.isActive || state.currentCallId != null) return;
    final next = state.nextIndex ?? state.nextWaiting;
    next == null ? _finish(result) : await _callPerson(next, left: result);
  }

  Future<void> _callPerson(
    int index, {
    CallQueueMemberStatus left = CallQueueMemberStatus.skipped,
  }) async {
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return _finish(left);
    final turn = ++_turn;
    _timer?.cancel();
    _stopRinging(left);
    final member = state.members[index];
    state = state.copyWith(
      currentIndex: index,
      nextIndex: () => null,
      statuses: {..._withCalling(left), member.uid: CallQueueMemberStatus.calling},
    );
    final session = CallSessionModel(
      id: _uuid.v4(),
      queueSessionId: state.queueSessionId,
      groupId: state.groupId,
      callerUid: user.uid,
      callerName: user.displayName ?? 'Caller',
      receiverUid: member.uid,
      receiverName: member.displayName,
      receiverUids: [member.uid],
      type: state.callType,
      status: CallSessionStatus.ringing,
      startedAt: DateTime.now().millisecondsSinceEpoch,
      sequentialFamilyCall: true,
      queuePosition: index + 1,
      queueSize: state.members.length,
    );

    final creating = _createCall(session);
    try {
      await creating.timeout(familyCallSetupTimeout);
    } catch (e) {
      // One person who can't be called must not stop the rest from ringing.
      // ignore: avoid_print
      print('[FamilyCall] could not call person ${index + 1}: $e');
      if (e is TimeoutException) {
        // It may still reach their phone once the network is back.
        unawaited(creating.then((_) => _close(session.id, 'skipped'), onError: (_) {}));
      }
      if (turn != _turn || !mounted) return;
      if (state.nextWaiting == null && !_rangSomeone) {
        reset();
        rethrow;
      }
      return _moveOn(CallQueueMemberStatus.skipped);
    }
    if (turn != _turn || !mounted) {
      // The caller picked someone else, or stopped, while this was being set up.
      unawaited(_close(session.id, 'skipped'));
      return;
    }

    _rangSomeone = true;
    _ringingCallId = session.id;
    _timer = Timer(
      const Duration(seconds: familyCallRingTimeoutSeconds),
      () => _moveOn(CallQueueMemberStatus.noAnswer),
    );
    _watching = ref.read(firestoreServiceProvider).watchCallSession(session.id).listen(
      (latest) {
        if (latest == null || turn != _turn || _ringingCallId != session.id) return;
        if (latest.status == CallSessionStatus.active) {
          _answered(session.id, member.uid);
        } else if (latest.status.isOver) {
          _forgetRinging();
          unawaited(_moveOn(CallQueueMemberStatus.skipped));
        }
      },
      // ignore: avoid_print
      onError: (Object e) => print('[FamilyCall] listener error: $e'),
    );
    unawaited(ringPhones(session.id));
  }

  /// Calls someone outside the family by the number they were found with.
  Future<void> startNumberCall(DirectoryPerson person, CallType type) async {
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    final listed =
        ref.read(directoryListingProvider).valueOrNull == DirectoryListing.listed;
    try {
      await _ring(
        CallSessionModel(
          id: _uuid.v4(),
          groupId: '',
          callerUid: user.uid,
          callerName: profile?.displayName ?? user.displayName ?? 'Caller',
          callerNumber: listed ? profile?.directoryNumber : null,
          receiverUid: person.uid,
          receiverName: person.displayName,
          receiverNumber: person.number,
          receiverUids: [person.uid],
          type: type,
          status: CallSessionStatus.ringing,
          startedAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    } on FirebaseException catch (e) {
      // They changed their number, or don't take calls from this person.
      if (e.code != 'permission-denied') rethrow;
      throw Exception(l10n.youCantCallThisPersonOn);
    }
  }

  /// Creates the session only. WebRTC starts on CallScreen after permissions
  /// and after the "Calling…" UI is visible, so native failures never crash
  /// before the user sees an error dialog.
  Future<void> _ring(CallSessionModel session) async {
    await _createCall(session);
    unawaited(ringPhones(session.id).then((outcome) {
      if (mounted) {
        ref.read(ringOutcomeProvider.notifier).state =
            (callId: session.id, outcome: outcome ?? 'no-answer');
      }
    }));
    ref.read(activeCallProvider.notifier).state = session;
  }

  Future<void> _createCall(CallSessionModel session) async {
    await ref
        .read(webRtcServiceProvider)
        .registerParticipants(session.id, [session.callerUid, ...session.receiverUids]);
    await ref.read(firestoreServiceProvider).createCallSession(session);
  }

  Future<void> startDirectCall({
    required FamilyMemberModel member,
    required CallType type,
  }) async {
    final group = ref.read(selectedGroupProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    if (group == null || user == null) return;

    final callId = _uuid.v4();
    final session = CallSessionModel(
      id: callId,
      groupId: group.id,
      callerUid: user.uid,
      callerName: user.displayName ?? 'Caller',
      receiverUid: member.uid,
      receiverName: member.displayName,
      receiverUids: [member.uid],
      type: type,
      status: CallSessionStatus.ringing,
      startedAt: DateTime.now().millisecondsSinceEpoch,
    );

    await _ring(session);
  }

  void _answered(String callId, String uid) {
    _timer?.cancel();
    _forgetRinging();
    state = state.copyWith(
      currentCallId: () => callId,
      statuses: {...state.statuses, uid: CallQueueMemberStatus.answered},
    );
  }

  /// The answered call has finished. The next person is called after a pause,
  /// so the caller can pick someone else or stop.
  void callFinished(String callId) {
    if (!state.isActive || state.currentCallId != callId) return;
    final next = state.nextWaiting;
    state = state.copyWith(currentCallId: () => null, nextIndex: () => next);
    if (next == null) return _finish(CallQueueMemberStatus.skipped);
    _timer?.cancel();
    _timer = Timer(familyCallPause, callNext);
  }

  void _finish(CallQueueMemberStatus unanswered) {
    _turn++;
    _timer?.cancel();
    if (!state.isActive) return;
    _stopRinging(unanswered);
    state = state.copyWith(
      statuses: _withCalling(unanswered),
      nextIndex: () => null,
      isActive: false,
      isComplete: true,
    );
  }

  Map<String, CallQueueMemberStatus> _withCalling(CallQueueMemberStatus status) => {
        for (final MapEntry(:key, :value) in state.statuses.entries)
          key: value == CallQueueMemberStatus.calling ? status : value,
      };

  void _stopRinging(CallQueueMemberStatus result) {
    final callId = _ringingCallId;
    if (callId == null) return;
    _forgetRinging();
    unawaited(_close(
      callId,
      result == CallQueueMemberStatus.noAnswer ? 'no_answer' : 'skipped',
    ));
  }

  void _forgetRinging() {
    _ringingCallId = null;
    unawaited(_watching?.cancel());
    _watching = null;
  }

  Future<void> _close(String callId, String status) async {
    try {
      await ref.read(firestoreServiceProvider).updateCallSession(callId, {
        'status': status,
        'endedAt': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (e) {
      // ignore: avoid_print
      print('[FamilyCall] could not close $callId: $e');
    }
    await ref.read(webRtcServiceProvider).removeSignals(callId);
  }

  void stopCalling() => _finish(CallQueueMemberStatus.skipped);

  void reset() {
    _finish(CallQueueMemberStatus.skipped);
    state = const CallQueueState();
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_watching?.cancel());
    super.dispose();
  }
}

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
    this.queueSessionId,
    this.statuses = const {},
    this.isActive = false,
    this.isComplete = false,
    this.callType = CallType.voice,
    this.ringSecondsLeft = familyCallRingTimeoutSeconds,
    this.groupId = '',
  });

  final List<FamilyMemberModel> members;
  final int currentIndex;
  final String? currentCallId;
  final String? queueSessionId;
  final Map<String, CallQueueMemberStatus> statuses;
  final bool isActive;
  final bool isComplete;
  final CallType callType;
  final int ringSecondsLeft;
  final String groupId;

  FamilyMemberModel? get currentMember =>
      currentIndex < members.length ? members[currentIndex] : null;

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
    String? currentCallId,
    String? queueSessionId,
    Map<String, CallQueueMemberStatus>? statuses,
    bool? isActive,
    bool? isComplete,
    CallType? callType,
    int? ringSecondsLeft,
    String? groupId,
  }) {
    return CallQueueState(
      members: members ?? this.members,
      currentIndex: currentIndex ?? this.currentIndex,
      currentCallId: currentCallId ?? this.currentCallId,
      queueSessionId: queueSessionId ?? this.queueSessionId,
      statuses: statuses ?? this.statuses,
      isActive: isActive ?? this.isActive,
      isComplete: isComplete ?? this.isComplete,
      callType: callType ?? this.callType,
      ringSecondsLeft: ringSecondsLeft ?? this.ringSecondsLeft,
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
  Timer? _ringTimer;

  /// The last call this queue closed, so that seeing it end doesn't skip twice.
  String? _closedCallId;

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

  Future<void> startFamilyCall(CallType type) async {
    final group = ref.read(selectedGroupProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    final members = ref.read(groupMembersProvider).valueOrNull ?? [];
    if (group == null || user == null) return;

    final ordered = _orderMembers(members);
    if (ordered.isEmpty) return;

    _rangSomeone = false;
    final queueSessionId = _uuid.v4();
    final statuses = {
      for (final m in ordered) m.uid: CallQueueMemberStatus.waiting,
    };

    state = CallQueueState(
      members: ordered,
      queueSessionId: queueSessionId,
      statuses: statuses,
      isActive: true,
      callType: type,
      groupId: group.id,
    );

    await _callMemberAt(0, user.uid, user.displayName ?? 'Caller');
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
    await ref
        .read(webRtcServiceProvider)
        .registerParticipants(session.id, [session.callerUid, ...session.receiverUids]);
    await ref.read(firestoreServiceProvider).createCallSession(session);
    unawaited(ringPhones(session.id).then((outcome) {
      if (mounted) {
        ref.read(ringOutcomeProvider.notifier).state =
            (callId: session.id, outcome: outcome ?? 'no-answer');
      }
    }));
    ref.read(activeCallProvider.notifier).state = session;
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

  Future<void> _callMemberAt(
    int index,
    String callerUid,
    String callerName,
  ) async {
    if (index >= state.members.length) {
      state = state.copyWith(isActive: false, isComplete: true);
      return;
    }

    final member = state.members[index];
    final callId = _uuid.v4();
    final statuses = Map<String, CallQueueMemberStatus>.from(state.statuses);
    statuses[member.uid] = CallQueueMemberStatus.calling;

    state = state.copyWith(
      currentIndex: index,
      currentCallId: callId,
      statuses: statuses,
      ringSecondsLeft: familyCallRingTimeoutSeconds,
    );

    final session = CallSessionModel(
      id: callId,
      queueSessionId: state.queueSessionId,
      groupId: state.groupId,
      callerUid: callerUid,
      callerName: callerName,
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

    try {
      await _ring(session);
      _rangSomeone = true;
    } catch (e) {
      // One person who can't be called must not stop the rest from ringing.
      // ignore: avoid_print
      print('[FamilyCall] could not call person ${index + 1}: $e');
      if (state.currentCallId != callId || !state.isActive) return;
      state = state.copyWith(
        statuses: {...state.statuses, member.uid: CallQueueMemberStatus.skipped},
      );
      if (index + 1 == state.members.length && !_rangSomeone) {
        state = const CallQueueState();
        rethrow;
      }
      return _callMemberAt(index + 1, callerUid, callerName);
    }

    // WebRTC is started by CallScreen after permissions + Calling UI.
    // Queue screen can still navigate the user into /call/:id when needed.
    _startRingTimer(callId, member.uid);
  }

  void _startRingTimer(String callId, String memberUid) {
    _ringTimer?.cancel();
    _ringTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      final left = state.ringSecondsLeft - 1;
      if (left <= 0) {
        timer.cancel();
        await skipCurrent(noAnswer: true);
        return;
      }
      state = state.copyWith(ringSecondsLeft: left);
    });
  }

  Future<void> skipCurrent({bool noAnswer = false}) async {
    final callId = state.currentCallId;
    if (callId != null && callId == _closedCallId) return;
    _closedCallId = callId;
    _ringTimer?.cancel();
    final member = state.currentMember;
    if (callId != null) {
      await ref.read(firestoreServiceProvider).updateCallSession(callId, {
        'status': noAnswer ? 'no_answer' : 'skipped',
        'endedAt': DateTime.now().millisecondsSinceEpoch,
      });
      await ref.read(webRtcServiceProvider).endCall(callId);
    }

    if (member != null) {
      final statuses = Map<String, CallQueueMemberStatus>.from(state.statuses);
      statuses[member.uid] = noAnswer
          ? CallQueueMemberStatus.noAnswer
          : CallQueueMemberStatus.skipped;
      state = state.copyWith(statuses: statuses);
    }

    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return;
    await _callMemberAt(state.currentIndex + 1, user.uid, user.displayName ?? '');
  }

  Future<void> markAnswered() async {
    _ringTimer?.cancel();
    final member = state.currentMember;
    if (member != null) {
      final statuses = Map<String, CallQueueMemberStatus>.from(state.statuses);
      statuses[member.uid] = CallQueueMemberStatus.answered;
      state = state.copyWith(statuses: statuses);
    }
  }

  /// The person being rung declined, so ring the next one.
  Future<void> onCallOver(String callId) async {
    if (callId != state.currentCallId) return;
    final member = state.currentMember;
    if (member == null) return;
    if (state.statuses[member.uid] != CallQueueMemberStatus.calling) return;
    await skipCurrent();
  }

  /// Someone answered and that call has finished, so nobody else is rung.
  void finishAfterAnswer() {
    _ringTimer?.cancel();
    if (state.isActive) state = state.copyWith(isActive: false, isComplete: true);
  }

  Future<void> endEntireQueue() async {
    _ringTimer?.cancel();
    final callId = state.currentCallId;
    _closedCallId = callId;
    if (callId != null) {
      await ref.read(firestoreServiceProvider).updateCallSession(callId, {
        'status': 'ended',
        'endedAt': DateTime.now().millisecondsSinceEpoch,
      });
      await ref.read(webRtcServiceProvider).endCall(callId);
    }
    state = state.copyWith(isActive: false, isComplete: true);
  }

  void reset() {
    _ringTimer?.cancel();
    state = const CallQueueState();
  }

  @override
  void dispose() {
    _ringTimer?.cancel();
    super.dispose();
  }
}

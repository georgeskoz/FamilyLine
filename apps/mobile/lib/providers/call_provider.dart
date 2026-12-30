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
    this.groupId = '',
  });

  final List<FamilyMemberModel> members;
  /// Who answered, once [currentCallId] is set.
  final int currentIndex;

  /// The answered call. While phones are still ringing this is null.
  final String? currentCallId;
  final String? queueSessionId;
  final Map<String, CallQueueMemberStatus> statuses;
  final bool isActive;
  final bool isComplete;
  final CallType callType;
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

  /// The family call's phones that are ringing: call id to person.
  final _ringing = <String, String>{};
  final _watching = <String, StreamSubscription<CallSessionModel?>>{};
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

  /// Rings everyone's phone at once. The first person to answer gets the call
  /// and the other phones stop. Returns once a phone is being rung, and throws
  /// if nobody can be called.
  Future<void> startFamilyCall(CallType type) async {
    final group = ref.read(selectedGroupProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    final members = ref.read(groupMembersProvider).valueOrNull ?? [];
    if (group == null || user == null) return;

    final ordered = _orderMembers(members);
    if (ordered.isEmpty) return;

    final queueSessionId = _uuid.v4();
    state = CallQueueState(
      members: ordered,
      queueSessionId: queueSessionId,
      statuses: {for (final m in ordered) m.uid: CallQueueMemberStatus.calling},
      isActive: true,
      callType: type,
      groupId: group.id,
    );
    _ringTimer?.cancel();
    _ringTimer = Timer(
      const Duration(milliseconds: callRingTimeoutMs),
      () => _finish(CallQueueMemberStatus.noAnswer),
    );

    final someoneRings = Completer<void>();
    var failures = 0;
    for (final (index, member) in ordered.indexed) {
      final session = CallSessionModel(
        id: _uuid.v4(),
        queueSessionId: queueSessionId,
        groupId: group.id,
        callerUid: user.uid,
        callerName: user.displayName ?? 'Caller',
        receiverUid: member.uid,
        receiverName: member.displayName,
        receiverUids: [member.uid],
        type: type,
        status: CallSessionStatus.ringing,
        startedAt: DateTime.now().millisecondsSinceEpoch,
        sequentialFamilyCall: true,
        queuePosition: index + 1,
        queueSize: ordered.length,
      );
      unawaited(_ringInFamily(session, member.uid).then((_) {
        if (!someoneRings.isCompleted) someoneRings.complete();
      }, onError: (Object e, StackTrace stack) {
        // One person who can't be called must not stop the rest from ringing.
        // ignore: avoid_print
        print('[FamilyCall] could not call person ${index + 1}: $e');
        if (++failures < ordered.length) {
          if (_rings(queueSessionId)) _personDone(member.uid);
          return;
        }
        if (_rings(queueSessionId)) reset();
        if (!someoneRings.isCompleted) someoneRings.completeError(e, stack);
      }));
    }
    await someoneRings.future;
  }

  /// Whether this family call is still ringing phones.
  bool _rings(String? queueSessionId) =>
      mounted &&
      state.isActive &&
      state.currentCallId == null &&
      state.queueSessionId == queueSessionId;

  Future<void> _ringInFamily(CallSessionModel session, String memberUid) async {
    await _createCall(session);
    if (!_rings(session.queueSessionId)) {
      // Someone answered, or the caller stopped, while this was being set up.
      await _close(session.id, 'skipped');
      return;
    }
    _ringing[session.id] = memberUid;
    _watching[session.id] =
        ref.read(firestoreServiceProvider).watchCallSession(session.id).listen(
      (latest) {
        if (latest == null || !_ringing.containsKey(session.id)) return;
        if (latest.status == CallSessionStatus.active) {
          _answered(session.id);
        } else if (latest.status.isOver) {
          _forget(session.id);
          _personDone(memberUid);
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

  void _answered(String callId) {
    final uid = _ringing[callId];
    if (uid == null) return;
    _ringTimer?.cancel();
    _forget(callId);
    state = state.copyWith(
      currentIndex: state.members.indexWhere((m) => m.uid == uid),
      currentCallId: callId,
      statuses: {
        ..._withCalling(CallQueueMemberStatus.skipped),
        uid: CallQueueMemberStatus.answered,
      },
    );
    _closeAll('skipped');
  }

  /// This person declined or couldn't be called; the others keep ringing.
  void _personDone(String uid) {
    state = state.copyWith(
      statuses: {...state.statuses, uid: CallQueueMemberStatus.skipped},
    );
    if (!state.statuses.containsValue(CallQueueMemberStatus.calling)) {
      _finish(CallQueueMemberStatus.skipped);
    }
  }

  /// Stops every phone that still rings.
  void _finish(CallQueueMemberStatus unanswered) {
    _ringTimer?.cancel();
    if (!state.isActive) return;
    state = state.copyWith(
      statuses: _withCalling(unanswered),
      isActive: false,
      isComplete: true,
    );
    _closeAll(unanswered == CallQueueMemberStatus.noAnswer ? 'no_answer' : 'skipped');
  }

  Map<String, CallQueueMemberStatus> _withCalling(CallQueueMemberStatus status) => {
        for (final MapEntry(:key, :value) in state.statuses.entries)
          key: value == CallQueueMemberStatus.calling ? status : value,
      };

  void _closeAll(String status) {
    for (final callId in _ringing.keys.toList()) {
      _forget(callId);
      unawaited(_close(callId, status));
    }
  }

  void _forget(String callId) {
    _ringing.remove(callId);
    unawaited(_watching.remove(callId)?.cancel());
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

  /// Someone answered and that call has finished.
  void finishAfterAnswer() {
    if (state.isActive) state = state.copyWith(isActive: false, isComplete: true);
  }

  void stopCalling() => _finish(CallQueueMemberStatus.skipped);

  void reset() {
    _ringTimer?.cancel();
    _closeAll('skipped');
    state = const CallQueueState();
  }

  @override
  void dispose() {
    _ringTimer?.cancel();
    for (final sub in _watching.values) {
      unawaited(sub.cancel());
    }
    super.dispose();
  }
}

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
import '../services/call_diagnostics.dart';
import '../services/firestore_service.dart';
import '../services/group_call.dart';
import '../services/phone_directory.dart';
import '../services/quick_reply.dart';
import '../services/ring_phones.dart';
import '../services/webrtc_service.dart';

enum CallQueueMemberStatus {
  waiting,
  calling,

  /// On the call now.
  answered,

  /// Was on the call and hung up.
  left,

  /// Answered, but the two phones couldn't reach each other.
  failed,
  skipped,
  noAnswer,

  /// Declined with a quick reply.
  coming,
  later,
}

/// A family call: people are called one after another, and everyone who
/// answers joins the same conversation.
class CallQueueState {
  const CallQueueState({
    this.members = const [],
    this.currentIndex = 0,
    this.queueSessionId = '',
    this.statuses = const {},
    this.isActive = false,
    this.isComplete = false,
    this.callType = CallType.voice,
    this.groupId = '',
    this.answeredUids = const {},
    this.error,
  });

  final List<FamilyMemberModel> members;

  /// Who is being called, or was called last.
  final int currentIndex;
  final String queueSessionId;
  final Map<String, CallQueueMemberStatus> statuses;
  final bool isActive;
  final bool isComplete;
  final CallType callType;
  final String groupId;

  /// Who answered, also if they hung up since.
  final Set<String> answeredUids;

  /// Why the call ended by itself.
  final String? error;

  /// Whose phone is ringing.
  FamilyMemberModel? get ringingMember => members
      .where((m) => statuses[m.uid] == CallQueueMemberStatus.calling)
      .firstOrNull;

  int get answeredCount => answeredUids.length;

  int get onCallCount =>
      statuses.values.where((s) => s == CallQueueMemberStatus.answered).length;

  /// The most people there can be, with the caller.
  int get limit => callType == CallType.video ? maxOnVideoCall : maxOnVoiceCall;
  bool get isFull => onCallCount + 1 >= limit;

  /// The next person down the list who hasn't been called yet. After the end
  /// come the people the caller jumped over.
  int? get nextWaiting {
    for (var step = 0; step < members.length; step++) {
      final index = (currentIndex + step) % members.length;
      if (statuses[members[index].uid] == CallQueueMemberStatus.waiting) return index;
    }
    return null;
  }

  CallQueueState copyWith({
    int? currentIndex,
    Map<String, CallQueueMemberStatus>? statuses,
    bool? isActive,
    bool? isComplete,
    Set<String>? answeredUids,
    String? error,
  }) {
    return CallQueueState(
      members: members,
      currentIndex: currentIndex ?? this.currentIndex,
      queueSessionId: queueSessionId,
      statuses: statuses ?? this.statuses,
      isActive: isActive ?? this.isActive,
      isComplete: isComplete ?? this.isComplete,
      callType: callType,
      groupId: groupId,
      answeredUids: answeredUids ?? this.answeredUids,
      error: error ?? this.error,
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

  /// Gives up on the phone that rings.
  Timer? _timer;

  /// The family call's phone that rings.
  String? _ringingCallId;
  StreamSubscription<CallSessionModel?>? _watching;

  /// Everyone on the family call, by uid.
  final _onCall = <String, ({String callId, StreamSubscription<CallSessionModel?> watching})>{};

  /// The microphone starting for the first person who answers.
  Future<void>? _starting;
  StreamSubscription<WebRtcCallStatus>? _webrtcEnded;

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

    for (final category in RelationshipCategory.values) {
      final chunk = others.where((m) {
        if (m.relationshipPending == true || seen.contains(m.uid)) return false;
        final role = m.resolveRole(group.adminUid);
        if (category == RelationshipCategory.admin) return role == FamilyGroupRole.admin;
        return m.relationship.category == category && role != FamilyGroupRole.admin;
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

  /// Calls the family one after another. Everyone who answers joins the same
  /// conversation, and the next person is called, until the list ends, the call
  /// is full or the caller stops. Returns once the first phone is being rung,
  /// and throws if nobody can be called.
  Future<void> startFamilyCall(CallType type) async {
    final group = ref.read(selectedGroupProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    final members = ref.read(groupMembersProvider).valueOrNull ?? [];
    if (group == null || user == null) return;

    final ordered = _orderMembers(members);
    if (ordered.isEmpty) return;

    _finish();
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
    if (index < 0 || !state.isActive || state.isFull) return;
    final status = state.statuses[member.uid];
    if (status == CallQueueMemberStatus.calling ||
        status == CallQueueMemberStatus.answered) {
      return;
    }
    await _callPerson(index);
  }

  /// Leaves the person being called.
  Future<void> callNext() => _moveOn(CallQueueMemberStatus.skipped);

  /// Stops ringing phones. People on the call carry on talking.
  void stopCalling() {
    if (_onCall.isEmpty) return endFamilyCall();
    _turn++;
    _timer?.cancel();
    _stopRinging(CallQueueMemberStatus.skipped);
    state = state.copyWith(statuses: {
      for (final MapEntry(:key, :value) in _withCalling(CallQueueMemberStatus.skipped).entries)
        key: value == CallQueueMemberStatus.waiting ? CallQueueMemberStatus.skipped : value,
    });
  }

  /// Goes on to the next person, if there is one and there is room.
  Future<void> _moveOn(CallQueueMemberStatus result) async {
    if (!state.isActive) return;
    final next = state.nextWaiting;
    if (next != null && !state.isFull) return _callPerson(next, left: result);
    _turn++;
    _timer?.cancel();
    _stopRinging(result);
    state = state.copyWith(statuses: _withCalling(result));
    if (_onCall.isEmpty) _finish(unanswered: result);
  }

  Future<void> _callPerson(
    int index, {
    CallQueueMemberStatus left = CallQueueMemberStatus.skipped,
  }) async {
    final user = ref.read(authStateProvider).valueOrNull;
    if (user == null) return _finish(unanswered: left);
    final turn = ++_turn;
    _timer?.cancel();
    _stopRinging(left);
    final member = state.members[index];
    state = state.copyWith(
      currentIndex: index,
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
          _answered(session.id, member);
        } else if (latest.status.isOver) {
          _forgetRinging();
          unawaited(_moveOn(CallQueueMemberStatus.skipped));
          unawaited(_showReply(session.id, member.uid));
        }
      },
      // ignore: avoid_print
      onError: (Object e) => print('[FamilyCall] listener error: $e'),
    );
    unawaited(ringPhones(session.id));
  }

  Future<void> _showReply(String callId, String uid) async {
    final webrtc = ref.read(webRtcServiceProvider);
    final reply = QuickReply.parse(await webrtc.readReply(callId));
    unawaited(webrtc.removeSignals(callId));
    // They may have been called again since.
    if (reply == null || !mounted || state.statuses[uid] != CallQueueMemberStatus.skipped) {
      return;
    }
    state = state.copyWith(statuses: {
      ...state.statuses,
      uid: switch (reply) {
        QuickReply.coming => CallQueueMemberStatus.coming,
        QuickReply.later => CallQueueMemberStatus.later,
      },
    });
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

  /// Someone answered: they join the conversation, and the next phone rings.
  void _answered(String callId, FamilyMemberModel member) {
    final uid = member.uid;
    _timer?.cancel();
    _forgetRinging();
    _onCall[uid] = (
      callId: callId,
      watching: ref.read(firestoreServiceProvider).watchCallSession(callId).listen(
        (latest) {
          if (latest?.status.isOver ?? false) _hungUp(uid, callId);
        },
        // ignore: avoid_print
        onError: (Object e) => print('[FamilyCall] listener error: $e'),
      ),
    );
    state = state.copyWith(
      statuses: {...state.statuses, uid: CallQueueMemberStatus.answered},
      answeredUids: {...state.answeredUids, uid},
    );
    unawaited(_connect(callId, member));
    unawaited(_moveOn(CallQueueMemberStatus.skipped));
  }

  Future<void> _connect(String callId, FamilyMemberModel member) async {
    final webrtc = ref.read(webRtcServiceProvider);
    final queueId = state.queueSessionId;
    bool isOver() => !mounted || !state.isActive || state.queueSessionId != queueId;
    try {
      await (_starting ??= webrtc.startGroup(
        callId: queueId,
        uid: ref.read(authStateProvider).valueOrNull!.uid,
        callType: state.callType,
      ));
    } catch (e) {
      // ignore: avoid_print
      print('[FamilyCall] could not start: $e');
      if (!isOver()) _finish(error: webrtc.failureReason ?? describeCallError(e));
      return;
    }
    if (isOver()) return;
    webrtc.people
      ..removeListener(_dropFailed)
      ..addListener(_dropFailed);
    // Answering another call on this phone ends this one.
    _webrtcEnded ??= webrtc.status.listen((status) {
      if (status == WebRtcCallStatus.ended && webrtc.activeCallId != queueId) _finish();
    });
    if (_onCall[member.uid]?.callId != callId) return;
    webrtc.addPerson(callId: callId, uid: member.uid, name: member.displayName);
  }

  void _hungUp(
    String uid,
    String callId, [
    CallQueueMemberStatus status = CallQueueMemberStatus.left,
  ]) {
    final person = _onCall[uid];
    if (person == null || person.callId != callId) return;
    _onCall.remove(uid);
    unawaited(person.watching.cancel());
    ref.read(webRtcServiceProvider).removePerson(uid);
    state = state.copyWith(statuses: {...state.statuses, uid: status});
    // Nobody left to talk to, and no phone ringing.
    if (_onCall.isEmpty && state.ringingMember == null) _finish();
  }

  /// Ends the call for one person. The others carry on.
  Future<void> endPerson(FamilyMemberModel member) async {
    if (state.statuses[member.uid] == CallQueueMemberStatus.calling) return callNext();
    _drop(member.uid, CallQueueMemberStatus.left);
  }

  void _drop(String uid, CallQueueMemberStatus status) {
    final callId = _onCall[uid]?.callId;
    if (callId == null) return;
    unawaited(_close(callId, 'ended'));
    _hungUp(uid, callId, status);
  }

  void _dropFailed() {
    // Not while the list of people is being told about the change.
    scheduleMicrotask(() {
      if (!mounted || !state.isActive) return;
      for (final person in ref.read(webRtcServiceProvider).people.value) {
        if (person.state == CallPersonState.failed) {
          _drop(person.uid, CallQueueMemberStatus.failed);
        }
      }
    });
  }

  /// Hangs up for everyone.
  void endFamilyCall() => _finish();

  void _finish({
    CallQueueMemberStatus unanswered = CallQueueMemberStatus.skipped,
    String? error,
  }) {
    _turn++;
    _timer?.cancel();
    if (!state.isActive) return;
    _stopRinging(unanswered);
    unawaited(_webrtcEnded?.cancel());
    _webrtcEnded = null;
    for (final person in _onCall.values) {
      unawaited(person.watching.cancel());
      unawaited(_close(person.callId, 'ended'));
    }
    _onCall.clear();
    if (_starting != null) {
      _starting = null;
      final webrtc = ref.read(webRtcServiceProvider);
      webrtc.people.removeListener(_dropFailed);
      unawaited(webrtc.endCall(state.queueSessionId));
    }
    state = state.copyWith(
      statuses: _withCalling(unanswered),
      isActive: false,
      isComplete: true,
      error: error,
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

  void reset() {
    _finish();
    state = const CallQueueState();
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_watching?.cancel());
    unawaited(_webrtcEnded?.cancel());
    for (final person in _onCall.values) {
      unawaited(person.watching.cancel());
    }
    super.dispose();
  }
}

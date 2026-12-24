import 'dart:async';

import '../core/friendly_errors.dart';
import '../models/call_session_model.dart';

enum WebRtcCallStatus { idle, connecting, ringing, active, ended, failed }

/// A call setup step failed or timed out. [message] is safe to show to users.
class CallSetupException implements FriendlyException {
  CallSetupException(this.step, this.message);

  final String step;
  @override
  final String message;

  @override
  String toString() => message;
}

const callServerUnreachableMessage =
    'We can’t reach FamilyLine right now. Check your internet connection and '
    'try again.';

const signalingTimeouts = (
  userMedia: Duration(seconds: 20),
  peerConnection: Duration(seconds: 10),
  addTracks: Duration(seconds: 10),
  sdp: Duration(seconds: 15),
  signalingOnline: Duration(seconds: 10),
  signalingWrite: Duration(seconds: 15),
  offerWait: Duration(seconds: 25),
  connect: Duration(seconds: 40),
);

Future<T> withStepTimeout<T>(
  String step,
  Future<T> future,
  Duration timeout, {
  String? message,
}) {
  return future.timeout(
    timeout,
    onTimeout: () => throw CallSetupException(
      step,
      message ?? 'The call took too long to start. Please try again.',
    ),
  );
}

/// Turn any error raised during call setup into text a person can act on. The
/// technical reason is for the log, so callers print the error as well.
String describeCallError(Object error) {
  if (error is TimeoutException) return callServerUnreachableMessage;
  return friendlyError(
    error,
    fallback: 'We couldn’t connect this call. Please try again in a moment.',
  );
}

const connectTimeoutMessage =
    'You were both there, but the sound couldn’t get through. This can happen '
    'on mobile data. Try again with both phones on Wi-Fi.';

/// Counts local ICE candidates by type so a failed call shows whether STUN
/// reached Google (srflx) or only local (host) addresses were found.
class IceCandidateStats {
  int host = 0;
  int srflx = 0;
  int relay = 0;

  void add(String candidate) {
    if (candidate.contains(' typ srflx')) {
      srflx++;
    } else if (candidate.contains(' typ relay')) {
      relay++;
    } else if (candidate.contains(' typ host')) {
      host++;
    }
  }

  void reset() {
    host = 0;
    srflx = 0;
    relay = 0;
  }

  String get summary => 'host=$host srflx=$srflx relay=$relay';
}

enum CallPhase {
  preparing,
  ringing,
  connecting,
  connected,
  noAnswer,
  declined,
  ended,
  failed,
}

class CallUiState {
  const CallUiState({
    required this.phase,
    required this.title,
    this.detail,
  });

  final CallPhase phase;
  final String title;
  final String? detail;

  bool get isTerminal =>
      phase == CallPhase.noAnswer ||
      phase == CallPhase.declined ||
      phase == CallPhase.ended ||
      phase == CallPhase.failed;

  /// Not while ringing: that waits for a person, and a spinner there looks as
  /// if the app were stuck.
  bool get showSpinner =>
      phase == CallPhase.preparing || phase == CallPhase.connecting;
}

/// Whether the caller should hear the other phone ringing. Waits for the
/// microphone to start, because WebRTC sets up the shared audio session then.
bool shouldPlayRingback({
  required bool isCaller,
  WebRtcCallStatus? rtc,
  CallSessionStatus? session,
  bool finished = false,
}) =>
    isCaller &&
    !finished &&
    rtc == WebRtcCallStatus.ringing &&
    session == CallSessionStatus.ringing;

CallUiState _declined(String peerName) => CallUiState(
      phase: CallPhase.declined,
      title: 'Call declined',
      detail: '$peerName can’t talk right now. Try sending them a message.',
    );

/// Single source of truth for what the call screen shows. Pure so the stuck
/// "Connecting…" states can be unit tested.
CallUiState resolveCallUiState({
  required bool isCaller,
  required String peerName,
  WebRtcCallStatus? rtc,
  CallSessionModel? session,
  String? failure,
  String? stage,
  bool ringTimedOut = false,
}) {
  if (failure != null) {
    return CallUiState(
      phase: CallPhase.failed,
      title: 'The call didn’t work',
      detail: failure,
    );
  }

  final status = session?.status;

  // The media link outlives the call by several seconds when the other person
  // hangs up, so a finished call wins over a live connection.
  if (rtc == WebRtcCallStatus.active && (status == null || !status.isOver)) {
    return const CallUiState(phase: CallPhase.connected, title: 'Connected');
  }

  final answered = session?.answeredAt != null;
  final delivered = session?.deliveredAt != null;

  if (ringTimedOut || status == CallSessionStatus.noAnswer) {
    return CallUiState(
      phase: CallPhase.noAnswer,
      title: 'No answer',
      detail: delivered
          ? '$peerName didn’t pick up. Try sending them a message.'
          : '$peerName’s phone didn’t ring. Ask them to open FamilyLine, then '
              'call again.',
    );
  }

  if (status == CallSessionStatus.skipped) {
    return isCaller
        ? _declined(peerName)
        : const CallUiState(phase: CallPhase.ended, title: 'Call ended');
  }

  if (status == CallSessionStatus.ended) {
    if (!answered && isCaller) {
      return _declined(peerName);
    }
    return const CallUiState(phase: CallPhase.ended, title: 'Call ended');
  }

  if (rtc == WebRtcCallStatus.failed) {
    return const CallUiState(
      phase: CallPhase.failed,
      title: 'The call didn’t work',
      detail: 'Please try again.',
    );
  }
  if (rtc == WebRtcCallStatus.ended) {
    return const CallUiState(phase: CallPhase.ended, title: 'Call ended');
  }

  if (status == CallSessionStatus.active) {
    return CallUiState(
      phase: CallPhase.connecting,
      title: 'Connecting…',
      detail: isCaller
          ? '$peerName answered. One moment…'
          : 'One moment…',
    );
  }

  if (rtc == WebRtcCallStatus.ringing && isCaller) {
    return CallUiState(
      phase: CallPhase.ringing,
      title: delivered ? 'Ringing…' : 'Calling…',
      detail: delivered
          ? '$peerName’s phone is ringing.'
          : 'Trying to reach $peerName. If their phone doesn’t ring, ask them '
              'to open FamilyLine.',
    );
  }

  return CallUiState(
    phase: CallPhase.preparing,
    title: isCaller ? 'Calling…' : 'Connecting…',
    detail: stage,
  );
}

import 'dart:async';

import '../core/friendly_errors.dart';
import '../l10n/l10n.dart';
import '../models/call_session_model.dart';
import 'quick_reply.dart';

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

String get callServerUnreachableMessage =>
    l10n.weCantReachFamilylineRightNow;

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
      message ?? l10n.theCallTookTooLongTo,
    ),
  );
}

/// Turn any error raised during call setup into text a person can act on. The
/// technical reason is for the log, so callers print the error as well.
String describeCallError(Object error) {
  if (error is TimeoutException) return callServerUnreachableMessage;
  return friendlyError(
    error,
    fallback: l10n.weCouldntConnectThisCallPlease,
  );
}

String get connectTimeoutMessage =>
    l10n.youWereBothThereButThe;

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

/// Says what to fix when the reason is known. Someone who blocked the caller or
/// turned off notifications looks the same as a phone that is switched off.
String _whyItDidntRing(String peerName, String? outcome) => switch (outcome) {
      'no-phone' => l10n.phoneNotReadyToRing(peerName),
      null ||
      'sent' ||
      'already-rung' ||
      'blocked' ||
      'notifications-off' ||
      'not-ringing' ||
      'already-over' =>
        l10n.sPhoneDidntRingAskThem(peerName),
      _ => l10n.ringSignalNotSent(peerName, outcome),
    };

CallUiState _declined(String peerName, QuickReply? reply) {
  if (reply != null) {
    return CallUiState(
      phase: CallPhase.declined,
      title: l10n.replyFrom(peerName),
      detail: reply.from(peerName),
    );
  }
  return CallUiState(
    phase: CallPhase.declined,
    title: l10n.callDeclined,
    detail: l10n.cantTalkRightNowTrySending(peerName),
  );
}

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
  String? ringOutcome,
  QuickReply? reply,
}) {
  if (failure != null) {
    return CallUiState(
      phase: CallPhase.failed,
      title: l10n.theCallDidntWork,
      detail: failure,
    );
  }

  final status = session?.status;

  // The media link outlives the call by several seconds when the other person
  // hangs up, so a finished call wins over a live connection.
  if (rtc == WebRtcCallStatus.active && (status == null || !status.isOver)) {
    return CallUiState(phase: CallPhase.connected, title: l10n.connected);
  }

  final answered = session?.answeredAt != null;
  final delivered = session?.deliveredAt != null;

  if (ringTimedOut || status == CallSessionStatus.noAnswer) {
    return CallUiState(
      phase: CallPhase.noAnswer,
      title: l10n.noAnswer,
      detail: delivered
          ? l10n.didntPickUpTrySendingThem(peerName)
          : _whyItDidntRing(peerName, ringOutcome),
    );
  }

  if (status == CallSessionStatus.skipped) {
    return isCaller
        ? _declined(peerName, reply)
        : CallUiState(phase: CallPhase.ended, title: l10n.callEnded);
  }

  if (status == CallSessionStatus.ended) {
    if (!answered && isCaller) {
      return _declined(peerName, reply);
    }
    return CallUiState(phase: CallPhase.ended, title: l10n.callEnded);
  }

  if (rtc == WebRtcCallStatus.failed) {
    return CallUiState(
      phase: CallPhase.failed,
      title: l10n.theCallDidntWork,
      detail: l10n.pleaseTryAgain,
    );
  }
  if (rtc == WebRtcCallStatus.ended) {
    return CallUiState(phase: CallPhase.ended, title: l10n.callEnded);
  }

  if (status == CallSessionStatus.active) {
    return CallUiState(
      phase: CallPhase.connecting,
      title: l10n.connecting,
      detail: isCaller
          ? l10n.answeredOneMoment(peerName)
          : l10n.oneMoment,
    );
  }

  if (rtc == WebRtcCallStatus.ringing && isCaller) {
    return CallUiState(
      phase: CallPhase.ringing,
      title: delivered ? l10n.ringing : l10n.calling,
      detail: delivered
          ? l10n.sPhoneIsRinging(peerName)
          : l10n.tryingToReachIfTheirPhone(peerName),
    );
  }

  return CallUiState(
    phase: CallPhase.preparing,
    title: isCaller ? l10n.calling : l10n.connecting,
    detail: stage,
  );
}

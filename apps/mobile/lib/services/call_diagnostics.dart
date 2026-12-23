import 'dart:async';

import 'package:firebase_core/firebase_core.dart';

import '../models/call_session_model.dart';

enum WebRtcCallStatus { idle, connecting, ringing, active, ended, failed }

/// A call setup step failed or timed out. [message] is safe to show to users.
class CallSetupException implements Exception {
  CallSetupException(this.step, this.message);

  final String step;
  final String message;

  @override
  String toString() => message;
}

const callServerUnreachableMessage =
    'Could not reach the FamilyLine call server (Firebase Realtime Database). '
    'Check your internet connection, then try again.';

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
      message ?? 'Call setup got stuck at "$step" for ${timeout.inSeconds}s.',
    ),
  );
}

/// Turn any error raised during call setup into text a person can act on.
String describeCallError(Object error) {
  if (error is CallSetupException) return error.message;
  if (error is TimeoutException) {
    return 'The call timed out. Check your internet connection and try again.';
  }
  if (error is FirebaseException) {
    final isRtdb = error.plugin == 'firebase_database';
    final target = isRtdb ? 'Realtime Database' : 'Firestore';
    switch (error.code) {
      case 'permission-denied':
        return 'Firebase rejected the call ($target permission denied). '
            'The ${isRtdb ? 'database' : 'Firestore'} security rules for '
            '${isRtdb ? '/calls' : 'callSessions'} are not published or do not '
            'allow signed-in members.';
      case 'unavailable':
      case 'network-error':
        return callServerUnreachableMessage;
      case 'unauthenticated':
        return 'You are signed out. Sign in again and retry the call.';
      default:
        return '$target error (${error.code}): ${error.message ?? 'unknown'}';
    }
  }
  var text = error.toString();
  for (final prefix in ['Exception: ', 'Bad state: ', 'StateError: ']) {
    if (text.startsWith(prefix)) text = text.substring(prefix.length);
  }
  return text;
}

String connectTimeoutMessage({String? candidateSummary}) {
  final summary =
      candidateSummary == null ? '' : ' (network check: $candidateSummary)';
  return 'The call was answered but audio could not connect$summary. '
      'FamilyLine currently uses STUN only, so two phones on strict or '
      'cellular networks often cannot reach each other. Try both phones on '
      'Wi-Fi.';
}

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

  bool get showSpinner =>
      phase == CallPhase.preparing ||
      phase == CallPhase.ringing ||
      phase == CallPhase.connecting;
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
      title: 'Call failed',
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

  if (ringTimedOut || status == CallSessionStatus.noAnswer) {
    return CallUiState(
      phase: CallPhase.noAnswer,
      title: 'No answer',
      detail: '$peerName did not pick up. Try sending them a message.',
    );
  }

  if (status == CallSessionStatus.skipped) {
    return const CallUiState(phase: CallPhase.ended, title: 'Call skipped');
  }

  if (status == CallSessionStatus.ended) {
    if (!answered && isCaller) {
      return CallUiState(
        phase: CallPhase.declined,
        title: 'Call declined',
        detail: '$peerName declined or the call was cancelled.',
      );
    }
    return const CallUiState(phase: CallPhase.ended, title: 'Call ended');
  }

  if (rtc == WebRtcCallStatus.failed) {
    return const CallUiState(
      phase: CallPhase.failed,
      title: 'Call failed',
      detail: 'The connection failed. Please try again.',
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
          ? '$peerName answered. Setting up audio…'
          : 'Setting up audio…',
    );
  }

  if (rtc == WebRtcCallStatus.ringing && isCaller) {
    final delivered = session?.deliveredAt != null;
    return CallUiState(
      phase: CallPhase.ringing,
      title: delivered ? 'Ringing…' : 'Calling…',
      detail: delivered
          ? '$peerName\'s phone is ringing.'
          : 'Trying to reach $peerName\'s phone. It may be off or offline.',
    );
  }

  return CallUiState(
    phase: CallPhase.preparing,
    title: isCaller ? 'Calling…' : 'Connecting…',
    detail: stage,
  );
}

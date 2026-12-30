import 'dart:async';

import 'package:familyline/models/call_session_model.dart';
import 'package:familyline/services/call_diagnostics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:familyline/services/quick_reply.dart';
import 'package:flutter_test/flutter_test.dart';

CallSessionModel session({
  CallSessionStatus status = CallSessionStatus.ringing,
  int? deliveredAt,
  int? answeredAt,
}) {
  return CallSessionModel(
    id: 'call-1',
    groupId: 'g1',
    callerUid: 'caller',
    callerName: 'Caller',
    receiverUid: 'callee',
    receiverName: 'Grandma',
    receiverUids: const ['callee'],
    type: CallType.voice,
    status: status,
    startedAt: 1000,
    deliveredAt: deliveredAt,
    answeredAt: answeredAt,
  );
}

CallUiState caller({
  WebRtcCallStatus? rtc,
  CallSessionModel? s,
  String? failure,
  String? stage,
  bool ringTimedOut = false,
  QuickReply? reply,
}) {
  return resolveCallUiState(
    isCaller: true,
    peerName: 'Grandma',
    rtc: rtc,
    session: s,
    failure: failure,
    stage: stage,
    ringTimedOut: ringTimedOut,
    reply: reply,
  );
}

void main() {
  group('resolveCallUiState (caller)', () {
    test('shows the quick reply of someone who declined', () {
      final ui = caller(s: session(status: CallSessionStatus.ended), reply: QuickReply.later);
      expect(ui.phase, CallPhase.declined);
      expect(ui.title, 'Reply from Grandma');
      expect(ui.detail, startsWith('Grandma isn’t available now'));
    });

    test('shows setup stage while preparing instead of a bare spinner', () {
      final ui = caller(
        rtc: WebRtcCallStatus.connecting,
        s: session(),
        stage: 'Reaching call server…',
      );
      expect(ui.phase, CallPhase.preparing);
      expect(ui.title, 'Calling…');
      expect(ui.detail, 'Reaching call server…');
      expect(ui.showSpinner, isTrue);
    });

    test('says the callee phone has not been reached until delivered', () {
      final ui = caller(rtc: WebRtcCallStatus.ringing, s: session());
      expect(ui.phase, CallPhase.ringing);
      expect(ui.title, 'Calling…');
      expect(ui.detail, contains('Trying to reach'));
      expect(ui.detail, contains('open FamilyLine'));
      expect(ui.showSpinner, isFalse, reason: 'it is waiting for a person');
    });

    test('says Ringing once the callee device acknowledged the call', () {
      final ui = caller(
        rtc: WebRtcCallStatus.ringing,
        s: session(deliveredAt: 1500),
      );
      expect(ui.title, 'Ringing…');
      expect(ui.detail, contains('is ringing'));
    });

    test('answered but not yet connected is Connecting with detail', () {
      final ui = caller(
        rtc: WebRtcCallStatus.ringing,
        s: session(status: CallSessionStatus.active, answeredAt: 2000),
      );
      expect(ui.phase, CallPhase.connecting);
      expect(ui.title, 'Connecting…');
      expect(ui.showSpinner, isTrue);
    });

    test('a failure always wins and is terminal, never a spinner', () {
      final ui = caller(
        rtc: WebRtcCallStatus.failed,
        s: session(status: CallSessionStatus.active, answeredAt: 2000),
        failure: 'Could not reach the call server',
      );
      expect(ui.phase, CallPhase.failed);
      expect(ui.title, 'The call didn’t work');
      expect(ui.detail, 'Could not reach the call server');
      expect(ui.isTerminal, isTrue);
      expect(ui.showSpinner, isFalse);
    });

    test('webrtc failed without a reason is still terminal', () {
      final ui = caller(
        rtc: WebRtcCallStatus.failed,
        s: session(status: CallSessionStatus.active, answeredAt: 2000),
      );
      expect(ui.phase, CallPhase.failed);
      expect(ui.isTerminal, isTrue);
    });

    test('ring timeout becomes No answer', () {
      final ui = caller(
        rtc: WebRtcCallStatus.ringing,
        s: session(),
        ringTimedOut: true,
      );
      expect(ui.phase, CallPhase.noAnswer);
      expect(ui.title, 'No answer');
      expect(ui.detail, contains('didn’t ring'));
      expect(ui.isTerminal, isTrue);
    });

    test('No answer explains why the phone stayed silent, but not a block', () {
      String? detail(String? outcome) => resolveCallUiState(
            isCaller: true,
            peerName: 'Ghada',
            rtc: WebRtcCallStatus.ringing,
            session: session(),
            ringTimedOut: true,
            ringOutcome: outcome,
          ).detail;
      expect(detail('no-phone'), contains('allow notifications'));
      expect(detail('failed'), contains('Code: failed'));
      expect(detail('blocked'), detail(null));
    });

    test('No answer from a phone that rang says they didn’t pick up', () {
      final ui = caller(
        rtc: WebRtcCallStatus.ringing,
        s: session(deliveredAt: 1500),
        ringTimedOut: true,
      );
      expect(ui.detail, contains('didn’t pick up'));
    });

    test('callee declining before answer is Call declined', () {
      final ui = caller(
        rtc: WebRtcCallStatus.ringing,
        s: session(status: CallSessionStatus.ended),
      );
      expect(ui.phase, CallPhase.declined);
    });

    test('declining on the website is also Call declined', () {
      final ui = caller(
        rtc: WebRtcCallStatus.ringing,
        s: session(status: CallSessionStatus.skipped),
      );
      expect(ui.phase, CallPhase.declined);
    });

    test('connected wins over a stale ringing session', () {
      final ui = caller(
        rtc: WebRtcCallStatus.active,
        s: session(status: CallSessionStatus.active, answeredAt: 2000),
      );
      expect(ui.phase, CallPhase.connected);
      expect(ui.isTerminal, isFalse);
    });
  });

  group('resolveCallUiState (callee)', () {
    test('callee shows Connecting while answering', () {
      final ui = resolveCallUiState(
        isCaller: false,
        peerName: 'Caller',
        rtc: WebRtcCallStatus.connecting,
        session: session(status: CallSessionStatus.active, answeredAt: 2000),
        stage: 'Waiting for the caller…',
      );
      expect(ui.phase, CallPhase.connecting);
      expect(ui.title, 'Connecting…');
    });

    test('callee sees Call ended if the caller hangs up', () {
      final ui = resolveCallUiState(
        isCaller: false,
        peerName: 'Caller',
        rtc: WebRtcCallStatus.connecting,
        session: session(status: CallSessionStatus.ended, answeredAt: 2000),
      );
      expect(ui.phase, CallPhase.ended);
    });
  });

  test('a call the other person ended is over even while audio is linked', () {
    final ui = resolveCallUiState(
      isCaller: false,
      peerName: 'Caller',
      rtc: WebRtcCallStatus.active,
      session: session(status: CallSessionStatus.ended, answeredAt: 2000),
    );
    expect(ui.phase, CallPhase.ended);
  });

  group('describeCallError', () {
    test('a refused write is explained without technical words', () {
      for (final plugin in ['firebase_database', 'cloud_firestore']) {
        final text = describeCallError(
          FirebaseException(plugin: plugin, code: 'permission-denied'),
        );
        expect(text, contains('try again'));
        expect(text, isNot(matches(RegExp('Firebase|Firestore|Database|rules'))));
      }
    });

    test('maps unavailable to the unreachable-server message', () {
      expect(
        describeCallError(
          FirebaseException(plugin: 'firebase_database', code: 'unavailable'),
        ),
        callServerUnreachableMessage,
      );
    });

    test('uses CallSetupException message and hides anything technical', () {
      expect(describeCallError(CallSetupException('x', 'boom')), 'boom');
      expect(describeCallError(Exception('This call has already ended.')),
          'This call has already ended.');
      expect(describeCallError(StateError('nope')), isNot(contains('nope')));
    });
  });

  group('withStepTimeout', () {
    test('turns a hung step into a named CallSetupException', () async {
      final never = Completer<void>().future;
      await expectLater(
        withStepTimeout(
          'write offer to RTDB',
          never,
          const Duration(milliseconds: 20),
          message: callServerUnreachableMessage,
        ),
        throwsA(
          isA<CallSetupException>()
              .having((e) => e.step, 'step', 'write offer to RTDB')
              .having((e) => e.message, 'message', callServerUnreachableMessage),
        ),
      );
    });

    test('default message is plain, and the step is kept for the log', () async {
      await expectLater(
        withStepTimeout(
          'createOffer',
          Completer<void>().future,
          const Duration(milliseconds: 20),
        ),
        throwsA(isA<CallSetupException>().having(
          (e) => (e.step, e.message),
          'step and message',
          ('createOffer', 'The call took too long to start. Please try again.'),
        )),
      );
    });

    test('passes through results that finish in time', () async {
      expect(
        await withStepTimeout('ok', Future.value(7), const Duration(seconds: 1)),
        7,
      );
    });
  });

  group('IceCandidateStats', () {
    test('counts candidate types and summarises them', () {
      final stats = IceCandidateStats()
        ..add('candidate:1 1 udp 1 10.0.0.2 5000 typ host')
        ..add('candidate:2 1 udp 1 1.2.3.4 5000 typ srflx raddr 10.0.0.2')
        ..add('candidate:3 1 udp 1 5.6.7.8 5000 typ relay');
      expect(stats.summary, 'host=1 srflx=1 relay=1');
      stats.reset();
      expect(stats.summary, 'host=0 srflx=0 relay=0');
    });
  });

  group('CallSessionModel deliveredAt', () {
    test('round-trips through Firestore map', () {
      final model = session(deliveredAt: 1234);
      final map = model.toFirestore();
      expect(map['deliveredAt'], 1234);
      expect(CallSessionModel.fromFirestore(map, 'call-1').deliveredAt, 1234);
    });

    test('is omitted until the callee device acknowledges', () {
      expect(session().toFirestore().containsKey('deliveredAt'), isFalse);
    });
  });
}

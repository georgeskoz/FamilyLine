import 'package:familyline/core/constants.dart';
import 'package:familyline/models/call_session_model.dart';
import 'package:familyline/services/call_signaling.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('decodeCallSignalPayload', () {
    test('parses JSON string offer', () {
      const raw = '{"type":"offer","sdp":"v=0"}';
      expect(decodeCallSignalPayload(raw)?['type'], 'offer');
      expect(decodeCallSignalPayload(raw)?['sdp'], 'v=0');
    });

    test('parses map payload', () {
      final data = decodeCallSignalPayload({'type': 'answer', 'sdp': 'v=0'});
      expect(data?['type'], 'answer');
    });

    test('returns null for empty or invalid values', () {
      expect(decodeCallSignalPayload(null), isNull);
      expect(decodeCallSignalPayload(''), isNull);
      expect(decodeCallSignalPayload('not-json'), isNull);
    });
  });

  group('iceCandidateFromSignal', () {
    test('reads flutter_webrtc flat candidate', () {
      final ice = iceCandidateFromSignal({
        'candidate': 'candidate:1 1 UDP 123 1.1.1.1 12345 typ srflx',
        'sdpMid': '0',
        'sdpMLineIndex': 0,
      });
      expect(ice?.candidate, contains('typ srflx'));
      expect(ice?.sdpMid, '0');
      expect(ice?.sdpMLineIndex, 0);
    });

    test('reads simple-peer nested candidate', () {
      final ice = iceCandidateFromSignal({
        'type': 'candidate',
        'candidate': {
          'candidate': 'candidate:2 1 UDP 123 2.2.2.2 3478 typ relay',
          'sdpMid': '0',
          'sdpMLineIndex': 1,
        },
      });
      expect(ice?.candidate, contains('typ relay'));
      expect(ice?.sdpMid, '0');
      expect(ice?.sdpMLineIndex, 1);
    });

    test('ignores empty candidate', () {
      expect(iceCandidateFromSignal({'candidate': ''}), isNull);
    });
  });

  group('isFreshIncomingCall', () {
    CallSessionModel call({
      CallSessionStatus status = CallSessionStatus.ringing,
      String caller = 'caller',
      String receiver = 'me',
      int startedAt = 1_000,
    }) {
      return CallSessionModel(
        id: 'c1',
        groupId: 'g1',
        callerUid: caller,
        callerName: 'A',
        receiverUid: receiver,
        receiverUids: [receiver],
        type: CallType.voice,
        status: status,
        startedAt: startedAt,
      );
    }

    test('accepts a recent ringing call for the local receiver', () {
      expect(
        isFreshIncomingCall(call(), 'me', nowMs: 1_000 + callRingTimeoutMs),
        isTrue,
      );
    });

    test('rejects ended, self, other-user, and stale calls', () {
      expect(
        isFreshIncomingCall(
          call(status: CallSessionStatus.active),
          'me',
          nowMs: 1_500,
        ),
        isFalse,
      );
      expect(
        isFreshIncomingCall(call(caller: 'me'), 'me', nowMs: 1_500),
        isFalse,
      );
      expect(
        isFreshIncomingCall(call(receiver: 'other'), 'me', nowMs: 1_500),
        isFalse,
      );
      expect(
        isFreshIncomingCall(
          call(),
          'me',
          nowMs: 1_000 + callRingTimeoutMs + 1,
        ),
        isFalse,
      );
    });
  });
}

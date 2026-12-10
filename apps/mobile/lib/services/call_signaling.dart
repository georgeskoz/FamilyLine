import 'dart:convert';

import '../core/constants.dart';
import '../models/call_session_model.dart';

/// Decode an RTDB signaling payload written as a JSON string or map.
Map<String, dynamic>? decodeCallSignalPayload(Object? value) {
  if (value == null) return null;
  try {
    if (value is String) {
      if (value.isEmpty) return null;
      final decoded = jsonDecode(value);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      return null;
    }
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
  } catch (_) {
    return null;
  }
  return null;
}

class IceCandidatePayload {
  const IceCandidatePayload({
    required this.candidate,
    this.sdpMid,
    this.sdpMLineIndex,
  });

  final String candidate;
  final String? sdpMid;
  final int? sdpMLineIndex;
}

/// Accept flutter_webrtc's flat ICE or simple-peer's nested `candidate` object.
IceCandidatePayload? iceCandidateFromSignal(Map<String, dynamic> data) {
  final raw = data['candidate'];
  if (raw is String) {
    if (raw.isEmpty) return null;
    return IceCandidatePayload(
      candidate: raw,
      sdpMid: data['sdpMid'] as String?,
      sdpMLineIndex: (data['sdpMLineIndex'] as num?)?.toInt(),
    );
  }
  if (raw is Map) {
    final nested = Map<String, dynamic>.from(raw);
    final candidate = nested['candidate'] as String?;
    if (candidate == null || candidate.isEmpty) return null;
    return IceCandidatePayload(
      candidate: candidate,
      sdpMid: (nested['sdpMid'] ?? data['sdpMid']) as String?,
      sdpMLineIndex:
          ((nested['sdpMLineIndex'] ?? data['sdpMLineIndex']) as num?)?.toInt(),
    );
  }
  return null;
}

bool isFreshIncomingCall(
  CallSessionModel call,
  String localUid, {
  required int nowMs,
  int maxAgeMs = callRingTimeoutMs,
}) {
  if (call.status != CallSessionStatus.ringing) return false;
  if (call.callerUid == localUid) return false;
  final isReceiver =
      call.receiverUid == localUid || call.receiverUids.contains(localUid);
  if (!isReceiver) return false;
  return nowMs - call.startedAt <= maxAgeMs;
}

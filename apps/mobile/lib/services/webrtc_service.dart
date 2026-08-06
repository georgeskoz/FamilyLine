import 'dart:async';
import 'dart:convert';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../core/constants.dart';
import '../models/call_session_model.dart';

enum WebRtcCallStatus { ringing, active, ended }

class WebRtcService {
  WebRtcService(this._rtdb);

  final FirebaseDatabase _rtdb;

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  final _remoteStreamController = StreamController<MediaStream?>.broadcast();
  final _statusController = StreamController<WebRtcCallStatus>.broadcast();

  Stream<MediaStream?> get remoteStream => _remoteStreamController.stream;
  Stream<WebRtcCallStatus> get status => _statusController.stream;

  MediaStream? get localStream => _localStream;
  MediaStream? get remoteStreamValue => _remoteStream;

  String _callPath(String callId) => 'calls/$callId';

  Future<MediaStream> _getUserMedia(CallType type) async {
    final constraints = {
      'audio': true,
      'video': type == CallType.video
          ? {
              'facingMode': 'user',
              'width': 640,
              'height': 480,
            }
          : false,
    };
    return navigator.mediaDevices.getUserMedia(constraints);
  }

  Future<void> startCall({
    required String callId,
    required String uid,
    required CallType callType,
  }) async {
    await _setupPeer(callId: callId, uid: uid, isInitiator: true, callType: callType);
    final offer = await _peerConnection!.createOffer();
    await _peerConnection!.setLocalDescription(offer);
    await _rtdb.ref('${_callPath(callId)}/offer').set(jsonEncode({
      'type': offer.type,
      'sdp': offer.sdp,
    }));
    _listenForAnswer(callId);
    _listenForRemoteCandidates(callId, uid, isInitiator: true);
    _statusController.add(WebRtcCallStatus.ringing);
  }

  Future<void> answerCall({
    required String callId,
    required String uid,
    required CallType callType,
  }) async {
    await _setupPeer(callId: callId, uid: uid, isInitiator: false, callType: callType);
    final offerSnap = await _rtdb.ref('${_callPath(callId)}/offer').get();
    if (!offerSnap.exists) return;
    final offerData = jsonDecode(offerSnap.value as String) as Map<String, dynamic>;
    await _peerConnection!.setRemoteDescription(
      RTCSessionDescription(offerData['sdp'] as String, offerData['type'] as String),
    );
    final answer = await _peerConnection!.createAnswer();
    await _peerConnection!.setLocalDescription(answer);
    await _rtdb.ref('${_callPath(callId)}/answer').set(jsonEncode({
      'type': answer.type,
      'sdp': answer.sdp,
    }));
    _listenForRemoteCandidates(callId, uid, isInitiator: false);
    _statusController.add(WebRtcCallStatus.ringing);
  }

  Future<void> _setupPeer({
    required String callId,
    required String uid,
    required bool isInitiator,
    required CallType callType,
  }) async {
    _localStream = await _getUserMedia(callType);
    _peerConnection = await createPeerConnection({
      'iceServers': stunServers,
    });

    for (final track in _localStream!.getTracks()) {
      await _peerConnection!.addTrack(track, _localStream!);
    }

    _peerConnection!.onIceCandidate = (candidate) {
      if (candidate.candidate == null) return;
      final ref = _rtdb.ref('${_callPath(callId)}/candidates/$uid').push();
      ref.set(jsonEncode({
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      }));
    };

    _peerConnection!.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams.first;
        _remoteStreamController.add(_remoteStream);
        _statusController.add(WebRtcCallStatus.active);
      }
    };

    _peerConnection!.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _statusController.add(WebRtcCallStatus.active);
      }
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        _statusController.add(WebRtcCallStatus.ended);
      }
    };
  }

  void _listenForAnswer(String callId) {
    _rtdb.ref('${_callPath(callId)}/answer').onValue.listen((event) async {
      if (event.snapshot.value == null || _peerConnection == null) return;
      final answerData =
          jsonDecode(event.snapshot.value as String) as Map<String, dynamic>;
      await _peerConnection!.setRemoteDescription(
        RTCSessionDescription(
          answerData['sdp'] as String,
          answerData['type'] as String,
        ),
      );
    });
  }

  void _listenForRemoteCandidates(
    String callId,
    String localUid, {
    required bool isInitiator,
  }) {
    final remotePath = isInitiator
        ? '${_callPath(callId)}/candidates'
        : '${_callPath(callId)}/candidates';
    _rtdb.ref(remotePath).onChildAdded.listen((event) async {
      if (_peerConnection == null) return;
      final key = event.snapshot.key;
      if (key == null || key.startsWith(localUid)) return;
      final value = event.snapshot.value;
      if (value == null) return;
      final data = jsonDecode(value as String) as Map<String, dynamic>;
      await _peerConnection!.addCandidate(
        RTCIceCandidate(
          data['candidate'] as String?,
          data['sdpMid'] as String?,
          data['sdpMLineIndex'] as int?,
        ),
      );
    });
  }

  Future<void> toggleMute(bool muted) async {
    for (final track in _localStream?.getAudioTracks() ?? []) {
      track.enabled = !muted;
    }
  }

  Future<void> toggleCamera(bool enabled) async {
    for (final track in _localStream?.getVideoTracks() ?? []) {
      track.enabled = enabled;
    }
  }

  Future<void> switchCamera() async {
    await Helper.switchCamera(_localStream!.getVideoTracks().first);
  }

  Future<void> endCall(String callId) async {
    _statusController.add(WebRtcCallStatus.ended);
    await _localStream?.dispose();
    await _peerConnection?.close();
    _localStream = null;
    _remoteStream = null;
    _peerConnection = null;
    try {
      await _rtdb.ref(_callPath(callId)).remove();
    } catch (e) {
      debugPrint('RTDB cleanup: $e');
    }
  }

  void dispose() {
    _remoteStreamController.close();
    _statusController.close();
  }
}

final webRtcServiceProvider = Provider<WebRtcService>((ref) {
  final service = WebRtcService(FirebaseDatabase.instance);
  ref.onDispose(service.dispose);
  return service;
});

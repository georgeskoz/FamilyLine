import 'dart:async';
import 'dart:convert';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../core/constants.dart';
import '../models/call_session_model.dart';
import 'call_permissions.dart';

enum WebRtcCallStatus { ringing, active, ended }

class WebRtcService {
  WebRtcService(this._rtdb);

  final FirebaseDatabase _rtdb;

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  final _remoteStreamController = StreamController<MediaStream?>.broadcast();
  final _statusController = StreamController<WebRtcCallStatus>.broadcast();
  final List<StreamSubscription<DatabaseEvent>> _rtdbSubscriptions = [];
  bool _pluginReady = false;

  Stream<MediaStream?> get remoteStream => _remoteStreamController.stream;
  Stream<WebRtcCallStatus> get status => _statusController.stream;

  MediaStream? get localStream => _localStream;
  MediaStream? get remoteStreamValue => _remoteStream;

  String _callPath(String callId) => 'calls/$callId';

  Future<void> _ensurePluginReady() async {
    if (_pluginReady) return;
    try {
      await WebRTC.initialize();
    } catch (e) {
      debugPrint('WebRTC.initialize: $e');
    }
    _pluginReady = true;
  }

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

  Map<String, dynamic>? _decodeSignalPayload(Object? value) {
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
    } catch (e) {
      debugPrint('RTDB decode: $e');
    }
    return null;
  }

  Future<void> startCall({
    required String callId,
    required String uid,
    required CallType callType,
  }) async {
    try {
      await _initWebRTC(
        callId: callId,
        uid: uid,
        callType: callType,
      );
      final pc = _peerConnection;
      if (pc == null) {
        throw StateError('Call connection was not created.');
      }
      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      await _writeSignal('${_callPath(callId)}/offer', {
        'type': offer.type,
        'sdp': offer.sdp,
      });
      _listenForAnswer(callId);
      _listenForRemoteCandidates(callId, uid);
      _statusController.add(WebRtcCallStatus.ringing);
    } catch (e) {
      debugPrint('startCall failed: $e');
      await _cleanupLocalMedia();
      rethrow;
    }
  }

  Future<void> answerCall({
    required String callId,
    required String uid,
    required CallType callType,
  }) async {
    try {
      await _initWebRTC(
        callId: callId,
        uid: uid,
        callType: callType,
      );
      final pc = _peerConnection;
      if (pc == null) {
        throw StateError('Call connection was not created.');
      }

      final offerSnap = await _readSignal('${_callPath(callId)}/offer');
      if (offerSnap == null) {
        throw StateError('Call offer is no longer available.');
      }
      final sdp = offerSnap['sdp'] as String?;
      final type = offerSnap['type'] as String?;
      if (sdp == null || type == null) {
        throw StateError('Call offer is missing SDP data.');
      }

      await pc.setRemoteDescription(RTCSessionDescription(sdp, type));
      final answer = await pc.createAnswer();
      await pc.setLocalDescription(answer);
      await _writeSignal('${_callPath(callId)}/answer', {
        'type': answer.type,
        'sdp': answer.sdp,
      });
      _listenForRemoteCandidates(callId, uid);
      _statusController.add(WebRtcCallStatus.ringing);
    } catch (e) {
      debugPrint('answerCall failed: $e');
      await _cleanupLocalMedia();
      rethrow;
    }
  }

  Future<void> _initWebRTC({
    required String callId,
    required String uid,
    required CallType callType,
  }) async {
    final granted = await requestCallMediaPermissions();
    if (!granted) {
      throw CallPermissionDeniedException();
    }
    await _ensurePluginReady();
    await _setupPeer(
      callId: callId,
      uid: uid,
      callType: callType,
    );
  }

  Future<void> _setupPeer({
    required String callId,
    required String uid,
    required CallType callType,
  }) async {
    _localStream = await _getUserMedia(callType);
    _peerConnection = await createPeerConnection({
      'iceServers': stunServers,
    });

    final stream = _localStream;
    final pc = _peerConnection;
    if (stream == null || pc == null) {
      throw StateError('Unable to create the call connection.');
    }

    for (final track in stream.getTracks()) {
      await pc.addTrack(track, stream);
    }

    pc.onIceCandidate = (candidate) {
      if (candidate.candidate == null) return;
      unawaited(_writeSignal(
        '${_callPath(callId)}/candidates/$uid',
        {
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        },
        push: true,
      ));
    };

    pc.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams.first;
        _remoteStreamController.add(_remoteStream);
        _statusController.add(WebRtcCallStatus.active);
      }
    };

    pc.onConnectionState = (state) {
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

  Future<void> _writeSignal(
    String path,
    Map<String, Object?> payload, {
    bool push = false,
  }) async {
    try {
      final ref = push ? _rtdb.ref(path).push() : _rtdb.ref(path);
      await ref.set(jsonEncode(payload));
    } catch (e) {
      debugPrint('RTDB write $path: $e');
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> _readSignal(String path) async {
    try {
      final snap = await _rtdb.ref(path).get();
      if (!snap.exists || snap.value == null) return null;
      return _decodeSignalPayload(snap.value);
    } catch (e) {
      debugPrint('RTDB read $path: $e');
      return null;
    }
  }

  void _listenForAnswer(String callId) {
    try {
      final sub = _rtdb.ref('${_callPath(callId)}/answer').onValue.listen(
        (event) async {
          try {
            final pc = _peerConnection;
            if (event.snapshot.value == null || pc == null) return;
            final answerData = _decodeSignalPayload(event.snapshot.value);
            if (answerData == null) return;
            final sdp = answerData['sdp'] as String?;
            final type = answerData['type'] as String?;
            if (sdp == null || type == null) return;
            await pc.setRemoteDescription(RTCSessionDescription(sdp, type));
          } catch (e) {
            debugPrint('RTDB answer: $e');
          }
        },
        onError: (Object e) => debugPrint('RTDB answer listen: $e'),
      );
      _rtdbSubscriptions.add(sub);
    } catch (e) {
      debugPrint('RTDB answer subscribe: $e');
    }
  }

  void _listenForRemoteCandidates(String callId, String localUid) {
    try {
      final sub = _rtdb.ref('${_callPath(callId)}/candidates').onChildAdded.listen(
        (uidEvent) {
          try {
            final remoteUid = uidEvent.snapshot.key;
            if (remoteUid == null || remoteUid == localUid) return;

            final childSub = uidEvent.snapshot.ref.onChildAdded.listen(
              (candEvent) async {
                try {
                  final pc = _peerConnection;
                  if (pc == null) return;
                  final data = _decodeSignalPayload(candEvent.snapshot.value);
                  if (data == null) return;
                  final candidate = data['candidate'] as String?;
                  if (candidate == null || candidate.isEmpty) return;
                  await pc.addCandidate(
                    RTCIceCandidate(
                      candidate,
                      data['sdpMid'] as String?,
                      (data['sdpMLineIndex'] as num?)?.toInt(),
                    ),
                  );
                } catch (e) {
                  debugPrint('RTDB remote candidate: $e');
                }
              },
              onError: (Object e) => debugPrint('RTDB candidate child: $e'),
            );
            _rtdbSubscriptions.add(childSub);
          } catch (e) {
            debugPrint('RTDB candidate uid: $e');
          }
        },
        onError: (Object e) => debugPrint('RTDB candidates listen: $e'),
      );
      _rtdbSubscriptions.add(sub);
    } catch (e) {
      debugPrint('RTDB candidates subscribe: $e');
    }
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
    final videoTracks = _localStream?.getVideoTracks() ?? [];
    if (videoTracks.isEmpty) return;
    await Helper.switchCamera(videoTracks.first);
  }

  Future<void> _cleanupLocalMedia() async {
    await _cancelRtdbSubscriptions();
    await _localStream?.dispose();
    await _peerConnection?.close();
    _localStream = null;
    _remoteStream = null;
    _peerConnection = null;
  }

  Future<void> _cancelRtdbSubscriptions() async {
    for (final sub in _rtdbSubscriptions) {
      await sub.cancel();
    }
    _rtdbSubscriptions.clear();
  }

  Future<void> endCall(String callId) async {
    _statusController.add(WebRtcCallStatus.ended);
    await _cleanupLocalMedia();
    try {
      await _rtdb.ref(_callPath(callId)).remove();
    } catch (e) {
      debugPrint('RTDB cleanup: $e');
    }
  }

  void dispose() {
    unawaited(_cancelRtdbSubscriptions());
    _remoteStreamController.close();
    _statusController.close();
  }
}

final webRtcServiceProvider = Provider<WebRtcService>((ref) {
  final service = WebRtcService(FirebaseDatabase.instance);
  ref.onDispose(service.dispose);
  return service;
});

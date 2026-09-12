import 'dart:async';
import 'dart:convert';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../core/constants.dart';
import '../models/call_session_model.dart';
import 'call_permissions.dart';

enum WebRtcCallStatus { idle, connecting, ringing, active, ended, failed }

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
  String? _lastError;

  Stream<MediaStream?> get remoteStream => _remoteStreamController.stream;
  Stream<WebRtcCallStatus> get status => _statusController.stream;

  MediaStream? get localStream => _localStream;
  MediaStream? get remoteStreamValue => _remoteStream;
  String? get lastError => _lastError;

  String _callPath(String callId) => 'calls/$callId';

  void _log(String step, [Object? detail]) {
    final msg = detail == null ? '[WebRTC] $step' : '[WebRTC] $step → $detail';
    debugPrint(msg);
    // ignore: avoid_print
    print(msg);
  }

  Future<T> _step<T>(String name, Future<T> Function() action) async {
    _log('START: $name');
    try {
      final result = await action();
      _log('OK: $name');
      return result;
    } catch (e, stack) {
      _lastError = '$name failed: $e';
      _log('FAIL: $name', e);
      _log('STACK: $name', stack);
      rethrow;
    }
  }

  Future<void> _ensurePluginReady() async {
    if (_pluginReady) {
      _log('Plugin already ready');
      return;
    }
    await _step('WebRTC.initialize()', () async {
      try {
        await WebRTC.initialize();
      } catch (e) {
        // Some flutter_webrtc versions throw if already initialized.
        _log('WebRTC.initialize non-fatal', e);
      }
    });
    _pluginReady = true;
  }

  Future<MediaStream> _getUserMedia(CallType type) async {
    return _step('getUserMedia(${type.name})', () async {
      final constraints = <String, dynamic>{
        'audio': true,
        'video': type == CallType.video
            ? <String, dynamic>{
                'facingMode': 'user',
                'width': 640,
                'height': 480,
              }
            : false,
      };
      _log('getUserMedia constraints', constraints);
      final stream = await navigator.mediaDevices.getUserMedia(constraints);
      _log(
        'getUserMedia tracks',
        'audio=${stream.getAudioTracks().length} video=${stream.getVideoTracks().length}',
      );
      return stream;
    });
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
      _log('RTDB decode failed', e);
    }
    return null;
  }

  /// Caller path: permissions must already be granted by the UI.
  Future<void> startCall({
    required String callId,
    required String uid,
    required CallType callType,
  }) async {
    _statusController.add(WebRtcCallStatus.connecting);
    try {
      await _initWebRTC(
        callId: callId,
        uid: uid,
        callType: callType,
        skipPermissionCheck: false,
      );
      final pc = _peerConnection;
      if (pc == null) {
        throw StateError('Call connection was not created.');
      }

      final offer = await _step('createOffer', () => pc.createOffer());
      await _step('setLocalDescription(offer)', () => pc.setLocalDescription(offer));
      await _step('write offer to RTDB', () => _writeSignal('${_callPath(callId)}/offer', {
            'type': offer.type,
            'sdp': offer.sdp,
          }));
      _listenForAnswer(callId);
      _listenForRemoteCandidates(callId, uid);
      _statusController.add(WebRtcCallStatus.ringing);
      _log('startCall complete');
    } catch (e, stack) {
      _lastError = e.toString();
      _log('startCall failed', e);
      _log('startCall stack', stack);
      _statusController.add(WebRtcCallStatus.failed);
      await _cleanupLocalMedia();
      rethrow;
    }
  }

  /// Callee path: permissions must already be granted by the UI.
  Future<void> answerCall({
    required String callId,
    required String uid,
    required CallType callType,
  }) async {
    _statusController.add(WebRtcCallStatus.connecting);
    try {
      await _initWebRTC(
        callId: callId,
        uid: uid,
        callType: callType,
        skipPermissionCheck: false,
      );
      final pc = _peerConnection;
      if (pc == null) {
        throw StateError('Call connection was not created.');
      }

      final offerSnap = await _step(
        'read offer from RTDB',
        () => _readSignal('${_callPath(callId)}/offer'),
      );
      if (offerSnap == null) {
        throw StateError('Call offer is no longer available.');
      }
      final sdp = offerSnap['sdp'] as String?;
      final type = offerSnap['type'] as String?;
      if (sdp == null || type == null) {
        throw StateError('Call offer is missing SDP data.');
      }

      await _step(
        'setRemoteDescription(offer)',
        () => pc.setRemoteDescription(RTCSessionDescription(sdp, type)),
      );
      final answer = await _step('createAnswer', () => pc.createAnswer());
      await _step(
        'setLocalDescription(answer)',
        () => pc.setLocalDescription(answer),
      );
      await _step('write answer to RTDB', () => _writeSignal('${_callPath(callId)}/answer', {
            'type': answer.type,
            'sdp': answer.sdp,
          }));
      _listenForRemoteCandidates(callId, uid);
      _statusController.add(WebRtcCallStatus.ringing);
      _log('answerCall complete');
    } catch (e, stack) {
      _lastError = e.toString();
      _log('answerCall failed', e);
      _log('answerCall stack', stack);
      _statusController.add(WebRtcCallStatus.failed);
      await _cleanupLocalMedia();
      rethrow;
    }
  }

  Future<void> _initWebRTC({
    required String callId,
    required String uid,
    required CallType callType,
    required bool skipPermissionCheck,
  }) async {
    if (!skipPermissionCheck) {
      final granted = await _step(
        'requestCallMediaPermissions',
        requestCallMediaPermissions,
      );
      if (!granted) {
        throw CallPermissionDeniedException();
      }
      _log('Permissions granted before peer connection');
    } else {
      _log('Skipping permission check (already granted by UI)');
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
    try {
      await _cleanupLocalMedia();
    } catch (e) {
      _log('pre-setup cleanup non-fatal', e);
    }

    _localStream = await _getUserMedia(callType);

    _peerConnection = await _step('createPeerConnection', () async {
      return createPeerConnection({
        'iceServers': stunServers,
        'sdpSemantics': 'unified-plan',
      });
    });

    final stream = _localStream;
    final pc = _peerConnection;
    if (stream == null || pc == null) {
      throw StateError('Unable to create the call connection.');
    }

    await _step('addLocalTracks', () async {
      for (final track in stream.getTracks()) {
        _log('addTrack', '${track.kind}:${track.id}');
        await pc.addTrack(track, stream);
      }
    });

    pc.onIceCandidate = (candidate) {
      try {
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
      } catch (e) {
        _log('onIceCandidate handler', e);
      }
    };

    pc.onTrack = (event) {
      try {
        _log('onTrack', 'streams=${event.streams.length}');
        if (event.streams.isNotEmpty) {
          _remoteStream = event.streams.first;
          _remoteStreamController.add(_remoteStream);
          _statusController.add(WebRtcCallStatus.active);
        }
      } catch (e) {
        _log('onTrack handler', e);
      }
    };

    pc.onConnectionState = (state) {
      try {
        _log('onConnectionState', state);
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          _statusController.add(WebRtcCallStatus.active);
        }
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
          _statusController.add(WebRtcCallStatus.ended);
        }
      } catch (e) {
        _log('onConnectionState handler', e);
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
      _log('RTDB write $path', e);
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> _readSignal(String path) async {
    try {
      final snap = await _rtdb.ref(path).get();
      if (!snap.exists || snap.value == null) return null;
      return _decodeSignalPayload(snap.value);
    } catch (e) {
      _log('RTDB read $path', e);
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
            _log('remote answer applied');
          } catch (e) {
            _log('RTDB answer handler', e);
          }
        },
        onError: (Object e) => _log('RTDB answer listen', e),
      );
      _rtdbSubscriptions.add(sub);
    } catch (e) {
      _log('RTDB answer subscribe', e);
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
                  _log('RTDB remote candidate', e);
                }
              },
              onError: (Object e) => _log('RTDB candidate child', e),
            );
            _rtdbSubscriptions.add(childSub);
          } catch (e) {
            _log('RTDB candidate uid', e);
          }
        },
        onError: (Object e) => _log('RTDB candidates listen', e),
      );
      _rtdbSubscriptions.add(sub);
    } catch (e) {
      _log('RTDB candidates subscribe', e);
    }
  }

  Future<void> toggleMute(bool muted) async {
    try {
      for (final track in _localStream?.getAudioTracks() ?? []) {
        track.enabled = !muted;
      }
    } catch (e) {
      _log('toggleMute', e);
    }
  }

  Future<void> toggleCamera(bool enabled) async {
    try {
      for (final track in _localStream?.getVideoTracks() ?? []) {
        track.enabled = enabled;
      }
    } catch (e) {
      _log('toggleCamera', e);
    }
  }

  Future<void> switchCamera() async {
    try {
      final videoTracks = _localStream?.getVideoTracks() ?? [];
      if (videoTracks.isEmpty) return;
      await Helper.switchCamera(videoTracks.first);
    } catch (e) {
      _log('switchCamera', e);
    }
  }

  Future<void> _cleanupLocalMedia() async {
    try {
      await _cancelRtdbSubscriptions();
    } catch (e) {
      _log('cancel subscriptions', e);
    }
    try {
      await _localStream?.dispose();
    } catch (e) {
      _log('dispose localStream', e);
    }
    try {
      await _peerConnection?.close();
    } catch (e) {
      _log('close peerConnection', e);
    }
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
    try {
      _statusController.add(WebRtcCallStatus.ended);
      await _cleanupLocalMedia();
      try {
        await _rtdb.ref(_callPath(callId)).remove();
      } catch (e) {
        _log('RTDB cleanup', e);
      }
    } catch (e) {
      _log('endCall', e);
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

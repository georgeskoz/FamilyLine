import 'dart:async';
import 'dart:convert';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../core/constants.dart';
import '../models/call_session_model.dart';
import 'call_diagnostics.dart';
import 'call_permissions.dart';
import 'call_signaling.dart';
import 'media_diagnostics.dart';

export 'call_diagnostics.dart' show WebRtcCallStatus;

class WebRtcService {
  WebRtcService(this._rtdb);

  final FirebaseDatabase _rtdb;

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  final _remoteStreamController = StreamController<MediaStream?>.broadcast();
  final _statusController = StreamController<WebRtcCallStatus>.broadcast();
  final List<StreamSubscription<DatabaseEvent>> _rtdbSubscriptions = [];
  final Set<String> _appliedCandidateKeys = {};
  final List<RTCIceCandidate> _pendingRemoteCandidates = [];
  final List<Map<String, Object?>> _pendingLocalCandidates = [];
  final _stageController = StreamController<String>.broadcast();
  final IceCandidateStats _iceStats = IceCandidateStats();
  bool _signalingReady = false;
  String? _signalCallId;
  String? _signalUid;
  String? _failureReason;
  String? _stage;
  bool _pluginReady = false;
  bool _remoteDescriptionSet = false;
  bool _answerApplied = false;
  String? _lastError;
  String? _activeCallId;
  final _mediaFlowController = StreamController<MediaFlowSnapshot>.broadcast();
  final _remoteTrackController = StreamController<MediaStreamTrack>.broadcast();
  Timer? _statsTimer;
  bool _statsInFlight = false;
  MediaFlowSnapshot _mediaFlow = MediaFlowSnapshot.empty;
  String? _lastFlowLog;
  String _iceState = 'new';
  String _connectionState = 'new';
  String _localSdpSummary = 'none';
  String _remoteSdpSummary = 'none';
  String _transceiverSummary = 'none';
  final List<MediaStreamTrack> _remoteTracks = [];
  DateTime? _mediaConnectedAt;
  ({String callId, Future<void> done})? _answering;

  /// Whether this phone's microphone is muted. The call screen and the
  /// iPhone's own call screen can both change it.
  final ValueNotifier<bool> muted = ValueNotifier(false);

  Stream<MediaStream?> get remoteStream => _remoteStreamController.stream;
  Stream<WebRtcCallStatus> get status => _statusController.stream;
  Stream<String> get stageStream => _stageController.stream;
  Stream<MediaFlowSnapshot> get mediaFlowStream => _mediaFlowController.stream;

  /// Fires for every remote track (audio and video) as it arrives.
  Stream<MediaStreamTrack> get remoteTrackStream =>
      _remoteTrackController.stream;

  MediaFlowSnapshot get mediaFlow => _mediaFlow;
  String get iceState => _iceState;
  String get connectionState => _connectionState;
  String get localSdpSummary => _localSdpSummary;
  String get remoteSdpSummary => _remoteSdpSummary;
  String get transceiverSummary => _transceiverSummary;
  bool get iceConnected =>
      _iceState == 'connected' ||
      _iceState == 'completed' ||
      _connectionState == 'connected';
  int get secondsSinceMediaConnected {
    final at = _mediaConnectedAt;
    return at == null ? 0 : DateTime.now().difference(at).inSeconds;
  }

  List<MediaStreamTrack> get remoteTracks => List.unmodifiable(_remoteTracks);
  MediaStreamTrack? get remoteVideoTrack {
    for (final t in _remoteTracks) {
      if (t.kind == 'video') return t;
    }
    return null;
  }

  MediaStreamTrack? get localVideoTrack {
    final tracks = _localStream?.getVideoTracks() ?? const [];
    return tracks.isEmpty ? null : tracks.first;
  }

  MediaStream? get localStream => _localStream;
  MediaStream? get remoteStreamValue => _remoteStream;
  String? get lastError => _lastError;
  String? get failureReason => _failureReason;
  String? get currentStage => _stage;
  String get candidateSummary => _iceStats.summary;
  String? get activeCallId => _activeCallId;
  bool get hasPeer => _peerConnection != null;

  String _callPath(String callId) => 'calls/$callId';

  void _log(String step, [Object? detail]) {
    final msg = detail == null ? '[WebRTC] $step' : '[WebRTC] $step → $detail';
    debugPrint(msg);
    // ignore: avoid_print
    print(msg);
  }

  void _setStage(String label) {
    _stage = label;
    if (!_stageController.isClosed) _stageController.add(label);
  }

  void _fail(String reason) {
    if (_failureReason != null) return;
    _failureReason = reason;
    _lastError = reason;
    _log('FAILED', reason);
    if (!_statusController.isClosed) {
      _statusController.add(WebRtcCallStatus.failed);
    }
  }

  Future<T> _step<T>(
    String name,
    Future<T> Function() action, {
    String? stageLabel,
    Duration? timeout,
    String? timeoutMessage,
  }) async {
    _log('START: $name');
    if (stageLabel != null) _setStage(stageLabel);
    try {
      var future = action();
      if (timeout != null) {
        future = withStepTimeout(name, future, timeout, message: timeoutMessage);
      }
      final result = await future;
      _log('OK: $name');
      return result;
    } catch (e, stack) {
      _lastError = '$name failed: $e';
      _log('FAIL: $name', e);
      _log('STACK: $name', stack);
      rethrow;
    }
  }

  /// RTDB `set()` never completes while the client is offline, which used to
  /// leave the caller on "Connecting…" forever. Prove the socket is up first.
  Future<void> _ensureSignalingOnline() async {
    await _step(
      'connect to call server',
      () async {
        _rtdb.goOnline();
        await _rtdb
            .ref('.info/connected')
            .onValue
            .map((event) => event.snapshot.value == true)
            .firstWhere((connected) => connected);
      },
      stageLabel: 'Reaching call server…',
      timeout: signalingTimeouts.signalingOnline,
      timeoutMessage: callServerUnreachableMessage,
    );
  }

  /// Name the only people allowed to read or write this call's signaling. Must
  /// run before the callSessions document is created: the callee may answer as
  /// soon as that appears.
  Future<void> registerParticipants(String callId, List<String> uids) async {
    await _ensureSignalingOnline();
    await _step(
      'register call participants',
      () => _rtdb
          .ref('${_callPath(callId)}/participants')
          .set({for (final uid in uids) uid: true}),
      timeout: signalingTimeouts.signalingWrite,
      timeoutMessage: callServerUnreachableMessage,
    );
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

  Future<void> _configureAudioSession() async {
    try {
      await Helper.setSpeakerphoneOn(true).timeout(const Duration(seconds: 3));
    } catch (e) {
      _log('setSpeakerphoneOn non-fatal', e);
    }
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
                // Required: without it the iOS plugin asks the camera for 0
                // frames per second.
                'frameRate': 30,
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
    },
        stageLabel: 'Starting microphone…',
        timeout: signalingTimeouts.userMedia,
        timeoutMessage:
            'The microphone/camera did not start within 20 seconds. Close other apps using them and try again.');
  }

  /// Caller path: permissions must already be granted by the UI.
  Future<void> startCall({
    required String callId,
    required String uid,
    required CallType callType,
  }) async {
    _resetCallState();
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

      await _ensureSignalingOnline();
      _signalCallId = callId;
      _signalUid = uid;
      _listenForAnswer(callId);
      _listenForRemoteCandidates(callId, uid);

      final offer = await _step(
        'createOffer',
        () => pc.createOffer(),
        stageLabel: 'Preparing call…',
        timeout: signalingTimeouts.sdp,
      );
      _localSdpSummary = summarizeSdp(offer.sdp);
      _log('local offer m-lines', _localSdpSummary);
      await _step(
        'setLocalDescription(offer)',
        () => pc.setLocalDescription(offer),
        timeout: signalingTimeouts.sdp,
      );
      await _step(
        'write offer to RTDB',
        () => _writeSignal('${_callPath(callId)}/offer', {
          'type': offer.type,
          'sdp': offer.sdp,
        }),
        stageLabel: 'Sending call request…',
        timeout: signalingTimeouts.signalingWrite,
        timeoutMessage: callServerUnreachableMessage,
      );
      _activeCallId = callId;
      await _markSignalingReady();
      _statusController.add(WebRtcCallStatus.ringing);
      _log('startCall complete');
    } catch (e, stack) {
      _lastError = e.toString();
      _log('startCall failed', e);
      _log('startCall stack', stack);
      _failureReason ??= describeCallError(e);
      _statusController.add(WebRtcCallStatus.failed);
      await _cleanupLocalMedia();
      rethrow;
    }
  }

  /// Callee path: permissions must already be granted by the UI.
  ///
  /// Safe to call twice for one call: a call answered on the lock screen is
  /// already connecting when its screen opens.
  Future<void> answerCall({
    required String callId,
    required String uid,
    required CallType callType,
  }) {
    final answering = _answering;
    if (answering != null && answering.callId == callId) return answering.done;
    if (_activeCallId == callId && hasPeer) return Future.value();
    final done = _answerCall(callId: callId, uid: uid, callType: callType)
        .whenComplete(() {
      if (_answering?.callId == callId) _answering = null;
    });
    _answering = (callId: callId, done: done);
    return done;
  }

  Future<void> _answerCall({
    required String callId,
    required String uid,
    required CallType callType,
  }) async {
    _resetCallState();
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

      await _ensureSignalingOnline();
      _signalCallId = callId;
      _signalUid = uid;

      // Listen for caller ICE before the offer arrives so early candidates
      // are buffered instead of dropped.
      _listenForRemoteCandidates(callId, uid);

      final offerSnap = await _step(
        'wait for offer from RTDB',
        () => _waitForSignal('${_callPath(callId)}/offer'),
        stageLabel: 'Waiting for the caller…',
      );
      final sdp = offerSnap['sdp'] as String?;
      final type = offerSnap['type'] as String?;
      if (sdp == null || type == null) {
        throw CallSetupException(
          'wait for offer from RTDB',
          'The caller\'s call request was empty. Ask them to call again.',
        );
      }

      await _step(
        'setRemoteDescription(offer)',
        () => _setRemoteDescription(RTCSessionDescription(sdp, type)),
        stageLabel: 'Connecting…',
        timeout: signalingTimeouts.sdp,
      );
      final answer = await _step(
        'createAnswer',
        () => pc.createAnswer(),
        timeout: signalingTimeouts.sdp,
      );
      _localSdpSummary = summarizeSdp(answer.sdp);
      _log('local answer m-lines', _localSdpSummary);
      await _step(
        'setLocalDescription(answer)',
        () => pc.setLocalDescription(answer),
        timeout: signalingTimeouts.sdp,
      );
      unawaited(_refreshTransceiverSummary());
      await _step(
        'write answer to RTDB',
        () => _writeSignal('${_callPath(callId)}/answer', {
          'type': answer.type,
          'sdp': answer.sdp,
        }),
        stageLabel: 'Sending answer…',
        timeout: signalingTimeouts.signalingWrite,
        timeoutMessage: callServerUnreachableMessage,
      );
      _activeCallId = callId;
      await _markSignalingReady();
      _log('answerCall complete');
    } catch (e, stack) {
      _lastError = e.toString();
      _log('answerCall failed', e);
      _log('answerCall stack', stack);
      _failureReason ??= describeCallError(e);
      _statusController.add(WebRtcCallStatus.failed);
      await _cleanupLocalMedia();
      rethrow;
    }
  }

  void _resetCallState() {
    muted.value = false;
    _failureReason = null;
    _stage = null;
    _signalingReady = false;
    _signalCallId = null;
    _signalUid = null;
    _pendingLocalCandidates.clear();
    _iceStats.reset();
    _mediaFlow = MediaFlowSnapshot.empty;
    _lastFlowLog = null;
    _iceState = 'new';
    _connectionState = 'new';
    _localSdpSummary = 'none';
    _remoteSdpSummary = 'none';
    _transceiverSummary = 'none';
    _remoteTracks.clear();
    _mediaConnectedAt = null;
  }

  /// ICE candidates are held back until the SDP (offer/answer) is in RTDB so
  /// the peer always sees the description first.
  Future<void> _markSignalingReady() async {
    _signalingReady = true;
    final callId = _signalCallId;
    final uid = _signalUid;
    if (callId == null || uid == null) return;
    final pending = List<Map<String, Object?>>.from(_pendingLocalCandidates);
    _pendingLocalCandidates.clear();
    for (final payload in pending) {
      _sendLocalCandidate(callId, uid, payload);
    }
  }

  void _sendLocalCandidate(
    String callId,
    String uid,
    Map<String, Object?> payload,
  ) {
    unawaited(
      _writeSignal(
        '${_callPath(callId)}/candidates/$uid',
        payload,
        push: true,
      ).catchError((Object e) {
        _log('send ICE candidate failed', e);
      }),
    );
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
        () => requestCallMediaPermissions(video: callType == CallType.video),
        stageLabel: 'Checking permissions…',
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

    final pc = await _step(
      'createPeerConnection',
      () => createPeerConnection({
        'iceServers': buildIceServers(),
        'sdpSemantics': 'unified-plan',
        'iceCandidatePoolSize': 10,
      }),
      stageLabel: 'Creating connection…',
      timeout: signalingTimeouts.peerConnection,
    );
    _peerConnection = pc;

    final stream = _localStream;
    if (stream == null) {
      throw StateError('Unable to create the call connection.');
    }

    await _step(
      'addLocalTracks',
      () async {
        for (final track in stream.getTracks()) {
          _log('addTrack', '${track.kind}:${track.id}');
          await pc.addTrack(track, stream);
        }
      },
      timeout: signalingTimeouts.addTracks,
    );
    unawaited(_configureAudioSession());
    unawaited(_refreshTransceiverSummary());
    _startStatsPolling(pc);

    // Callbacks from a previous (closed) peer must never touch this call.
    bool isCurrent() => identical(_peerConnection, pc);

    pc.onIceCandidate = (candidate) {
      try {
        if (!isCurrent()) return;
        final value = candidate.candidate;
        if (value == null || value.isEmpty) return;
        _iceStats.add(value);
        final payload = <String, Object?>{
          'candidate': value,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        };
        if (_signalingReady) {
          _sendLocalCandidate(callId, uid, payload);
        } else {
          _pendingLocalCandidates.add(payload);
        }
      } catch (e) {
        _log('onIceCandidate handler', e);
      }
    };

    pc.onIceGatheringState = (state) {
      if (!isCurrent()) return;
      _log('onIceGatheringState', '$state ${_iceStats.summary}');
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete &&
          _iceStats.srflx == 0 &&
          _iceStats.relay == 0) {
        _log('WARNING', 'No STUN (srflx) candidates; STUN may be blocked.');
      }
    };

    pc.onTrack = (event) {
      try {
        if (!isCurrent()) return;
        final track = event.track;
        _log(
          'onTrack',
          'kind=${track.kind} id=${track.id} enabled=${track.enabled} '
              'streams=${event.streams.length}',
        );
        _remoteTracks.removeWhere((t) => t.id == track.id);
        _remoteTracks.add(track);
        if (!_remoteTrackController.isClosed) {
          _remoteTrackController.add(track);
        }
        // Emitted for every track, not just the first: the video track
        // normally arrives after audio, and the renderer must be re-pointed
        // at the stream once it exists.
        if (event.streams.isNotEmpty) {
          _remoteStream = event.streams.first;
          _remoteStreamController.add(_remoteStream);
        } else {
          _log('WARNING', 'onTrack ${track.kind} had no stream attached');
        }
        unawaited(_refreshTransceiverSummary());
      } catch (e) {
        _log('onTrack handler', e);
      }
    };

    pc.onConnectionState = (state) {
      try {
        if (!isCurrent()) return;
        _log('onConnectionState', state);
        _connectionState = _shortState(state);
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
          _markMediaConnected();
        }
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          _fail(connectTimeoutMessage(candidateSummary: _iceStats.summary));
        }
      } catch (e) {
        _log('onConnectionState handler', e);
      }
    };

    pc.onIceConnectionState = (state) {
      try {
        if (!isCurrent()) return;
        _log('onIceConnectionState', state);
        _iceState = _shortState(state);
        if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
            state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
          _markMediaConnected();
        }
        if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
          _fail(connectTimeoutMessage(candidateSummary: _iceStats.summary));
        }
      } catch (e) {
        _log('onIceConnectionState handler', e);
      }
    };
  }

  static String _shortState(Object state) {
    final text = state.toString();
    final dot = text.lastIndexOf('.');
    var name = dot >= 0 ? text.substring(dot + 1) : text;
    for (final prefix in [
      'RTCIceConnectionState',
      'RTCPeerConnectionState',
    ]) {
      if (name.startsWith(prefix)) name = name.substring(prefix.length);
    }
    return name.isEmpty ? name : name[0].toLowerCase() + name.substring(1);
  }

  /// "Connected" is only declared once ICE (or the DTLS connection) is up.
  /// Receiving tracks only proves the SDP exchange worked, not that any media
  /// can flow, so it must not flip the UI to Connected on its own.
  void _markMediaConnected() {
    _mediaConnectedAt ??= DateTime.now();
    if (!_statusController.isClosed) {
      _statusController.add(WebRtcCallStatus.active);
    }
  }

  static String _dirName(Object? direction) =>
      direction == null ? 'null' : direction.toString().split('.').last;

  Future<void> _refreshTransceiverSummary() async {
    final pc = _peerConnection;
    if (pc == null) return;
    try {
      final transceivers = await pc.getTransceivers();
      final parts = <String>[];
      for (final t in transceivers) {
        final kind = t.sender.track?.kind ?? t.receiver.track?.kind ?? '?';
        final current = await t.getCurrentDirection();
        final desired = await t.getDirection();
        final senderTrack = t.sender.track;
        parts.add(
          '$kind(mid=${t.mid} want=${_dirName(desired)} now=${_dirName(current)} '
          'sendTrack=${senderTrack == null ? 'none' : 'enabled=${senderTrack.enabled}'})',
        );
      }
      _transceiverSummary = parts.isEmpty ? 'none' : parts.join(' ');
      _log('transceivers', _transceiverSummary);
    } catch (e) {
      _log('getTransceivers non-fatal', e);
    }
  }

  void _startStatsPolling(RTCPeerConnection pc) {
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_statsInFlight || !identical(_peerConnection, pc)) return;
      _statsInFlight = true;
      try {
        final reports = await pc.getStats();
        final flow = parseMediaFlow(
          reports.map((r) => (id: r.id, type: r.type, values: r.values)),
        );
        _mediaFlow = flow;
        if (!_mediaFlowController.isClosed) _mediaFlowController.add(flow);
        final line = '${flow.summary} | ice=$_iceState';
        if (line != _lastFlowLog) {
          _lastFlowLog = line;
          _log('media flow', line);
        }
      } catch (e) {
        _log('getStats non-fatal', e);
      } finally {
        _statsInFlight = false;
      }
    });
  }

  void _stopStatsPolling() {
    _statsTimer?.cancel();
    _statsTimer = null;
    _statsInFlight = false;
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
      return decodeCallSignalPayload(snap.value);
    } catch (e) {
      _log('RTDB read $path', e);
      return null;
    }
  }

  Future<Map<String, dynamic>> _waitForSignal(String path) async {
    final existing = await _readSignal(path);
    if (existing != null) return existing;

    final completer = Completer<Map<String, dynamic>>();
    late final StreamSubscription<DatabaseEvent> sub;
    sub = _rtdb.ref(path).onValue.listen(
      (event) {
        if (completer.isCompleted) return;
        final data = decodeCallSignalPayload(event.snapshot.value);
        if (data == null) return;
        completer.complete(data);
      },
      onError: (Object e) {
        if (!completer.isCompleted) {
          completer.completeError(e);
        }
      },
    );
    _rtdbSubscriptions.add(sub);

    try {
      return await completer.future.timeout(
        signalingTimeouts.offerWait,
        onTimeout: () => throw CallSetupException(
          'wait for offer from RTDB',
          'The caller\'s call request never arrived. They may have lost '
              'connection or hung up. Ask them to call again.',
        ),
      );
    } finally {
      await sub.cancel();
      _rtdbSubscriptions.remove(sub);
    }
  }

  Future<void> _setRemoteDescription(RTCSessionDescription description) async {
    final pc = _peerConnection;
    if (pc == null) return;
    _remoteSdpSummary = summarizeSdp(description.sdp);
    _log('remote ${description.type} m-lines', _remoteSdpSummary);
    await pc.setRemoteDescription(description);
    _remoteDescriptionSet = true;
    unawaited(_refreshTransceiverSummary());
    if (description.type == 'answer') {
      _answerApplied = true;
    }
    await _flushPendingRemoteCandidates();
  }

  Future<void> _flushPendingRemoteCandidates() async {
    final pc = _peerConnection;
    if (pc == null || !_remoteDescriptionSet) return;
    final pending = List<RTCIceCandidate>.from(_pendingRemoteCandidates);
    _pendingRemoteCandidates.clear();
    for (final candidate in pending) {
      try {
        await pc.addCandidate(candidate);
      } catch (e) {
        _log('flush remote candidate', e);
      }
    }
  }

  Future<void> _addRemoteIce(IceCandidatePayload ice) async {
    final candidate = RTCIceCandidate(
      ice.candidate,
      ice.sdpMid,
      ice.sdpMLineIndex,
    );
    if (!_remoteDescriptionSet || _peerConnection == null) {
      _pendingRemoteCandidates.add(candidate);
      _log('buffered remote ICE', _pendingRemoteCandidates.length);
      return;
    }
    try {
      await _peerConnection!.addCandidate(candidate);
    } catch (e) {
      _log('add remote ICE', e);
    }
  }

  void _listenForAnswer(String callId) {
    try {
      final sub = _rtdb.ref('${_callPath(callId)}/answer').onValue.listen(
        (event) async {
          try {
            if (_answerApplied || _remoteDescriptionSet) return;
            final pc = _peerConnection;
            if (event.snapshot.value == null || pc == null) return;
            final answerData = decodeCallSignalPayload(event.snapshot.value);
            if (answerData == null) return;
            final sdp = answerData['sdp'] as String?;
            final type = answerData['type'] as String?;
            if (sdp == null || type == null) return;
            await _setRemoteDescription(RTCSessionDescription(sdp, type));
            _log('remote answer applied');
          } catch (e) {
            _log('RTDB answer handler', e);
          }
        },
        onError: (Object e) {
          _log('RTDB answer listen', e);
          _fail(describeCallError(e));
        },
      );
      _rtdbSubscriptions.add(sub);
    } catch (e) {
      _log('RTDB answer subscribe', e);
    }
  }

  void _listenForRemoteCandidates(String callId, String localUid) {
    try {
      final sub = _rtdb.ref('${_callPath(callId)}/candidates').onValue.listen(
        (event) async {
          try {
            final value = event.snapshot.value;
            if (value is! Map) return;
            for (final uidEntry in value.entries) {
              final remoteUid = uidEntry.key?.toString();
              if (remoteUid == null || remoteUid == localUid) continue;
              final candidates = uidEntry.value;
              if (candidates is! Map) continue;
              for (final candEntry in candidates.entries) {
                final key = '$remoteUid/${candEntry.key}';
                if (_appliedCandidateKeys.contains(key)) continue;
                final data = decodeCallSignalPayload(candEntry.value);
                if (data == null) continue;
                final ice = iceCandidateFromSignal(data);
                if (ice == null) continue;
                _appliedCandidateKeys.add(key);
                await _addRemoteIce(ice);
              }
            }
          } catch (e) {
            _log('RTDB candidates tree', e);
          }
        },
        onError: (Object e) {
          _log('RTDB candidates listen', e);
          _fail(describeCallError(e));
        },
      );
      _rtdbSubscriptions.add(sub);
    } catch (e) {
      _log('RTDB candidates subscribe', e);
    }
  }

  Future<void> toggleMute(bool muted) async {
    this.muted.value = muted;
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

  /// True if the camera changed.
  Future<bool> switchCamera() async {
    try {
      final videoTracks = _localStream?.getVideoTracks() ?? [];
      if (videoTracks.isEmpty) return false;
      await Helper.switchCamera(videoTracks.first);
      return true;
    } catch (e) {
      _log('switchCamera', e);
      return false;
    }
  }

  Future<void> setSpeakerphone(bool enabled) async {
    try {
      await Helper.setSpeakerphoneOn(enabled);
    } catch (e) {
      _log('setSpeakerphone', e);
    }
  }

  Future<void> _cleanupLocalMedia() async {
    _stopStatsPolling();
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
    _remoteTracks.clear();
    _peerConnection = null;
    _activeCallId = null;
    _remoteDescriptionSet = false;
    _answerApplied = false;
    _appliedCandidateKeys.clear();
    _pendingRemoteCandidates.clear();
    _pendingLocalCandidates.clear();
    _signalingReady = false;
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
    _stageController.close();
    _mediaFlowController.close();
    _remoteTrackController.close();
    _stopStatsPolling();
    muted.dispose();
  }
}

final webRtcServiceProvider = Provider<WebRtcService>((ref) {
  final service = WebRtcService(FirebaseDatabase.instance);
  ref.onDispose(service.dispose);
  return service;
});

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../l10n/l10n.dart';
import '../models/call_session_model.dart';
import 'call_diagnostics.dart';
import 'call_permissions.dart';
import 'call_relay.dart';
import 'call_signaling.dart';
import 'call_video.dart';
import 'callkit_bridge.dart';
import 'firestore_service.dart';
import 'group_call.dart';
import 'media_diagnostics.dart';

export 'call_diagnostics.dart' show WebRtcCallStatus;

class WebRtcService {
  WebRtcService(this._rtdb, {this.blockedPeople});

  final FirebaseDatabase _rtdb;

  /// Who this person has blocked, asked for when others join a call.
  final Future<Set<String>> Function(String uid)? blockedPeople;

  RTCPeerConnection? _peerConnection;
  /// The microphone. The camera has its own stream, so it can come and go
  /// during a call.
  MediaStream? _localStream;
  MediaStream? _cameraStream;
  RTCRtpSender? _videoSender;
  bool _cameraChanging = false;
  DateTime? _videoChangedAt;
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

  /// The call being set up or running, from the first step until it ends.
  String? _currentCallId;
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

  /// Whose camera is on. The call screen shows video while either one is.
  final ValueNotifier<CallVideoState> video =
      ValueNotifier(const CallVideoState());

  /// Everyone else on a family call. For someone who was called this leaves out
  /// the caller, who is connected as in any other call.
  final ValueNotifier<List<CallPerson>> people = ValueNotifier(const []);
  GroupCall? _group;

  /// Whether this phone started a family call and connects each person to it.
  bool _isHost = false;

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

  /// Seconds the current cameras have had to get going.
  int get secondsSinceVideoChanged {
    final at = _videoChangedAt;
    if (at == null) return secondsSinceMediaConnected;
    final since = DateTime.now().difference(at).inSeconds;
    return min(since, secondsSinceMediaConnected);
  }

  List<MediaStreamTrack> get remoteTracks => List.unmodifiable(_remoteTracks);
  MediaStreamTrack? get remoteVideoTrack {
    for (final t in _remoteTracks) {
      if (t.kind == 'video') return t;
    }
    return null;
  }

  MediaStreamTrack? get localVideoTrack {
    final tracks = _cameraStream?.getVideoTracks() ?? const [];
    return tracks.isEmpty ? null : tracks.first;
  }

  MediaStream? get localStream => _localStream;
  MediaStream? get cameraStream => _cameraStream;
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
      stageLabel: l10n.connectingToFamilyline,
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

  Future<MediaStream> _getUserMedia({required bool camera}) async {
    return _step('getUserMedia(${camera ? 'camera' : 'microphone'})', () async {
      final constraints = <String, dynamic>{
        'audio': !camera,
        'video': camera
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
        stageLabel: camera ? l10n.startingCamera : l10n.startingMicrophone,
        timeout: signalingTimeouts.userMedia,
        timeoutMessage: camera
            ? l10n.theCameraDidNotStartWithin
            : l10n.theMicrophoneDidNotStartWithin);
  }

  /// Opens the microphone or camera, and closes it again if the call ended
  /// while it was starting.
  Future<MediaStream> _openForCall(String callId, {required bool camera}) async {
    final stream = await _getUserMedia(camera: camera);
    if (_currentCallId == callId) return stream;
    await _release('dispose late stream', () => _stopStream(stream));
    throw StateError('The call ended while it was starting.');
  }

  /// Caller path: permissions must already be granted by the UI.
  Future<void> startCall({
    required String callId,
    required String uid,
    required CallType callType,
  }) async {
    _resetCallState();
    _currentCallId = callId;
    _statusController.add(WebRtcCallStatus.connecting);
    try {
      await _initWebRTC(
        callId: callId,
        uid: uid,
        callType: callType,
        isCaller: true,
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
      _listenForCameras(callId, uid);

      final offer = await _step(
        'createOffer',
        () => pc.createOffer(),
        stageLabel: l10n.gettingReady,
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
        stageLabel: l10n.calling,
        timeout: signalingTimeouts.signalingWrite,
        timeoutMessage: callServerUnreachableMessage,
      );
      _activeCallId = callId;
      await _markSignalingReady();
      _announceCamera();
      _statusController.add(WebRtcCallStatus.ringing);
      _log('startCall complete');
    } catch (e, stack) {
      if (_currentCallId != callId) rethrow; // Hung up while starting.
      _lastError = e.toString();
      _log('startCall failed', e);
      _log('startCall stack', stack);
      _failureReason ??= describeCallError(e);
      _statusController.add(WebRtcCallStatus.failed);
      await _cleanupLocalMedia();
      rethrow;
    }
  }

  /// Opens the microphone, and the camera for a video call, for a family call
  /// that this phone started. People are added as they answer.
  Future<void> startGroup({
    required String callId,
    required String uid,
    required CallType callType,
  }) async {
    _resetCallState();
    _currentCallId = callId;
    try {
      if (!await requestCallMediaPermissions(video: callType == CallType.video)) {
        throw CallPermissionDeniedException();
      }
      await _ensurePluginReady();
      await _cleanupLocalMedia();
      final withCamera = callType == CallType.video;
      final microphone = _localStream = await _openForCall(callId, camera: false);
      unawaited(CallKitBridge.holdMicrophone(true));
      if (withCamera) {
        _cameraStream = await _openForCall(callId, camera: true);
      }
      video.value = CallVideoState(
        cameraOn: withCamera,
        peerCanSwitch: true,
        hasVideoLine: true,
        startedAsVideo: withCamera,
      );
      _isHost = true;
      _activeCallId = callId;
      _group = _newGroup(uid, microphone, isVideoCall: withCamera);
      unawaited(_configureAudioSession());
    } catch (e) {
      _log('startGroup failed', e);
      if (_currentCallId == callId) {
        _currentCallId = null;
        await _cleanupLocalMedia();
      }
      rethrow;
    }
  }

  /// Connects someone who answered the family call this phone started.
  void addPerson({required String callId, required String uid, required String name}) =>
      _group?.add(callId: callId, uid: uid, name: name);

  /// Lets go of someone who hung up.
  void removePerson(String uid) => _group?.remove(uid);

  GroupCall _newGroup(
    String uid,
    MediaStream microphone, {
    Set<String> blocked = const {},
    bool isVideoCall = false,
  }) =>
      GroupCall(
        rtdb: _rtdb,
        uid: uid,
        microphone: microphone,
        camera: localVideoTrack,
        blocked: blocked,
        isVideoCall: isVideoCall,
        onChanged: (list) => people.value = list,
      );

  /// If the caller goes on to call others, connects this phone to them too.
  Future<void> _joinGroup(String callId, String uid) async {
    var blocked = const <String>{};
    try {
      blocked = await blockedPeople?.call(uid).timeout(const Duration(seconds: 5)) ?? blocked;
    } catch (e) {
      // Without the list, better to hear only the caller.
      _log('blocked people non-fatal', e);
      return;
    }
    final microphone = _localStream;
    if (_activeCallId != callId || microphone == null || _group != null) return;
    _group = _newGroup(uid, microphone, blocked: blocked)..join(callId);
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
    _currentCallId = callId;
    _statusController.add(WebRtcCallStatus.connecting);
    try {
      await _initWebRTC(
        callId: callId,
        uid: uid,
        callType: callType,
        isCaller: false,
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
      _listenForCameras(callId, uid);

      final offerSnap = await _step(
        'wait for offer from RTDB',
        () => _waitForSignal('${_callPath(callId)}/offer'),
        stageLabel: l10n.connecting,
      );
      final sdp = offerSnap['sdp'] as String?;
      final type = offerSnap['type'] as String?;
      if (sdp == null || type == null) {
        throw CallSetupException(
          'wait for offer from RTDB',
          l10n.theyMayHaveHungUpOr,
        );
      }

      await _step(
        'setRemoteDescription(offer)',
        () => _setRemoteDescription(RTCSessionDescription(sdp, type)),
        stageLabel: l10n.connecting,
        timeout: signalingTimeouts.sdp,
      );
      await _acceptVideoLine(pc);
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
        stageLabel: l10n.connecting,
        timeout: signalingTimeouts.signalingWrite,
        timeoutMessage: callServerUnreachableMessage,
      );
      _activeCallId = callId;
      await _markSignalingReady();
      _announceCamera();
      unawaited(_joinGroup(callId, uid));
      _log('answerCall complete');
    } catch (e, stack) {
      if (_currentCallId != callId) rethrow; // Hung up while starting.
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
    video.value = const CallVideoState();
    _videoChangedAt = null;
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
    required bool isCaller,
    required bool skipPermissionCheck,
  }) async {
    if (!skipPermissionCheck) {
      final granted = await _step(
        'requestCallMediaPermissions',
        () => requestCallMediaPermissions(video: callType == CallType.video),
        stageLabel: l10n.gettingReady,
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
      isCaller: isCaller,
    );
  }

  Future<void> _setupPeer({
    required String callId,
    required String uid,
    required CallType callType,
    required bool isCaller,
  }) async {
    try {
      await _cleanupLocalMedia();
    } catch (e) {
      _log('pre-setup cleanup non-fatal', e);
    }

    // Asked for while the microphone starts, so it rarely adds a wait.
    final relay = getIceServers(callId);
    final startsWithCamera = callType == CallType.video;
    _localStream = await _openForCall(callId, camera: false);
    unawaited(CallKitBridge.holdMicrophone(true));
    if (startsWithCamera) {
      _cameraStream = await _openForCall(callId, camera: true);
    }
    video.value = CallVideoState(
      cameraOn: startsWithCamera,
      peerCameraOn: startsWithCamera,
      hasVideoLine: startsWithCamera,
      startedAsVideo: startsWithCamera,
    );

    final iceServers = await _step(
      'get call relay',
      () => relay,
      stageLabel: l10n.gettingReady,
    );
    final pc = await _step(
      'createPeerConnection',
      () => createPeerConnection({
        'iceServers': iceServers,
        'sdpSemantics': 'unified-plan',
        'iceCandidatePoolSize': 10,
      }),
      stageLabel: l10n.gettingReady,
      timeout: signalingTimeouts.peerConnection,
    );
    if (_currentCallId != callId) {
      await _release('close peerConnection', pc.close);
      throw StateError('The call ended while it was starting.');
    }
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
        final camera = localVideoTrack;
        if (camera != null) {
          _log('addTrack', '${camera.kind}:${camera.id}');
          _videoSender = await pc.addTrack(camera, stream);
        } else if (isCaller) {
          await _offerVideoLine(pc, stream);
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
          _log('no media path, candidates', _iceStats.summary);
          _fail(connectTimeoutMessage);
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
          _log('no media path, candidates', _iceStats.summary);
          _fail(connectTimeoutMessage);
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
          l10n.theyMayHaveHungUpOr,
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

  /// Leaves room for video in a voice call, so that either person can turn
  /// their camera on later. A voice call still works without it.
  Future<void> _offerVideoLine(RTCPeerConnection pc, MediaStream stream) async {
    try {
      final transceiver = await pc.addTransceiver(
        kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(
          direction: TransceiverDirection.SendRecv,
          streams: [stream],
        ),
      );
      _videoSender = transceiver.sender;
      video.value = video.value.copyWith(hasVideoLine: true);
    } catch (e) {
      _log('offer video line non-fatal', e);
    }
  }

  /// The receiver's half of [_offerVideoLine]. Callers on older versions leave
  /// no room for video in a voice call.
  Future<void> _acceptVideoLine(RTCPeerConnection pc) async {
    final stream = _localStream;
    if (_videoSender != null || stream == null) return;
    try {
      for (final transceiver in await pc.getTransceivers()) {
        if (transceiver.receiver.track?.kind != 'video') continue;
        await transceiver.setDirection(TransceiverDirection.SendRecv);
        await transceiver.sender.setStreams([stream]);
        _videoSender = transceiver.sender;
        video.value = video.value.copyWith(hasVideoLine: true);
        return;
      }
    } catch (e) {
      _log('accept video line non-fatal', e);
    }
  }

  void _listenForCameras(String callId, String localUid) {
    final sub = _rtdb.ref('${_callPath(callId)}/camera').onValue.listen(
      (event) {
        final before = video.value;
        final after =
            before.withSignal(event.snapshot.value, localUid: localUid);
        if (after.peerCameraOn != before.peerCameraOn) {
          _log('their camera', after.peerCameraOn);
          _videoChangedAt = DateTime.now();
        }
        video.value = after;
      },
      onError: (Object e) => _log('RTDB camera listen', e),
    );
    _rtdbSubscriptions.add(sub);
  }

  /// Tells the other person's app whether to show this phone's camera.
  void _announceCamera() {
    final callId = _signalCallId;
    final uid = _signalUid;
    if (callId == null || uid == null || _peerConnection == null) return;
    unawaited(
      _rtdb
          .ref('${_callPath(callId)}/camera/$uid')
          .set(video.value.cameraOn)
          .catchError((Object e) => _log('announce camera failed', e)),
    );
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

  /// Turns this phone's camera on or off during a call. Camera permission must
  /// already be granted. Throws if the camera cannot start; the voice call
  /// carries on.
  Future<void> setCameraOn(bool on) async {
    final pc = _peerConnection;
    final sender = _videoSender;
    final callId = _currentCallId;
    if (_cameraChanging || (!_isHost && (pc == null || sender == null))) return;
    if (video.value.cameraOn == on) return;
    _cameraChanging = true;
    try {
      if (on) {
        await _startCamera(sender);
      } else if (video.value.peerCanSwitch) {
        await _stopCamera(sender);
      } else {
        // An older app keeps showing the last picture when video stops, so
        // send it black instead.
        localVideoTrack?.enabled = false;
      }
      if (_currentCallId != callId) return;
      _videoChangedAt = DateTime.now();
      video.value = video.value.copyWith(cameraOn: on);
      await _group?.setCamera(on ? localVideoTrack : null);
      _announceCamera();
      unawaited(_refreshTransceiverSummary());
    } finally {
      _cameraChanging = false;
    }
  }

  Future<void> _startCamera(RTCRtpSender? sender) async {
    final callId = _currentCallId;
    final paused = localVideoTrack;
    if (paused != null) {
      paused.enabled = true;
      return;
    }
    final stream = await _getUserMedia(camera: true);
    if (_currentCallId != callId) {
      // The call ended while the camera was starting.
      await _release('stop camera', () => _stopStream(stream));
      return;
    }
    try {
      await sender?.replaceTrack(stream.getVideoTracks().first);
      _cameraStream = stream;
    } catch (_) {
      await _release('stop camera', () => _stopStream(stream));
      rethrow;
    }
  }

  Future<void> _stopCamera(RTCRtpSender? sender) async {
    final stream = _cameraStream;
    _cameraStream = null;
    try {
      await Future.wait([
        if (sender != null) sender.replaceTrack(null),
        if (_group case final group?) group.setCamera(null),
      ]);
    } finally {
      // Whatever happens, the camera itself must go off.
      if (stream != null) {
        await _release('stop camera', () => _stopStream(stream));
      }
    }
  }

  Future<void> _stopStream(MediaStream stream) async {
    // Stopping the camera first means iOS answers at once instead of when the
    // camera has fully closed, which it may never report.
    for (final track in stream.getVideoTracks()) {
      await track.stop();
    }
    await stream.dispose();
  }

  /// True if the camera changed.
  Future<bool> switchCamera() async {
    try {
      final camera = localVideoTrack;
      if (camera == null) return false;
      await Helper.switchCamera(camera);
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

  /// Video is watched at arm's length, so sound moves to the loudspeaker unless
  /// Bluetooth headphones are connected.
  Future<void> useVideoSpeaker() async {
    try {
      await Helper.setSpeakerphoneOnButPreferBluetooth();
    } catch (e) {
      _log('useVideoSpeaker', e);
    }
  }

  /// Runs one step of hanging up. The phone's camera and network code can fail
  /// to answer, and that must not keep the microphone on or hold up the next
  /// call.
  Future<void> _release(String name, Future<void> Function() action) async {
    try {
      await action().timeout(const Duration(seconds: 3));
    } catch (e) {
      _log(name, e);
    }
  }

  Future<void> _cleanupLocalMedia() async {
    _stopStatsPolling();
    // Let go of this call before waiting for anything, so that a new call
    // never has its own microphone or connection cleared.
    final microphone = _localStream;
    final camera = _cameraStream;
    final pc = _peerConnection;
    final group = _group;
    final subscriptions = List.of(_rtdbSubscriptions);
    if (microphone != null) unawaited(CallKitBridge.holdMicrophone(false));
    _group = null;
    _isHost = false;
    people.value = const [];
    _localStream = null;
    _cameraStream = null;
    _videoSender = null;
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
    _rtdbSubscriptions.clear();

    // Before the microphone they share stops.
    if (group != null) await _release('leave group', group.close);
    await Future.wait([
      for (final sub in subscriptions)
        _release('cancel subscription', sub.cancel),
      if (pc != null) _release('close peerConnection', pc.close),
      if (microphone != null)
        _release('stop microphone', () => _stopStream(microphone)),
      if (camera != null) _release('stop camera', () => _stopStream(camera)),
    ]);
  }

  Future<void> endCall(String callId) async {
    // A late goodbye for an earlier call must not cut off the current one.
    if (_currentCallId == null || _currentCallId == callId) {
      _currentCallId = null;
      _statusController.add(WebRtcCallStatus.ended);
      await _cleanupLocalMedia();
    }
    await removeSignals(callId);
  }

  /// Leaves a quick reply for the caller of a call that is being declined.
  Future<void> saveReply(String callId, String reply) => _release(
        'save reply',
        () => _rtdb.ref('${_callPath(callId)}/reply').set(reply),
      );

  /// The quick reply of someone who declined, if they sent one.
  Future<String?> readReply(String callId) async {
    try {
      final snap = await _rtdb
          .ref('${_callPath(callId)}/reply')
          .get()
          .timeout(const Duration(seconds: 3));
      return snap.value as String?;
    } catch (e) {
      _log('no reply', e);
      return null;
    }
  }

  /// Clears up after a call that never connected here.
  Future<void> removeSignals(String callId) =>
      _release('RTDB cleanup', _rtdb.ref(_callPath(callId)).remove);

  void dispose() {
    unawaited(_cleanupLocalMedia());
    _remoteStreamController.close();
    _statusController.close();
    _stageController.close();
    _mediaFlowController.close();
    _remoteTrackController.close();
    _stopStatsPolling();
    muted.dispose();
    video.dispose();
    people.dispose();
  }
}

final webRtcServiceProvider = Provider<WebRtcService>((ref) {
  final service = WebRtcService(
    FirebaseDatabase.instance,
    blockedPeople: (uid) async {
      final user = await ref.read(firestoreServiceProvider).watchUser(uid).first;
      return {...?user?.blockedPeople.keys};
    },
  );
  ref.onDispose(service.dispose);
  return service;
});

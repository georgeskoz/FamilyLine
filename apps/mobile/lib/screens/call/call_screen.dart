import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../l10n/l10n.dart';
import '../../models/call_session_model.dart';
import '../../providers/call_provider.dart';
import '../../providers/members_provider.dart';
import '../../services/auth_service.dart';
import '../../services/call_diagnostics.dart';
import '../../services/call_permissions.dart';
import '../../services/call_video.dart';
import '../../services/firestore_service.dart';
import '../../services/group_call.dart';
import '../../services/media_diagnostics.dart';
import '../../services/quick_reply.dart';
import '../../services/ringback_player.dart';
import '../../services/webrtc_service.dart';
import '../chat/widgets/chat_avatar.dart';
import 'widgets/call_controls_panel.dart';
import 'widgets/group_call_view.dart';

class CallScreen extends ConsumerStatefulWidget {
  const CallScreen({
    super.key,
    required this.callId,
    this.isCaller = true,
  });

  final String callId;
  final bool isCaller;

  @override
  ConsumerState<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends ConsumerState<CallScreen> {
  final _localRenderer = RTCVideoRenderer();
  final _remoteRenderer = RTCVideoRenderer();
  late final RingbackPlayer _ringback = ref.read(ringbackPlayerProvider);
  late final WebRtcService _webrtc = ref.read(webRtcServiceProvider);
  late final FirestoreService _firestore = ref.read(firestoreServiceProvider);
  bool _peerCameraWasOn = false;
  bool _frontCamera = true;
  bool _speaker = true;
  Timer? _durationTimer;
  Timer? _ringTimer;
  Timer? _connectTimer;
  Timer? _setupTimer;
  int _elapsed = 0;
  Offset _selfViewInset = const Offset(16, 140);
  StreamSubscription<MediaStream?>? _remoteSub;
  StreamSubscription<WebRtcCallStatus>? _statusSub;
  StreamSubscription<String>? _stageSub;
  StreamSubscription<CallSessionModel?>? _sessionSub;
  StreamSubscription<MediaStreamTrack>? _trackSub;
  StreamSubscription<MediaFlowSnapshot>? _flowSub;
  Timer? _videoWatchdog;
  bool _remoteFrameRendered = false;
  int _remoteReattachCount = 0;
  bool _showDiagnostics = false;
  bool _started = false;
  bool _leaving = false;
  bool _ringTimedOut = false;
  WebRtcCallStatus? _rtc;
  CallSessionModel? _session;
  String? _failure;
  QuickReply? _reply;
  String? _stage;

  void _log(String message) {
    // ignore: avoid_print
    print('[CallScreen ${widget.callId.substring(0, 8)}] $message');
  }

  @override
  void initState() {
    super.initState();
    _webrtc.video.addListener(_onVideoChanged);
    _webrtc.people.addListener(_onPeopleChanged);
    _watchSession();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_bootstrapCall());
    });
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _rtc == WebRtcCallStatus.active) {
        setState(() => _elapsed++);
      }
    });
  }

  void _watchSession() {
    _sessionSub = ref
        .read(firestoreServiceProvider)
        .watchCallSession(widget.callId)
        .listen(
      (session) {
        if (!mounted) return;
        _log('session status=${session?.status.name} '
            'delivered=${session?.deliveredAt} answered=${session?.answeredAt}');
        setState(() => _session = session);
        _syncTimers();
        if (session != null && session.status.isOver) _onCallOver(session);
      },
      onError: (Object e) {
        _log('session listen error: $e');
        _setFailure(describeCallError(e));
      },
    );
  }

  /// Someone else joined or left a family call.
  void _onPeopleChanged() {
    if (mounted) setState(() {});
  }

  void _onVideoChanged() {
    if (!mounted) return;
    final peerCameraOn = _webrtc.video.value.peerCameraOn;
    if (peerCameraOn && !_peerCameraWasOn && _started) {
      _remoteReattachCount = 0;
      unawaited(_attachRemoteVideo('their camera came on'));
    }
    _peerCameraWasOn = peerCameraOn;
    setState(() {});
  }

  /// Switches between voice and video. Only this phone's camera changes; the
  /// other person decides about theirs.
  Future<void> _toggleVideo(String peerName) async {
    final video = _webrtc.video.value;
    if (!video.canSwitch) {
      _say(l10n.needsTheNewestVersionOfFamilyline(peerName));
      return;
    }
    final turnOn = !video.cameraOn;
    // The caller and this person come on top of the others.
    if (turnOn && _webrtc.people.value.length + 2 > maxOnVideoCall) {
      _say(l10n.videoWorksForUpTo(maxOnVideoCall));
      return;
    }
    if (turnOn) {
      final granted = await requestCallMediaPermissions(video: true);
      if (!mounted) return;
      if (!granted) {
        await showCallPermissionDeniedDialog(context, cameraOnly: true);
        return;
      }
    }
    try {
      await _webrtc.setCameraOn(turnOn);
    } catch (e) {
      _log('camera ${turnOn ? 'on' : 'off'} failed: $e');
      _say(l10n.yourCameraDidntStartYouCan);
      return;
    }
    if (!mounted || !turnOn) return;
    setState(() => _frontCamera = true);
    if (!_speaker) {
      setState(() => _speaker = true);
      await _webrtc.useVideoSpeaker();
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _syncRingback() {
    unawaited(_ringback.setPlaying(shouldPlayRingback(
      isCaller: widget.isCaller,
      rtc: _rtc,
      session: _session?.status,
      finished: _leaving || _ringTimedOut || _failure != null,
    )));
  }

  /// A call answered on the lock screen or from a ringing screen has nothing
  /// underneath it to go back to.
  void _leave() {
    if (!mounted) return;
    context.canPop() ? context.pop() : context.go('/');
  }

  /// Timers that guarantee the screen can never sit on a spinner forever.
  void _syncTimers() {
    _syncRingback();
    final status = _session?.status;

    if (widget.isCaller &&
        status == CallSessionStatus.ringing &&
        _ringTimer == null &&
        _failure == null) {
      _ringTimer = Timer(const Duration(milliseconds: callRingTimeoutMs), () {
        if (!mounted || _rtc == WebRtcCallStatus.active) return;
        if (_session?.status != CallSessionStatus.ringing) return;
        _log('ring timeout after ${callRingTimeoutMs}ms with no answer');
        setState(() => _ringTimedOut = true);
        _syncRingback();
        unawaited(_markSession('no_answer'));
        unawaited(ref.read(webRtcServiceProvider).endCall(widget.callId));
      });
    }

    if (status == CallSessionStatus.active &&
        _rtc != WebRtcCallStatus.active &&
        _connectTimer == null &&
        _failure == null) {
      _connectTimer = Timer(signalingTimeouts.connect, () {
        if (!mounted || _rtc == WebRtcCallStatus.active) return;
        final summary = ref.read(webRtcServiceProvider).candidateSummary;
        _log('connect timeout, candidates: $summary');
        _setFailure(connectTimeoutMessage);
      });
    }

    if (status != null && status != CallSessionStatus.ringing) {
      _ringTimer?.cancel();
      _ringTimer = null;
    }
    if (_rtc == WebRtcCallStatus.active) {
      _connectTimer?.cancel();
      _connectTimer = null;
    }
  }

  /// The other person hung up, declined or was skipped. Turn off this phone's
  /// microphone and camera at once. After a real conversation there is nothing
  /// left to read, so close the screen too.
  void _onCallOver(CallSessionModel session) {
    if (_leaving) return;
    if (session.answeredAt != null) {
      unawaited(_safeEndAndLeave());
    } else {
      if (widget.isCaller) unawaited(_readReply());
      unawaited(ref.read(webRtcServiceProvider).endCall(widget.callId));
    }
  }

  Future<void> _readReply() async {
    final reply = QuickReply.parse(await _webrtc.readReply(widget.callId));
    if (reply != null && mounted) setState(() => _reply = reply);
  }

  void _setFailure(String message) {
    if (_leaving) return;
    _log('FAILURE: $message');
    // They declined while this phone was still starting the call. That is what
    // the screen should say, not that the call broke.
    if (_session?.status.isOver ?? false) return;
    _ringTimer?.cancel();
    _connectTimer?.cancel();
    _setupTimer?.cancel();
    final status = _session?.status;
    if (status == CallSessionStatus.ringing ||
        status == CallSessionStatus.active) {
      // Stop the other phone from ringing for a call that can never connect.
      unawaited(_markSession('ended'));
    }
    if (!mounted) return;
    setState(() => _failure ??= message);
    _syncRingback();
  }

  Future<void> _markSession(String status) async {
    try {
      await _firestore.updateCallSession(widget.callId, {
        'status': status,
        'endedAt': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (e) {
      _log('update session status=$status failed: $e');
    }
  }

  Future<void> _bootstrapCall() async {
    _log('bootstrap start isCaller=${widget.isCaller}');
    try {
      final session = await ref
          .read(firestoreServiceProvider)
          .watchCallSession(widget.callId)
          .first
          .timeout(
            const Duration(seconds: 10),
            onTimeout: () => throw CallSetupException(
              'load call session',
              callServerUnreachableMessage,
            ),
          );
      if (session == null) {
        throw CallSetupException(
          'load call session',
          l10n.thisCallIsNoLongerAvailable,
        );
      }

      final granted = await requestCallMediaPermissions(
        video: session.type == CallType.video,
      );
      _log('media permissions granted=$granted');
      if (!granted) {
        if (!mounted) return;
        await showCallPermissionDeniedDialog(context);
        _leave();
        return;
      }

      await withStepTimeout(
        'initialize video views',
        _initRenderersSafely(),
        signalingTimeouts.peerConnection,
      );
      await _startWebRtcSafely(session);
    } catch (e, stack) {
      _log('call error: $e\n$stack');
      _setFailure(
        ref.read(webRtcServiceProvider).failureReason ?? describeCallError(e),
      );
    }
  }

  Future<void> _initRenderersSafely() async {
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
    _remoteRenderer.onFirstFrameRendered = () {
      _log('remote video: first frame rendered');
      _markRemoteFrame();
    };
    _remoteRenderer.onResize = () {
      if (_remoteRenderer.videoWidth > 0) _markRemoteFrame();
    };
  }

  void _markRemoteFrame() {
    if (_remoteFrameRendered || !mounted) return;
    setState(() => _remoteFrameRendered = true);
  }

  /// Point the remote renderer at the stream and its video track explicitly.
  /// Called when the stream arrives, when the video track arrives (it follows
  /// audio), once media is connected, and by the watchdog if no frame shows.
  Future<void> _attachRemoteVideo(String reason) async {
    final webrtc = ref.read(webRtcServiceProvider);
    final stream = webrtc.remoteStreamValue;
    if (stream == null || !mounted) return;
    final videoTrack = webrtc.remoteVideoTrack ??
        (stream.getVideoTracks().isEmpty ? null : stream.getVideoTracks().first);
    try {
      await _remoteRenderer.setSrcObject(
        stream: stream,
        trackId: videoTrack?.id,
      );
      _log('remote renderer attached ($reason) stream=${stream.id} '
          'videoTrack=${videoTrack?.id} tracks=${stream.getTracks().length}');
    } catch (e) {
      _log('remote renderer attach failed ($reason): $e');
    }
    if (mounted) setState(() {});
  }

  void _startVideoWatchdog() {
    _videoWatchdog?.cancel();
    _videoWatchdog = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _rtc != WebRtcCallStatus.active) return;
      final webrtc = ref.read(webRtcServiceProvider);
      final secs = webrtc.secondsSinceVideoChanged;
      final hasRemoteVideo = webrtc.remoteVideoTrack != null;
      final isVideo = webrtc.video.value.isVideo;
      if (webrtc.video.value.peerCameraOn &&
          hasRemoteVideo &&
          !_remoteFrameRendered &&
          secs >= 3 &&
          (secs - 3) % 3 == 0 &&
          _remoteReattachCount < 5) {
        _remoteReattachCount++;
        unawaited(_attachRemoteVideo('watchdog #$_remoteReattachCount'));
      }
      if (_showDiagnostics || isVideo) {
        setState(() {});
      }
    });
  }

  Future<void> _startWebRtcSafely(CallSessionModel session) async {
    if (_started) return;
    _started = true;

    final webrtc = ref.read(webRtcServiceProvider);
    final authUid = ref.read(authStateProvider).valueOrNull?.uid;
    if (authUid == null || authUid.isEmpty) {
      throw CallSetupException('auth', l10n.youAreSignedOutPleaseSign);
    }

    _remoteSub = webrtc.remoteStream.listen((stream) {
      if (stream != null && mounted) {
        unawaited(_attachRemoteVideo('stream event'));
      }
    });

    _trackSub = webrtc.remoteTrackStream.listen((track) {
      if (mounted && track.kind == 'video') {
        unawaited(_attachRemoteVideo('video track event'));
      }
    });

    _flowSub = webrtc.mediaFlowStream.listen((_) {
      if (mounted) setState(() {});
    });
    _startVideoWatchdog();

    _stageSub = webrtc.stageStream.listen((stage) {
      if (!mounted) return;
      setState(() => _stage = stage);
    });

    _statusSub = webrtc.status.listen((status) {
      if (!mounted) return;
      _log('webrtc status=$status');
      setState(() => _rtc = status);
      if (status == WebRtcCallStatus.active) {
        unawaited(_attachRemoteVideo('media connected'));
      }
      if (status == WebRtcCallStatus.failed) {
        _setFailure(
          webrtc.failureReason ?? l10n.theCallWasCutOffPlease,
        );
      }
      _syncTimers();
    });

    // Backstop in case a native call never returns and no step timeout fires.
    _setupTimer = Timer(const Duration(seconds: 60), () {
      if (!mounted) return;
      if (_rtc == null ||
          _rtc == WebRtcCallStatus.connecting ||
          _rtc == WebRtcCallStatus.idle) {
        _log('setup stuck at ${webrtc.currentStage ?? 'starting'}');
        _setFailure(l10n.theCallTookTooLongTo);
      }
    });

    final alreadyLive = webrtc.activeCallId == widget.callId && webrtc.hasPeer;
    if (alreadyLive) {
      _log('reusing live WebRTC peer');
      if (mounted) {
        setState(() => _rtc = webrtc.iceConnected
            ? WebRtcCallStatus.active
            : WebRtcCallStatus.ringing);
        if (webrtc.remoteStreamValue != null) {
          unawaited(_attachRemoteVideo('reused peer'));
        }
      }
    } else if (widget.isCaller) {
      _log('starting WebRTC as caller');
      await webrtc.startCall(
        callId: widget.callId,
        uid: authUid,
        callType: session.type,
      );
    } else {
      _log('answering WebRTC as callee');
      await webrtc.answerCall(
        callId: widget.callId,
        uid: authUid,
        callType: session.type,
      );
    }
    _setupTimer?.cancel();

    if (mounted) setState(() {});
    _syncTimers();
  }

  /// Closes the screen at once. Hanging up continues behind it: saving the end
  /// of the call or turning the camera off can stall, and must never leave
  /// someone stuck on a call they ended.
  Future<void> _safeEndAndLeave() async {
    if (_leaving) return;
    _leaving = true;
    _syncRingback();
    final session = _session;
    if (session == null || !session.status.isOver) {
      unawaited(_markSession('ended'));
    }
    unawaited(_webrtc.endCall(widget.callId));
    ref.read(activeCallProvider.notifier).state = null;
    _leave();
  }

  @override
  void dispose() {
    _webrtc.video.removeListener(_onVideoChanged);
    _webrtc.people.removeListener(_onPeopleChanged);
    _durationTimer?.cancel();
    _ringTimer?.cancel();
    _connectTimer?.cancel();
    _setupTimer?.cancel();
    _remoteSub?.cancel();
    _statusSub?.cancel();
    _stageSub?.cancel();
    _sessionSub?.cancel();
    _trackSub?.cancel();
    _flowSub?.cancel();
    _videoWatchdog?.cancel();
    unawaited(_ringback.setPlaying(false));
    _remoteRenderer.onFirstFrameRendered = null;
    _remoteRenderer.onResize = null;
    try {
      _localRenderer.dispose();
    } catch (_) {}
    try {
      _remoteRenderer.dispose();
    } catch (_) {}
    super.dispose();
  }

  Future<void> _endCall() async {
    await _safeEndAndLeave();
  }

  List<String> _diagnosticLines({
    required WebRtcService webrtc,
    required MediaVerdict verdict,
    required bool remoteFrame,
  }) {
    final local = webrtc.localVideoTrack;
    final remote = webrtc.remoteVideoTrack;
    return [
      'verdict: ${verdict.message}',
      'ice=${webrtc.iceState} conn=${webrtc.connectionState} '
          'candidates: ${webrtc.candidateSummary}',
      'local sdp: ${webrtc.localSdpSummary}',
      'remote sdp: ${webrtc.remoteSdpSummary}',
      'transceivers: ${webrtc.transceiverSummary}',
      'local camera track: ${local == null ? 'NONE' : 'enabled=${local.enabled} muted=${local.muted}'}',
      'remote video track: ${remote == null ? 'NONE' : 'enabled=${remote.enabled} muted=${remote.muted}'}',
      'remote renderer: frame=$remoteFrame size=${_remoteRenderer.videoWidth}x'
          '${_remoteRenderer.videoHeight} reattach=$_remoteReattachCount',
      'stats: ${webrtc.mediaFlow.summary}',
    ];
  }

  @override
  Widget build(BuildContext context) {
    final webrtc = ref.watch(webRtcServiceProvider);

    try {
      final local = webrtc.cameraStream;
      if (_localRenderer.textureId != null &&
          !identical(_localRenderer.srcObject, local)) {
        _localRenderer.srcObject = local;
      }
    } catch (e) {
      _log('build attach local: $e');
    }

    final call = _session;
    final video = webrtc.video.value;
    final peerUid = widget.isCaller ? call?.receiverUid : call?.callerUid;
    final family = ref.watch(groupMembersProvider).valueOrNull;
    final photoUrl =
        family?.where((member) => member.uid == peerUid).firstOrNull?.photoURL;
    final displayName = widget.isCaller
        ? (call?.receiverName ?? l10n.familyMember)
        : (call?.callerName ?? l10n.familyMember);
    final ring = ref.watch(ringOutcomeProvider);
    final ui = resolveCallUiState(
      isCaller: widget.isCaller,
      peerName: displayName,
      rtc: _rtc,
      session: call,
      failure: _failure,
      stage: _stage,
      ringTimedOut: _ringTimedOut,
      ringOutcome: ring?.callId == widget.callId ? ring?.outcome : null,
      reply: _reply,
    );

    final remoteFrame = _remoteFrameRendered || _remoteRenderer.videoWidth > 0;
    final verdict = diagnoseMediaFlow(
      flow: webrtc.mediaFlow,
      iceConnected: webrtc.iceConnected,
      expectVideo: video.isVideo,
      expectOutgoing: video.cameraOn,
      expectIncoming: video.peerCameraOn,
      remoteVideoTrackSeen: webrtc.remoteVideoTrack != null,
      remoteFrameRendered: remoteFrame,
      secondsSinceConnected: webrtc.secondsSinceVideoChanged,
    );
    final connected = ui.phase == CallPhase.connected;
    final people = connected ? webrtc.people.value : const <CallPerson>[];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_safeEndAndLeave());
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF101A28),
        body: Stack(
          // Otherwise the screen is only as wide as the buttons on an iPad.
          fit: StackFit.expand,
          children: [
            // Until the other person's video arrives, show your own camera.
            if (video.cameraOn &&
                !connected &&
                !ui.isTerminal &&
                webrtc.cameraStream != null)
              Positioned.fill(
                key: const Key('call-self-view'),
                child: Opacity(
                  opacity: 0.6,
                  child: RTCVideoView(
                    _localRenderer,
                    mirror: _frontCamera,
                    objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                  ),
                ),
              ),
            if (connected && video.peerCameraOn && people.isEmpty)
              Positioned.fill(
                key: const Key('call-remote-video'),
                child: RTCVideoView(
                  _remoteRenderer,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              ),
            // Keeps white words readable over a bright picture.
            if (video.isVideo && !ui.isTerminal)
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 180,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black87, Colors.transparent],
                      ),
                    ),
                  ),
                ),
              ),
            SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  _header(
                    people.isEmpty ? displayName : l10n.familyCall,
                    ui,
                    connected,
                  ),
                  if (connected && verdict.isProblem)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
                      child: Text(
                        verdict.friendlyMessage,
                        key: const Key('call-video-problem'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.amberAccent,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  if (_showDiagnostics)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: _DiagnosticsPanel(
                        lines: _diagnosticLines(
                          webrtc: webrtc,
                          verdict: verdict,
                          remoteFrame: remoteFrame,
                        ),
                      ),
                    ),
                  Expanded(
                    child: people.isNotEmpty
                        ? _group(
                            caller: displayName,
                            callerUid: peerUid,
                            callerCameraOn: video.peerCameraOn,
                            people: people,
                          )
                        : _middle(
                            name: displayName,
                            photoUrl: photoUrl,
                            ui: ui,
                            connected: connected,
                            remoteFrame: remoteFrame,
                            video: video,
                          ),
                  ),
                  if (connected &&
                      people.isEmpty &&
                      video.peerCameraOn &&
                      !video.cameraOn)
                    _notice(
                      l10n.sCameraIsOnTapVideo(displayName),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                    child: ui.isTerminal
                        ? FilledButton(
                            key: const Key('call-close'),
                            onPressed: _endCall,
                            child: Text(l10n.close),
                          )
                        : ValueListenableBuilder(
                            valueListenable: webrtc.muted,
                            builder: (_, muted, __) => CallControlsPanel(
                              speakerOn: _speaker,
                              cameraOn: video.cameraOn,
                              muted: muted,
                              video: !connected && !video.startedAsVideo
                                  ? VideoControl.notYet
                                  : video.canSwitch
                                      ? VideoControl.ready
                                      : VideoControl.unsupported,
                              onSpeaker: () async {
                                setState(() => _speaker = !_speaker);
                                await webrtc.setSpeakerphone(_speaker);
                              },
                              onVideo: () =>
                                  unawaited(_toggleVideo(displayName)),
                              onMute: () => webrtc.toggleMute(!muted),
                              onFlip: () async {
                                if (await webrtc.switchCamera() && mounted) {
                                  setState(() => _frontCamera = !_frontCamera);
                                }
                              },
                              onEnd: _endCall,
                            ),
                          ),
                  ),
                ],
              ),
            ),
            if (video.cameraOn &&
                connected &&
                people.isEmpty &&
                webrtc.cameraStream != null)
              Positioned(
                right: _selfViewInset.dx,
                top: _selfViewInset.dy,
                child: GestureDetector(
                  onPanUpdate: (d) => setState(
                    () => _selfViewInset += Offset(-d.delta.dx, d.delta.dy),
                  ),
                  child: Container(
                    key: const Key('call-small-self-view'),
                    width: 100,
                    height: 140,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white54),
                    ),
                    clipBehavior: Clip.hardEdge,
                    child: RTCVideoView(
                      _localRenderer,
                      mirror: _frontCamera,
                      objectFit:
                          RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Who this is and how the call is going. Press and hold shows technical
  /// details, for troubleshooting.
  Widget _header(String name, CallUiState ui, bool connected) {
    return GestureDetector(
      key: const Key('call-diagnostics-toggle'),
      behavior: HitTestBehavior.opaque,
      onLongPress: () => setState(() => _showDiagnostics = !_showDiagnostics),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: Column(
          children: [
            Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              connected ? formatDuration(_elapsed) : ui.title,
              key: const Key('call-status-title'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: ui.phase == CallPhase.failed
                    ? Colors.redAccent
                    : Colors.white70,
                fontSize: 18,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Everyone else on a family call, one line each, under the cameras that are on.
  Widget _group({
    required String caller,
    required String? callerUid,
    required bool callerCameraOn,
    required List<CallPerson> people,
  }) {
    final ownCamera = _webrtc.video.value.cameraOn && _webrtc.cameraStream != null;
    final showVideos = ownCamera || callerCameraOn || GroupVideos.hasVideo(people);
    final family = ref.watch(groupMembersProvider).valueOrNull;
    Widget row(String? uid, String name, CallPersonState state) {
      final member = family?.where((m) => m.uid == uid).firstOrNull;
      return CallPersonRow(
        key: ValueKey(uid),
        name: name,
        phone: member?.phone,
        photoUrl: member?.photoURL,
        status: callPersonLabel(state),
        isConnected: state == CallPersonState.connected,
        isOnCall: true,
      );
    }

    return Column(
      children: [
        Expanded(
          flex: showVideos ? 3 : 0,
          child: SizedBox(
            height: showVideos ? null : 0,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13),
              child: GroupVideos(
                people: people,
                others: [
                  if (ownCamera)
                    NamedVideo(
                      name: l10n.you,
                      renderer: _localRenderer,
                      mirror: _frontCamera,
                    ),
                  if (callerCameraOn) NamedVideo(name: caller, renderer: _remoteRenderer),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          flex: 2,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            children: [
              row(callerUid, caller, CallPersonState.connected),
              for (final person in people) row(person.uid, person.name, person.state),
            ],
          ),
        ),
      ],
    );
  }

  Widget _middle({
    required String name,
    required String? photoUrl,
    required CallUiState ui,
    required bool connected,
    required bool remoteFrame,
    required CallVideoState video,
  }) {
    if (connected && video.peerCameraOn && remoteFrame) {
      return const SizedBox.shrink();
    }
    // Your own picture fills the screen while a video call rings.
    final showAvatar = connected || ui.isTerminal || !video.cameraOn;
    final note = !connected
        ? ui.detail
        : video.peerCameraOn
            ? l10n.waitingForSVideo(name)
            : video.cameraOn
                ? l10n.sCameraIsOff(name)
                : null;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showAvatar)
              ChatAvatar(
                name: name,
                photoUrl: photoUrl,
                radius: 84,
                onDark: true,
              ),
            if (note != null) ...[
              const SizedBox(height: 20),
              Text(
                note,
                key: const Key('call-status-detail'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 16),
              ),
            ],
            if (!connected && ui.showSpinner) ...[
              const SizedBox(height: 20),
              const CircularProgressIndicator(color: Colors.white70),
            ],
          ],
        ),
      ),
    );
  }

  Widget _notice(String text) {
    return Container(
      key: const Key('call-video-notice'),
      margin: const EdgeInsets.symmetric(horizontal: 24),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontSize: 15),
      ),
    );
  }
}

class _DiagnosticsPanel extends StatelessWidget {
  const _DiagnosticsPanel({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('call-diagnostics-panel'),
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Text(
              line,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 10,
                fontFamily: 'Courier',
              ),
            ),
        ],
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../models/call_session_model.dart';
import '../../providers/call_provider.dart';
import '../../services/auth_service.dart';
import '../../services/call_diagnostics.dart';
import '../../services/call_permissions.dart';
import '../../services/firestore_service.dart';
import '../../services/media_diagnostics.dart';
import '../../services/ringback_player.dart';
import '../../services/webrtc_service.dart';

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
  bool _cameraOn = true;
  bool _frontCamera = true;
  bool _speaker = true;
  Timer? _durationTimer;
  Timer? _ringTimer;
  Timer? _connectTimer;
  Timer? _setupTimer;
  int _elapsed = 0;
  Offset _localOffset = const Offset(16, 80);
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
  String? _stage;

  void _log(String message) {
    // ignore: avoid_print
    print('[CallScreen ${widget.callId.substring(0, 8)}] $message');
  }

  @override
  void initState() {
    super.initState();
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
      },
      onError: (Object e) {
        _log('session listen error: $e');
        _setFailure(describeCallError(e));
      },
    );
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
        _setFailure(connectTimeoutMessage(candidateSummary: summary));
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

  void _setFailure(String message) {
    _log('FAILURE: $message');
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
      await ref.read(firestoreServiceProvider).updateCallSession(widget.callId, {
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
              'Could not load the call from Firestore. Check your internet '
                  'connection and try again.',
            ),
          );
      if (session == null) {
        throw CallSetupException(
          'load call session',
          'This call is no longer available.',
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

      await _initRenderersSafely();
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
      final secs = webrtc.secondsSinceMediaConnected;
      final hasRemoteVideo = webrtc.remoteVideoTrack != null;
      if (_session?.type == CallType.video &&
          hasRemoteVideo &&
          !_remoteFrameRendered &&
          secs >= 3 &&
          (secs - 3) % 3 == 0 &&
          _remoteReattachCount < 5) {
        _remoteReattachCount++;
        unawaited(_attachRemoteVideo('watchdog #$_remoteReattachCount'));
      }
      if (_showDiagnostics || _session?.type == CallType.video) {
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
      throw CallSetupException('auth', 'You are signed out. Sign in and retry.');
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
          webrtc.failureReason ?? 'The call connection failed. Please retry.',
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
        _setFailure(
          'Call setup got stuck at "${webrtc.currentStage ?? 'starting'}". '
          'Please close and try again.',
        );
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

    if (webrtc.localStream != null) {
      _localRenderer.srcObject = webrtc.localStream;
    }
    if (mounted) setState(() {});
    _syncTimers();
  }

  Future<void> _safeEndAndLeave() async {
    if (_leaving) return;
    _leaving = true;
    _syncRingback();
    final session = _session;
    final alreadyTerminal = session != null &&
        session.status != CallSessionStatus.ringing &&
        session.status != CallSessionStatus.active;
    if (!alreadyTerminal) {
      await _markSession('ended');
    }
    try {
      await ref.read(webRtcServiceProvider).endCall(widget.callId);
    } catch (e) {
      _log('endCall: $e');
    }
    ref.read(activeCallProvider.notifier).state = null;
    _leave();
  }

  @override
  void dispose() {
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
      final local = webrtc.localStream;
      if (local != null && !identical(_localRenderer.srcObject, local)) {
        _localRenderer.srcObject = local;
      }
    } catch (e) {
      _log('build attach local: $e');
    }

    final call = _session;
    final isVideo = call?.type == CallType.video;
    final displayName = widget.isCaller
        ? (call?.receiverName ?? 'Family member')
        : (call?.callerName ?? 'Family member');
    final ui = resolveCallUiState(
      isCaller: widget.isCaller,
      peerName: displayName,
      rtc: _rtc,
      session: call,
      failure: _failure,
      stage: _stage,
      ringTimedOut: _ringTimedOut,
    );

    final remoteFrame = _remoteFrameRendered || _remoteRenderer.videoWidth > 0;
    final verdict = diagnoseMediaFlow(
      flow: webrtc.mediaFlow,
      iceConnected: webrtc.iceConnected,
      expectVideo: isVideo,
      remoteVideoTrackSeen: webrtc.remoteVideoTrack != null,
      remoteFrameRendered: remoteFrame,
      secondsSinceConnected: webrtc.secondsSinceMediaConnected,
    );
    final connected = ui.phase == CallPhase.connected;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_safeEndAndLeave());
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            // Until the other person's video arrives, show your own camera.
            if (isVideo && !connected && !ui.isTerminal && webrtc.localStream != null)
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
            if (isVideo && connected) ...[
              if (!remoteFrame)
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 48,
                        backgroundColor: AppColors.primary,
                        child: Text(
                          initialsFromName(displayName),
                          style:
                              const TextStyle(fontSize: 32, color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Waiting for $displayName\'s video…',
                        key: const Key('call-waiting-video'),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
              Positioned.fill(
                child: RTCVideoView(
                  _remoteRenderer,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              ),
            ] else
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 48,
                        backgroundColor: AppColors.primary,
                        child: Text(
                          initialsFromName(displayName),
                          style:
                              const TextStyle(fontSize: 32, color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        displayName,
                        style: const TextStyle(color: Colors.white, fontSize: 22),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        ui.title,
                        key: const Key('call-status-title'),
                        style: TextStyle(
                          color: ui.phase == CallPhase.failed
                              ? Colors.redAccent
                              : Colors.white70,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (ui.detail != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          ui.detail!,
                          key: const Key('call-status-detail'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 14,
                          ),
                        ),
                      ],
                      if (ui.showSpinner) ...[
                        const SizedBox(height: 20),
                        const CircularProgressIndicator(color: Colors.white70),
                      ],
                    ],
                  ),
                ),
              ),
            if (isVideo && connected && webrtc.localStream != null)
              Positioned(
                left: _localOffset.dx,
                top: _localOffset.dy,
                child: GestureDetector(
                  onPanUpdate: (d) => setState(() => _localOffset += d.delta),
                  child: Container(
                    width: 100,
                    height: 140,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white54),
                    ),
                    clipBehavior: Clip.hardEdge,
                    child: RTCVideoView(
                      _localRenderer,
                      mirror: _frontCamera,
                    ),
                  ),
                ),
              ),
            SafeArea(
              child: Align(
                alignment: Alignment.topRight,
                child: IconButton(
                  key: const Key('call-diagnostics-toggle'),
                  tooltip: 'Call diagnostics',
                  icon: Icon(
                    Icons.info_outline,
                    color: _showDiagnostics ? Colors.amberAccent : Colors.white54,
                  ),
                  onPressed: () =>
                      setState(() => _showDiagnostics = !_showDiagnostics),
                ),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  Text(
                    ui.phase == CallPhase.connected
                        ? formatDuration(_elapsed)
                        : ui.title,
                    style: const TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                  if (connected && isVideo && verdict.isProblem)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                      child: Text(
                        verdict.message,
                        key: const Key('call-video-problem'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.amberAccent,
                          fontSize: 13,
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
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: ui.isTerminal
                        ? FilledButton(
                            key: const Key('call-close'),
                            onPressed: _endCall,
                            child: const Text('Close'),
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              ValueListenableBuilder(
                                valueListenable: webrtc.muted,
                                builder: (_, muted, __) => _Control(
                                  icon: muted ? Icons.mic_off : Icons.mic,
                                  label: 'Mute',
                                  onTap: () => webrtc.toggleMute(!muted),
                                ),
                              ),
                              if (isVideo)
                                _Control(
                                  icon: Icons.cameraswitch,
                                  label: 'Flip',
                                  onTap: () async {
                                    if (await webrtc.switchCamera() && mounted) {
                                      setState(() => _frontCamera = !_frontCamera);
                                    }
                                  },
                                ),
                              if (isVideo)
                                _Control(
                                  icon: _cameraOn
                                      ? Icons.videocam
                                      : Icons.videocam_off,
                                  label: 'Camera',
                                  onTap: () async {
                                    setState(() => _cameraOn = !_cameraOn);
                                    await webrtc.toggleCamera(_cameraOn);
                                  },
                                ),
                              _Control(
                                icon: _speaker
                                    ? Icons.volume_up
                                    : Icons.volume_off,
                                label: 'Speaker',
                                onTap: () async {
                                  setState(() => _speaker = !_speaker);
                                  await webrtc.setSpeakerphone(_speaker);
                                },
                              ),
                              _Control(
                                icon: Icons.call_end,
                                label: 'End',
                                color: AppColors.danger,
                                onTap: _endCall,
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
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

class _Control extends StatelessWidget {
  const _Control({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: color ?? Colors.white24,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 56,
              height: 56,
              child: Icon(icon, color: Colors.white),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ],
    );
  }
}

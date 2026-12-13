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
  bool _muted = false;
  bool _cameraOn = true;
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

  /// Timers that guarantee the screen can never sit on a spinner forever.
  void _syncTimers() {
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
        if (mounted) context.pop();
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
        _remoteRenderer.srcObject = stream;
        setState(() {});
      }
    });

    _stageSub = webrtc.stageStream.listen((stage) {
      if (!mounted) return;
      setState(() => _stage = stage);
    });

    _statusSub = webrtc.status.listen((status) {
      if (!mounted) return;
      _log('webrtc status=$status');
      setState(() => _rtc = status);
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
        setState(() => _rtc = WebRtcCallStatus.ringing);
        if (webrtc.remoteStreamValue != null) {
          _remoteRenderer.srcObject = webrtc.remoteStreamValue;
          _rtc = WebRtcCallStatus.active;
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
    if (mounted) context.pop();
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

  @override
  Widget build(BuildContext context) {
    final webrtc = ref.watch(webRtcServiceProvider);

    try {
      if (webrtc.localStream != null) {
        _localRenderer.srcObject = webrtc.localStream;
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

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_safeEndAndLeave());
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            if (isVideo && ui.phase == CallPhase.connected)
              Positioned.fill(
                child: RTCVideoView(
                  _remoteRenderer,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                ),
              )
            else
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
            if (isVideo && webrtc.localStream != null && !ui.isTerminal)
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
                    child: RTCVideoView(_localRenderer, mirror: true),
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
                              _Control(
                                icon: _muted ? Icons.mic_off : Icons.mic,
                                label: 'Mute',
                                onTap: () async {
                                  setState(() => _muted = !_muted);
                                  await webrtc.toggleMute(_muted);
                                },
                              ),
                              if (isVideo)
                                _Control(
                                  icon: Icons.cameraswitch,
                                  label: 'Flip',
                                  onTap: () => webrtc.switchCamera(),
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

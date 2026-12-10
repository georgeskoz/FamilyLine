import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../models/call_session_model.dart';
import '../../providers/call_provider.dart';
import '../../services/auth_service.dart';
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
  bool _connecting = true;
  String _statusLabel = 'Connecting…';
  Timer? _durationTimer;
  int _elapsed = 0;
  Offset _localOffset = const Offset(16, 80);
  StreamSubscription<MediaStream?>? _remoteSub;
  StreamSubscription<WebRtcCallStatus>? _statusSub;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _statusLabel = widget.isCaller ? 'Calling…' : 'Connecting…';
    // Show Calling/Connecting UI immediately; only then attempt WebRTC.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_bootstrapCall());
    });
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && !_connecting) setState(() => _elapsed++);
    });
  }

  Future<void> _bootstrapCall() async {
    // ignore: avoid_print
    print('[CallScreen] bootstrap start callId=${widget.callId} isCaller=${widget.isCaller}');
    try {
      // ignore: avoid_print
      print('[CallScreen] requesting camera permission');
      final cameraStatus = await Permission.camera.request();
      // ignore: avoid_print
      print('[CallScreen] camera=$cameraStatus');

      // ignore: avoid_print
      print('[CallScreen] requesting microphone permission');
      final micStatus = await Permission.microphone.request();
      // ignore: avoid_print
      print('[CallScreen] microphone=$micStatus');

      if (cameraStatus.isDenied ||
          micStatus.isDenied ||
          cameraStatus.isPermanentlyDenied ||
          micStatus.isPermanentlyDenied) {
        if (!mounted) return;
        await showCallPermissionDeniedDialog(context);
        if (mounted) context.pop();
        return;
      }

      if (!cameraStatus.isGranted || !micStatus.isGranted) {
        throw StateError(
          'Camera/mic not granted (camera=$cameraStatus mic=$micStatus)',
        );
      }

      if (mounted) {
        setState(() {
          _connecting = true;
          _statusLabel = widget.isCaller ? 'Calling…' : 'Connecting…';
        });
      }

      await _initRenderersSafely();
      await _startWebRtcSafely();
    } catch (e, stack) {
      // ignore: avoid_print
      print('Call error: $e');
      // ignore: avoid_print
      print('Stack: $stack');
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Call Error'),
          content: Text('$e'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      await _safeEndAndLeave();
    }
  }

  Future<void> _initRenderersSafely() async {
    try {
      // ignore: avoid_print
      print('[CallScreen] initialize local renderer');
      await _localRenderer.initialize();
      // ignore: avoid_print
      print('[CallScreen] initialize remote renderer');
      await _remoteRenderer.initialize();
    } catch (e, stack) {
      // ignore: avoid_print
      print('[CallScreen] renderer init failed: $e\n$stack');
      rethrow;
    }
  }

  Future<void> _startWebRtcSafely() async {
    if (_started) return;
    _started = true;

    final webrtc = ref.read(webRtcServiceProvider);
    final authUid = ref.read(authStateProvider).valueOrNull?.uid;
    if (authUid == null || authUid.isEmpty) {
      throw StateError('Not signed in.');
    }

    // ignore: avoid_print
    print('[CallScreen] loading call session');
    final session = await ref
        .read(firestoreServiceProvider)
        .watchCallSession(widget.callId)
        .first;
    if (session == null) {
      throw StateError('This call is no longer available.');
    }

    _remoteSub = webrtc.remoteStream.listen((stream) {
      try {
        // ignore: avoid_print
        print('[CallScreen] remote stream update: ${stream != null}');
        if (stream != null && mounted) {
          _remoteRenderer.srcObject = stream;
          setState(() {
            _connecting = false;
            _statusLabel = 'Connected';
          });
        }
      } catch (e) {
        // ignore: avoid_print
        print('[CallScreen] remote stream handler: $e');
      }
    });

    _statusSub = webrtc.status.listen((status) {
      if (!mounted) return;
      // ignore: avoid_print
      print('[CallScreen] webrtc status=$status');
      setState(() {
        switch (status) {
          case WebRtcCallStatus.connecting:
            _statusLabel = 'Connecting…';
            _connecting = true;
          case WebRtcCallStatus.ringing:
            _statusLabel = widget.isCaller ? 'Ringing…' : 'Connecting…';
            _connecting = true;
          case WebRtcCallStatus.active:
            _statusLabel = 'Connected';
            _connecting = false;
          case WebRtcCallStatus.failed:
            _statusLabel = 'Call failed';
          case WebRtcCallStatus.ended:
            _statusLabel = 'Call ended';
          case WebRtcCallStatus.idle:
            _statusLabel = 'Ready';
        }
      });
    });

    try {
      final alreadyLive =
          webrtc.activeCallId == widget.callId && webrtc.hasPeer;
      if (alreadyLive) {
        // ignore: avoid_print
        print('[CallScreen] reusing live WebRTC peer');
        if (webrtc.remoteStreamValue != null && mounted) {
          _remoteRenderer.srcObject = webrtc.remoteStreamValue;
          setState(() {
            _connecting = false;
            _statusLabel = 'Connected';
          });
        }
      } else if (widget.isCaller) {
        // ignore: avoid_print
        print('[CallScreen] starting WebRTC as caller');
        await webrtc.startCall(
          callId: widget.callId,
          uid: authUid,
          callType: session.type,
        );
      } else {
        // ignore: avoid_print
        print('[CallScreen] answering WebRTC as callee');
        await webrtc.answerCall(
          callId: widget.callId,
          uid: authUid,
          callType: session.type,
        );
      }
    } catch (e) {
      // ignore: avoid_print
      print('[CallScreen] WebRTC start/answer failed: $e');
      rethrow;
    }

    try {
      if (webrtc.localStream != null) {
        // ignore: avoid_print
        print('[CallScreen] attach local stream to renderer');
        _localRenderer.srcObject = webrtc.localStream;
      }
    } catch (e) {
      // ignore: avoid_print
      print('[CallScreen] attach local stream failed: $e');
    }

    if (mounted) setState(() {});
  }

  Future<void> _safeEndAndLeave() async {
    try {
      await ref.read(firestoreServiceProvider).updateCallSession(widget.callId, {
        'status': 'ended',
        'endedAt': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (e) {
      // ignore: avoid_print
      print('[CallScreen] update ended status: $e');
    }
    try {
      await ref.read(webRtcServiceProvider).endCall(widget.callId);
    } catch (e) {
      // ignore: avoid_print
      print('[CallScreen] endCall: $e');
    }
    ref.read(activeCallProvider.notifier).state = null;
    if (mounted) context.pop();
  }

  @override
  void dispose() {
    _durationTimer?.cancel();
    _remoteSub?.cancel();
    _statusSub?.cancel();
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
      // ignore: avoid_print
      print('[CallScreen] build attach local: $e');
    }

    return StreamBuilder<CallSessionModel?>(
      stream: ref.read(firestoreServiceProvider).watchCallSession(widget.callId),
      builder: (context, snap) {
        final call = snap.data;
        final isVideo = call?.type == CallType.video;
        final displayName = widget.isCaller
            ? (call?.receiverName ?? 'Family member')
            : (call?.callerName ?? 'Family member');
        final answered = call?.status == CallSessionStatus.active;
        final statusText = _connecting && answered && widget.isCaller
            ? 'Connecting…'
            : _statusLabel;

        return Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              if (isVideo && !_connecting)
                Positioned.fill(
                  child: RTCVideoView(
                    _remoteRenderer,
                    objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                  ),
                )
              else
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 48,
                        backgroundColor: AppColors.primary,
                        child: Text(
                          initialsFromName(displayName),
                          style: const TextStyle(fontSize: 32, color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        displayName,
                        style: const TextStyle(color: Colors.white, fontSize: 22),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        statusText,
                        style: const TextStyle(color: Colors.white70, fontSize: 16),
                      ),
                      if (_connecting) ...[
                        const SizedBox(height: 20),
                        const CircularProgressIndicator(color: Colors.white70),
                      ],
                    ],
                  ),
                ),
              if (isVideo && webrtc.localStream != null)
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
                      _connecting ? statusText : formatDuration(_elapsed),
                      style: const TextStyle(color: Colors.white70, fontSize: 16),
                    ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _Control(
                            icon: _muted ? Icons.mic_off : Icons.mic,
                            label: 'Mute',
                            onTap: () async {
                              try {
                                setState(() => _muted = !_muted);
                                await webrtc.toggleMute(_muted);
                              } catch (e) {
                                // ignore: avoid_print
                                print('[CallScreen] mute: $e');
                              }
                            },
                          ),
                          if (isVideo)
                            _Control(
                              icon: Icons.cameraswitch,
                              label: 'Flip',
                              onTap: () async {
                                try {
                                  await webrtc.switchCamera();
                                } catch (e) {
                                  // ignore: avoid_print
                                  print('[CallScreen] flip camera: $e');
                                }
                              },
                            ),
                          if (isVideo)
                            _Control(
                              icon: _cameraOn ? Icons.videocam : Icons.videocam_off,
                              label: 'Camera',
                              onTap: () async {
                                try {
                                  setState(() => _cameraOn = !_cameraOn);
                                  await webrtc.toggleCamera(_cameraOn);
                                } catch (e) {
                                  // ignore: avoid_print
                                  print('[CallScreen] camera toggle: $e');
                                }
                              },
                            ),
                          _Control(
                            icon: _speaker ? Icons.volume_up : Icons.volume_off,
                            label: 'Speaker',
                            onTap: () async {
                              try {
                                setState(() => _speaker = !_speaker);
                                await webrtc.setSpeakerphone(_speaker);
                              } catch (e) {
                                // ignore: avoid_print
                                print('[CallScreen] speaker: $e');
                              }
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
        );
      },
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

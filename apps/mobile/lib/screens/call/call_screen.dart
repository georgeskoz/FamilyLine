import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../models/call_session_model.dart';
import '../../providers/call_provider.dart';
import '../../services/call_permissions.dart';
import '../../services/firestore_service.dart';
import '../../services/webrtc_service.dart';

class CallScreen extends ConsumerStatefulWidget {
  const CallScreen({super.key, required this.callId});

  final String callId;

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
  int _elapsed = 0;
  Offset _localOffset = const Offset(16, 80);
  StreamSubscription<MediaStream?>? _remoteSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startCallMedia();
    });
    _durationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsed++);
    });
  }

  Future<void> _startCallMedia() async {
    try {
      await _initWebRTC();
    } catch (e) {
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Call Error'),
          content: Text('Could not start call: $e'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _initWebRTC() async {
    final granted = await requestCallMediaPermissions();
    if (!granted) {
      if (mounted) await showCallPermissionDeniedDialog(context);
      return;
    }

    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
    final webrtc = ref.read(webRtcServiceProvider);
    if (webrtc.localStream != null) {
      _localRenderer.srcObject = webrtc.localStream;
    }
    _remoteSub = webrtc.remoteStream.listen((stream) {
      if (stream != null && mounted) {
        _remoteRenderer.srcObject = stream;
        setState(() {});
      }
    });
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _durationTimer?.cancel();
    _remoteSub?.cancel();
    _localRenderer.dispose();
    _remoteRenderer.dispose();
    super.dispose();
  }

  Future<void> _endCall() async {
    try {
      await ref.read(firestoreServiceProvider).updateCallSession(widget.callId, {
        'status': 'ended',
        'endedAt': DateTime.now().millisecondsSinceEpoch,
      });
      await ref.read(webRtcServiceProvider).endCall(widget.callId);
    } catch (e) {
      debugPrint('endCall: $e');
    }
    ref.read(activeCallProvider.notifier).state = null;
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final webrtc = ref.watch(webRtcServiceProvider);

    if (webrtc.localStream != null) {
      _localRenderer.srcObject = webrtc.localStream;
    }

    return StreamBuilder<CallSessionModel?>(
      stream: ref.read(firestoreServiceProvider).watchCallSession(widget.callId),
      builder: (context, snap) {
        final call = snap.data;
        final isVideo = call?.type == CallType.video;
        final displayName = call?.receiverName ?? call?.callerName ?? 'Call';

        return Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              if (isVideo)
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
                    ],
                  ),
                ),
              if (isVideo)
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
                      formatDuration(_elapsed),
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
                              setState(() => _muted = !_muted);
                              await webrtc.toggleMute(_muted);
                            },
                          ),
                          if (isVideo)
                            _Control(
                              icon: _cameraOn ? Icons.videocam : Icons.videocam_off,
                              label: 'Camera',
                              onTap: () async {
                                setState(() => _cameraOn = !_cameraOn);
                                await webrtc.toggleCamera(_cameraOn);
                              },
                            ),
                          _Control(
                            icon: _speaker ? Icons.volume_up : Icons.volume_off,
                            label: 'Speaker',
                            onTap: () => setState(() => _speaker = !_speaker),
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

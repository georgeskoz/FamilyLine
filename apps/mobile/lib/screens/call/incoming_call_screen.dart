import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../models/call_session_model.dart';
import '../../services/call_diagnostics.dart';
import '../../services/call_permissions.dart';
import '../../services/firestore_service.dart';
import '../../services/incoming_call_ringer.dart';
import '../../services/notification_service.dart';

class IncomingCallScreen extends ConsumerStatefulWidget {
  const IncomingCallScreen({super.key, required this.callId});

  final String callId;

  @override
  ConsumerState<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends ConsumerState<IncomingCallScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _answer() async {
    // ignore: avoid_print
    print('[IncomingCall] answer tapped');
    final ringer = ref.read(incomingCallRingerProvider);
    // Silence and release the audio session first so WebRTC can take it over.
    await ringer.dismiss(widget.callId);
    try {
      final session = await ref
          .read(firestoreServiceProvider)
          .watchCallSession(widget.callId)
          .first;
      if (session == null || session.status != CallSessionStatus.ringing) {
        throw StateError('This call has already ended.');
      }
      final granted = await requestCallMediaPermissions(
        video: session.type == CallType.video,
      );
      // ignore: avoid_print
      print('[IncomingCall] media permissions granted=$granted');

      if (!granted) {
        if (mounted) {
          await showCallPermissionDeniedDialog(context);
          unawaited(
            ringer.startRinging(
              widget.callId,
              startedAt: session.startedAt,
              force: true,
            ),
          );
        }
        return;
      }

      await ref
          .read(firestoreServiceProvider)
          .updateCallSession(widget.callId, {
        'status': 'active',
        'answeredAt': DateTime.now().millisecondsSinceEpoch,
      });

      await ref.read(notificationServiceProvider).cancelIncomingCallAlert();

      // Navigate first so Connecting UI is visible, then WebRTC starts.
      if (mounted) {
        context.go('/call/${widget.callId}?role=callee');
      }
    } catch (e, stack) {
      // ignore: avoid_print
      print('Call error: $e');
      // ignore: avoid_print
      print('Stack: $stack');
      if (mounted) {
        showDialog<void>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Call Error'),
            content: Text(describeCallError(e)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    }
  }

  Future<void> _decline() async {
    await ref.read(incomingCallRingerProvider).dismiss(widget.callId);
    await ref.read(firestoreServiceProvider).updateCallSession(widget.callId, {
      'status': 'ended',
      'endedAt': DateTime.now().millisecondsSinceEpoch,
    });
    await ref.read(notificationServiceProvider).cancelIncomingCallAlert();
    if (mounted) context.pop();
  }

  void _leaveIfCallGone(CallSessionModel? call) {
    if (_leaving || call == null) return;
    if (call.status == CallSessionStatus.ringing ||
        call.status == CallSessionStatus.active) {
      return;
    }
    _leaving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(incomingCallRingerProvider).dismiss(widget.callId));
      ref.read(notificationServiceProvider).cancelIncomingCallAlert();
      if (context.canPop()) context.pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream:
          ref.read(firestoreServiceProvider).watchCallSession(widget.callId),
      builder: (context, snap) {
        final call = snap.data;
        _leaveIfCallGone(call);
        final name = call?.callerName ?? 'Unknown';

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            unawaited(_decline());
          },
          child: Scaffold(
            backgroundColor: AppColors.primary,
            body: SafeArea(
              child: Column(
                children: [
                  const SizedBox(height: 48),
                  if (call?.sequentialFamilyCall == true)
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.accent,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        'Family Call',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  AnimatedBuilder(
                    animation: _pulse,
                    builder: (_, __) {
                      final scale = 1 + (_pulse.value * 0.08);
                      return Transform.scale(
                        scale: scale,
                        child: CircleAvatar(
                          radius: 64,
                          backgroundColor: Colors.white.withValues(alpha: 0.2),
                          child: CircleAvatar(
                            radius: 56,
                            backgroundColor: AppColors.accent,
                            child: Text(
                              initialsFromName(name),
                              style: const TextStyle(
                                fontSize: 36,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  Text(
                    name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    call?.type.name == 'video'
                        ? 'Incoming video call'
                        : 'Incoming voice call',
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const Spacer(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _ActionButton(
                        icon: Icons.call_end,
                        color: AppColors.danger,
                        label: 'Decline',
                        onTap: _decline,
                      ),
                      _ActionButton(
                        icon: Icons.call,
                        color: AppColors.success,
                        label: 'Answer',
                        onTap: _answer,
                      ),
                    ],
                  ),
                  const SizedBox(height: 48),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Material(
          color: color,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 72,
              height: 72,
              child: Icon(icon, color: Colors.white, size: 32),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(label, style: const TextStyle(color: Colors.white)),
      ],
    );
  }
}

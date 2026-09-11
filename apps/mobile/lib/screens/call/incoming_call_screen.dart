import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../services/call_permissions.dart';
import '../../services/firestore_service.dart';
import '../../services/webrtc_service.dart';

class IncomingCallScreen extends ConsumerStatefulWidget {
  const IncomingCallScreen({super.key, required this.callId});

  final String callId;

  @override
  ConsumerState<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends ConsumerState<IncomingCallScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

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
    final granted = await ensureCallMediaPermissions(context);
    if (!granted) return;

    try {
      final session = await ref
          .read(firestoreServiceProvider)
          .watchCallSession(widget.callId)
          .first;
      if (session == null) {
        throw StateError('This call is no longer available.');
      }

      final receiverUid = session.receiverUid;
      if (receiverUid == null || receiverUid.isEmpty) {
        throw StateError('Call session is missing the receiver.');
      }

      await ref.read(firestoreServiceProvider).updateCallSession(widget.callId, {
        'status': 'active',
        'answeredAt': DateTime.now().millisecondsSinceEpoch,
      });

      await ref.read(webRtcServiceProvider).answerCall(
            callId: widget.callId,
            uid: receiverUid,
            callType: session.type,
          );

      if (mounted) context.go('/call/${widget.callId}');
    } catch (e) {
      if (mounted) showCallErrorDialog(context, e);
    }
  }

  Future<void> _decline() async {
    await ref.read(firestoreServiceProvider).updateCallSession(widget.callId, {
      'status': 'ended',
      'endedAt': DateTime.now().millisecondsSinceEpoch,
    });
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: ref.read(firestoreServiceProvider).watchCallSession(widget.callId),
      builder: (context, snap) {
        final call = snap.data;
        final name = call?.callerName ?? 'Unknown';

        return Scaffold(
          backgroundColor: AppColors.primary,
          body: SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 48),
                if (call?.sequentialFamilyCall == true)
                  Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
                  call?.type.name == 'video' ? 'Incoming video call' : 'Incoming voice call',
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

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../l10n/l10n.dart';
import '../../models/call_session_model.dart';
import '../../services/auth_service.dart';
import '../../services/call_permissions.dart';
import '../../services/firestore_service.dart';
import '../../services/incoming_call_ringer.dart';
import '../../services/notification_service.dart';
import '../../services/quick_reply.dart';
import '../../services/webrtc_service.dart';
import 'widgets/call_button.dart';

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
  CallSessionModel? _call;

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
        throw Exception(l10n.thisCallHasAlreadyEnded);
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
        showCallErrorDialog(context, e);
      }
    }
  }

  Future<void> _decline([QuickReply? reply]) async {
    if (_leaving) return;
    _leaving = true;
    unawaited(ref.read(incomingCallRingerProvider).dismiss(widget.callId));
    ref.read(notificationServiceProvider).cancelIncomingCallAlert();
    unawaited(
      _saveDecline(reply).catchError((Object e) {
        // ignore: avoid_print
        print('[IncomingCall] could not save the decline: $e');
      }),
    );
    if (context.canPop()) context.pop();
  }

  Future<void> _saveDecline(QuickReply? reply) {
    final firestore = ref.read(firestoreServiceProvider);
    final call = _call;
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (reply == null || call == null || uid == null) {
      return firestore.updateCallSession(widget.callId, {
        'status': 'ended',
        'endedAt': DateTime.now().millisecondsSinceEpoch,
      });
    }
    return replyToCall(
      firestore: firestore,
      webrtc: ref.read(webRtcServiceProvider),
      call: call,
      uid: uid,
      reply: reply,
    );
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
        final call = _call = snap.data ?? _call;
        _leaveIfCallGone(call);
        final name = call?.callerName ?? l10n.familyMember;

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
                      child: Text(
                        l10n.callingTheWholeFamily,
                        style: const TextStyle(fontWeight: FontWeight.w700),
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
                        ? l10n.incomingVideoCall
                        : l10n.incomingVoiceCall,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  // Anyone can choose any name, so say what we know.
                  if (call?.isOutsideFamily == true) ...[
                    const SizedBox(height: 16),
                    Text(
                      l10n.notInYourFamilyNumber(call!.callerNumber ?? '').trim(),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const Spacer(),
                  Text(
                    l10n.cantTalkSendAQuickReply,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      children: [
                        for (final (reply, label) in [
                          (QuickReply.coming, l10n.coming),
                          (QuickReply.later, l10n.later),
                        ]) ...[
                          if (reply == QuickReply.later) const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: () => _decline(reply),
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white24,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 52),
                                textStyle: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              child: Text(label),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 32),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      CallButton(
                        icon: Icons.call_end,
                        color: AppColors.danger,
                        label: l10n.decline,
                        size: 72,
                        onTap: _decline,
                      ),
                      CallButton(
                        icon: Icons.call,
                        color: AppColors.success,
                        label: l10n.answer,
                        size: 72,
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

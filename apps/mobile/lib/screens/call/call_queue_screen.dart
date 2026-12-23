import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../models/call_session_model.dart';
import '../../providers/call_provider.dart';
import '../../services/auth_service.dart';
import '../../services/call_diagnostics.dart';
import '../../services/call_permissions.dart';
import '../../services/firestore_service.dart';
import '../../services/ringback_player.dart';
import '../../services/webrtc_service.dart';

class CallQueueScreen extends ConsumerStatefulWidget {
  const CallQueueScreen({super.key});

  @override
  ConsumerState<CallQueueScreen> createState() => _CallQueueScreenState();
}

class _CallQueueScreenState extends ConsumerState<CallQueueScreen> {
  String? _webrtcStartedForCallId;
  String? _openedCallScreenFor;
  StreamSubscription<WebRtcCallStatus>? _statusSub;
  StreamSubscription<CallSessionModel?>? _sessionSub;
  late final RingbackPlayer _ringback = ref.read(ringbackPlayerProvider);

  @override
  void initState() {
    super.initState();
    _statusSub = ref.read(webRtcServiceProvider).status.listen((status) {
      unawaited(_ringback.setPlaying(status == WebRtcCallStatus.ringing));
      if (status == WebRtcCallStatus.active) {
        unawaited(_goToActiveCall());
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _watchSession(ref.read(callQueueProvider).currentCallId);
      unawaited(_ensureWebRtcForCurrent());
    });
  }

  @override
  void dispose() {
    _statusSub?.cancel();
    _sessionSub?.cancel();
    unawaited(_ringback.setPlaying(false));
    super.dispose();
  }

  void _watchSession(String? callId) {
    unawaited(_sessionSub?.cancel());
    _sessionSub = null;
    if (callId == null) return;
    _sessionSub = ref.read(firestoreServiceProvider).watchCallSession(callId).listen((session) {
      if (session?.status == CallSessionStatus.active) {
        unawaited(_goToActiveCall());
      } else if (session != null && session.status.isOver) {
        unawaited(ref.read(callQueueProvider.notifier).onCallOver(callId));
      }
    });
  }

  Future<void> _goToActiveCall() async {
    final callId = ref.read(callQueueProvider).currentCallId;
    if (callId == null || _openedCallScreenFor == callId) return;
    _openedCallScreenFor = callId;
    unawaited(_ringback.setPlaying(false));
    unawaited(ref.read(callQueueProvider.notifier).markAnswered());
    if (!mounted) return;
    final notifier = ref.read(callQueueProvider.notifier);
    await context.push('/call/$callId?role=caller');
    notifier.finishAfterAnswer();
  }

  Future<void> _ensureWebRtcForCurrent() async {
    final queue = ref.read(callQueueProvider);
    final callId = queue.currentCallId;
    if (callId == null || callId == _webrtcStartedForCallId) return;

    _webrtcStartedForCallId = callId;
    // ignore: avoid_print
    print('[CallQueue] starting WebRTC for $callId');

    try {
      final granted = await requestCallMediaPermissions(
        video: queue.callType == CallType.video,
      );
      // ignore: avoid_print
      print('[CallQueue] media permissions granted=$granted');

      if (!granted) {
        if (mounted) await showCallPermissionDeniedDialog(context);
        return;
      }

      final uid = ref.read(authStateProvider).valueOrNull?.uid;
      if (uid == null) return;

      await ref.read(webRtcServiceProvider).startCall(
            callId: callId,
            uid: uid,
            callType: queue.callType,
          );
      // ignore: avoid_print
      print('[CallQueue] WebRTC start OK for $callId');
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

  @override
  Widget build(BuildContext context) {
    ref.listen(callQueueProvider, (prev, next) {
      if (prev?.currentCallId != next.currentCallId) {
        _watchSession(next.currentCallId);
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _ensureWebRtcForCurrent());
      }
    });

    final queue = ref.watch(callQueueProvider);

    if (queue.isComplete) {
      return _SummaryScreen(
        answered: queue.answeredCount,
        skipped: queue.skippedCount,
        onDone: () {
          ref.read(callQueueProvider.notifier).reset();
          context.pop();
        },
      );
    }

    final current = queue.currentMember;
    final position = queue.currentIndex + 1;
    final total = queue.members.length;

    return Scaffold(
      appBar: AppBar(
        title: Text('$position of $total members'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => ref.read(callQueueProvider.notifier).endEntireQueue(),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            if (current != null) ...[
              CircleAvatar(
                radius: 56,
                backgroundColor: AppColors.accent.withValues(alpha: 0.3),
                child: Text(
                  initialsFromName(current.displayName),
                  style: const TextStyle(fontSize: 36, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                current.displayName,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                'Ringing… ${queue.ringSecondsLeft}s',
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: AppColors.textSecondary,
                    ),
              ),
            ],
            const SizedBox(height: 32),
            Expanded(
              child: ListView.builder(
                itemCount: queue.members.length,
                itemBuilder: (_, i) {
                  final m = queue.members[i];
                  final status =
                      queue.statuses[m.uid] ?? CallQueueMemberStatus.waiting;
                  return ListTile(
                    leading: CircleAvatar(
                      child: Text(initialsFromName(m.displayName)),
                    ),
                    title: Text(m.displayName),
                    trailing: _StatusIcon(
                      status: status,
                      isCurrent: i == queue.currentIndex,
                    ),
                  );
                },
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () =>
                        ref.read(callQueueProvider.notifier).skipCurrent(),
                    child: const Text('Skip'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.danger,
                    ),
                    onPressed: () =>
                        ref.read(callQueueProvider.notifier).endEntireQueue(),
                    child: const Text('End Queue'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusIcon extends StatelessWidget {
  const _StatusIcon({required this.status, required this.isCurrent});

  final CallQueueMemberStatus status;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    if (isCurrent && status == CallQueueMemberStatus.calling) {
      return const Icon(Icons.ring_volume, color: AppColors.accent);
    }
    return switch (status) {
      CallQueueMemberStatus.waiting =>
        const Icon(Icons.hourglass_empty, color: AppColors.textSecondary),
      CallQueueMemberStatus.calling =>
        const Icon(Icons.ring_volume, color: AppColors.accent),
      CallQueueMemberStatus.answered =>
        const Icon(Icons.check_circle, color: AppColors.success),
      CallQueueMemberStatus.skipped =>
        const Icon(Icons.skip_next, color: AppColors.textSecondary),
      CallQueueMemberStatus.noAnswer =>
        const Icon(Icons.phone_missed, color: AppColors.danger),
    };
  }
}

class _SummaryScreen extends StatelessWidget {
  const _SummaryScreen({
    required this.answered,
    required this.skipped,
    required this.onDone,
  });

  final int answered;
  final int skipped;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Family call complete')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Icon(Icons.check_circle, color: AppColors.success, size: 64),
            const SizedBox(height: 16),
            Text('Answered: $answered'),
            Text('Skipped / no answer: $skipped'),
            const Spacer(),
            ElevatedButton(onPressed: onDone, child: const Text('Done')),
          ],
        ),
      ),
    );
  }
}

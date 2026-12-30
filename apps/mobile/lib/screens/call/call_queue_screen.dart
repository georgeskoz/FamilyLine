import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../l10n/l10n.dart';
import '../../providers/call_provider.dart';
import '../../services/ringback_player.dart';

class CallQueueScreen extends ConsumerStatefulWidget {
  const CallQueueScreen({super.key});

  @override
  ConsumerState<CallQueueScreen> createState() => _CallQueueScreenState();
}

class _CallQueueScreenState extends ConsumerState<CallQueueScreen> {
  String? _openedCallScreenFor;
  late final CallQueueNotifier _queue = ref.read(callQueueProvider.notifier);
  late final RingbackPlayer _ringback = ref.read(ringbackPlayerProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _follow(ref.read(callQueueProvider));
    });
  }

  @override
  void dispose() {
    unawaited(_ringback.setPlaying(false));
    // Leaving with the back button must not leave the family's phones ringing.
    Future.microtask(_queue.stopCalling);
    super.dispose();
  }

  void _follow(CallQueueState queue) {
    final callId = queue.currentCallId;
    if (callId == null) {
      unawaited(_ringback.setPlaying(queue.isActive && queue.nextIndex == null));
    } else {
      unawaited(_openCall(callId));
    }
  }

  /// Someone answered. The call screen connects the call.
  Future<void> _openCall(String callId) async {
    if (_openedCallScreenFor == callId) return;
    _openedCallScreenFor = callId;
    await _ringback.setPlaying(false);
    if (!mounted) return;
    await context.push('/call/$callId?role=caller');
    _queue.callFinished(callId);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(callQueueProvider, (_, next) => _follow(next));

    final queue = ref.watch(callQueueProvider);

    if (queue.isComplete) {
      return _SummaryScreen(
        answered: queue.answeredCount,
        onDone: () {
          ref.read(callQueueProvider.notifier).reset();
          context.pop();
        },
      );
    }

    final next = queue.nextMember;
    final shown = next ?? queue.currentMember;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.callingTheWholeFamily),
        leading: IconButton(
          tooltip: l10n.stopCalling,
          icon: const Icon(Icons.close),
          onPressed: _queue.stopCalling,
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            if (shown != null) ...[
              CircleAvatar(
                radius: 44,
                backgroundColor: AppColors.accent.withValues(alpha: 0.3),
                child: Text(
                  initialsFromName(shown.displayName),
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                next != null
                    ? l10n.callingNext(next.displayName)
                    : l10n.sPhoneIsBeingCalled(shown.displayName),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              l10n.tapSomeoneToCallThemNow,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
            const SizedBox(height: 16),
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
                    trailing: _StatusLabel(status),
                    onTap: status == CallQueueMemberStatus.calling
                        ? null
                        : () => _queue.callNow(m),
                  );
                },
              ),
            ),
            Row(
              children: [
                if (queue.nextIndex != null || queue.nextWaiting != null) ...[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _queue.callNext,
                      child: Text(l10n.nextPerson),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
                    onPressed: _queue.stopCalling,
                    child: Text(l10n.stopCalling),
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

class _StatusLabel extends StatelessWidget {
  const _StatusLabel(this.status);

  final CallQueueMemberStatus status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      CallQueueMemberStatus.waiting => (l10n.waiting, AppColors.textSecondary),
      CallQueueMemberStatus.calling => (l10n.ringing, AppColors.primary),
      CallQueueMemberStatus.answered => (l10n.answered, AppColors.voiceCallText),
      CallQueueMemberStatus.skipped => (l10n.skipped, AppColors.textSecondary),
      CallQueueMemberStatus.noAnswer => (l10n.noAnswer, AppColors.dangerText),
    };
    return Text(
      label,
      style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w600),
    );
  }
}

class _SummaryScreen extends StatelessWidget {
  const _SummaryScreen({
    required this.answered,
    required this.onDone,
  });

  final int answered;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(l10n.finishedCalling)),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              answered > 0 ? Icons.check_circle : Icons.phone_missed,
              color: answered > 0 ? AppColors.success : AppColors.textSecondary,
              size: 64,
            ),
            const SizedBox(height: 16),
            Text(
              switch (answered) {
                0 => l10n.noOneAnsweredThisTime,
                1 => l10n.n1PersonAnswered,
                _ => l10n.peopleAnswered(answered),
              },
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            if (answered == 0) ...[
              const SizedBox(height: 8),
              Text(
                l10n.youCanSendAMessageAnd,
                textAlign: TextAlign.center,
              ),
            ],
            const Spacer(),
            ElevatedButton(onPressed: onDone, child: Text(l10n.done)),
          ],
        ),
      ),
    );
  }
}

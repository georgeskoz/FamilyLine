import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../providers/call_provider.dart';

class CallQueueScreen extends ConsumerWidget {
  const CallQueueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
                  final status = queue.statuses[m.uid] ?? CallQueueMemberStatus.waiting;
                  return ListTile(
                    leading: CircleAvatar(
                      child: Text(initialsFromName(m.displayName)),
                    ),
                    title: Text(m.displayName),
                    trailing: _StatusIcon(status: status, isCurrent: i == queue.currentIndex),
                  );
                },
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => ref.read(callQueueProvider.notifier).skipCurrent(),
                    child: const Text('Skip'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
                    onPressed: () => ref.read(callQueueProvider.notifier).endEntireQueue(),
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
      CallQueueMemberStatus.answered => const Icon(Icons.check_circle, color: AppColors.success),
      CallQueueMemberStatus.skipped => const Icon(Icons.skip_next, color: AppColors.textSecondary),
      CallQueueMemberStatus.noAnswer => const Icon(Icons.phone_missed, color: AppColors.danger),
      CallQueueMemberStatus.calling => const Icon(Icons.phone_in_talk, color: AppColors.accent),
      CallQueueMemberStatus.waiting => const Icon(Icons.hourglass_empty, color: AppColors.textSecondary),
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
      appBar: AppBar(title: const Text('Family Call Complete')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.check_circle_outline, size: 72, color: AppColors.success),
            const SizedBox(height: 16),
            Text(
              'Call queue finished',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 24),
            Text('$answered answered · $skipped skipped/no answer'),
            const SizedBox(height: 32),
            ElevatedButton(onPressed: onDone, child: const Text('Done')),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../../core/constants.dart';
import '../../../core/theme.dart';
import '../../../models/doorbell_event_model.dart';
import '../../../providers/doorbell_provider.dart';
import '../../../providers/groups_provider.dart';
import '../../../services/auth_service.dart';
import '../../../services/firestore_service.dart';

class DoorbellButton extends ConsumerStatefulWidget {
  const DoorbellButton({super.key});

  @override
  ConsumerState<DoorbellButton> createState() => _DoorbellButtonState();
}

class _DoorbellButtonState extends ConsumerState<DoorbellButton> {
  bool _ringing = false;

  Future<void> _ring() async {
    final group = ref.read(selectedGroupProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (group == null || user == null || _ringing) return;

    setState(() => _ringing = true);
    try {
      await ref.read(firestoreServiceProvider).ringDoorbell(
            groupId: group.id,
            groupName: group.name,
            ringerUid: user.uid,
            ringerName: profile?.displayName.isNotEmpty == true
                ? profile!.displayName
                : (user.displayName ?? 'Family member'),
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Doorbell rung — the family has been notified.')),
        );
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _ringing = false);
    }
  }

  Future<void> _cancel(String eventId) async {
    await ref.read(firestoreServiceProvider).dismissDoorbell(eventId);
  }

  @override
  Widget build(BuildContext context) {
    final events = ref.watch(doorbellEventsProvider).valueOrNull ?? const [];
    final myRing = ref.watch(myActiveDoorbellProvider);
    final log = events.take(5).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Doorbell',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              'Let the family know you are at the door or need attention.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (myRing != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.notifications_active, color: AppColors.accent),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Waiting for family to answer…',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _cancel(myRing.id),
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ),
            ElevatedButton.icon(
              onPressed: _ringing || myRing != null ? null : _ring,
              icon: _ringing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.doorbell),
              label: Text(_ringing ? 'Ringing…' : 'Ring Doorbell'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: AppColors.primary,
                disabledBackgroundColor: AppColors.accent.withValues(alpha: 0.4),
              ),
            ),
            if (log.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Recent activity',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              for (final event in log) _DoorbellLogTile(event: event),
            ],
          ],
        ),
      ),
    );
  }
}

class _DoorbellLogTile extends StatelessWidget {
  const _DoorbellLogTile({required this.event});

  final DoorbellEventModel event;

  @override
  Widget build(BuildContext context) {
    final when = event.createdAt > 0
        ? timeago.format(DateTime.fromMillisecondsSinceEpoch(event.createdAt))
        : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(_icon, size: 18, color: _color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.ringerName,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  _detail,
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          Text(
            when,
            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  DoorbellStatus get _status {
    if (event.status == DoorbellStatus.ringing &&
        DateTime.now().millisecondsSinceEpoch - event.createdAt >
            doorbellRingTimeoutMs) {
      return DoorbellStatus.expired;
    }
    return event.status;
  }

  IconData get _icon {
    switch (_status) {
      case DoorbellStatus.acknowledged:
        return Icons.check_circle;
      case DoorbellStatus.dismissed:
        return Icons.cancel;
      case DoorbellStatus.expired:
        return Icons.timer_off;
      case DoorbellStatus.ringing:
        return Icons.doorbell;
    }
  }

  Color get _color {
    switch (_status) {
      case DoorbellStatus.acknowledged:
        return AppColors.success;
      case DoorbellStatus.dismissed:
      case DoorbellStatus.expired:
        return AppColors.textSecondary;
      case DoorbellStatus.ringing:
        return AppColors.accent;
    }
  }

  String get _detail {
    switch (_status) {
      case DoorbellStatus.acknowledged:
        final name = event.acknowledgedByName;
        return name != null && name.isNotEmpty ? 'Answered by $name' : 'Answered';
      case DoorbellStatus.dismissed:
        return 'Cancelled';
      case DoorbellStatus.expired:
        return 'No answer';
      case DoorbellStatus.ringing:
        return 'Rang the doorbell';
    }
  }
}

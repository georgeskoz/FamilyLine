import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../../core/constants.dart';
import '../../../core/friendly_errors.dart';
import '../../../core/theme.dart';
import '../../../l10n/l10n.dart';
import '../../../models/doorbell_event_model.dart';
import '../../../providers/doorbell_provider.dart';
import '../../../providers/groups_provider.dart';
import '../../../services/auth_service.dart';
import '../../../services/firestore_service.dart';
import 'home_action_button.dart';

class DoorbellButton extends ConsumerStatefulWidget {
  const DoorbellButton({super.key, this.beside});

  /// Another button to show next to the doorbell.
  final Widget? beside;

  @override
  ConsumerState<DoorbellButton> createState() => _DoorbellButtonState();
}

class _DoorbellButtonState extends ConsumerState<DoorbellButton> {
  /// Darker than the brand navy, to be easy to read on coral.
  static const _onAccent = Color(0xFF14283F);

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
          SnackBar(content: Text(l10n.dingDongWereLettingYourFamily)),
        );
      }
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(err))),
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
    final mine = ref.watch(myDoorbellProvider);
    final myBell = mine?.groupId == ref.watch(selectedGroupProvider)?.id ? mine : null;
    final myRing = myBell != null &&
            myBell.isActiveAt(
              DateTime.now().millisecondsSinceEpoch,
              doorbellRingTimeoutMs,
            )
        ? myBell
        : null;
    final answer = _answer(myBell);
    final log = events.take(5).toList();

    final status = answer ?? (myRing != null ? l10n.waitingForSomeoneToAnswer : null);
    final beside = widget.beside;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: myRing != null
                    ? HomeActionButton(
                        icon: Icons.notifications_off,
                        label: l10n.stop,
                        background: AppColors.accent,
                        foreground: _onAccent,
                        onPressed: () => _cancel(myRing.id),
                      )
                    : HomeActionButton(
                        icon: Icons.notifications,
                        label: l10n.ringDoorbell,
                        hint: l10n.tellEveryoneYoureAtTheDoor,
                        background: AppColors.accent,
                        foreground: _onAccent,
                        busy: _ringing,
                        onPressed: _ring,
                      ),
              ),
              if (beside != null) ...[
                const SizedBox(width: 12),
                Expanded(child: beside),
              ],
            ],
          ),
        ),
        if (status != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Icon(Icons.doorbell, color: AppColors.accent, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          status,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: answer == null ? null : FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (log.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => _showRecent(context, log),
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 44),
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
              child: Text(l10n.seeWhoRangRecently),
            ),
          ),
      ],
    );
  }

  String? _answer(DoorbellEventModel? bell) {
    if (bell?.comingName case final name?) return l10n.isComing(name);
    if (bell?.laterName case final name?) return l10n.willComeLater(name);
    return null;
  }

  void _showRecent(BuildContext context, List<DoorbellEventModel> log) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.whoRangRecently,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 16),
              for (final event in log) _DoorbellLogTile(event: event),
            ],
          ),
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
        return name != null && name.isNotEmpty ? l10n.answeredBy(name) : l10n.answered;
      case DoorbellStatus.dismissed:
        return l10n.cancelled;
      case DoorbellStatus.expired:
        final name = event.laterName;
        return name != null ? l10n.saidLater(name) : l10n.noAnswer;
      case DoorbellStatus.ringing:
        return l10n.rangTheDoorbell;
    }
  }
}

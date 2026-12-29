import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants.dart';
import '../../core/friendly_errors.dart';
import '../../core/theme.dart';
import '../../l10n/l10n.dart';
import '../../models/doorbell_event_model.dart';
import '../../providers/doorbell_provider.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/notification_service.dart';

class IncomingDoorbellScreen extends ConsumerStatefulWidget {
  const IncomingDoorbellScreen({super.key, required this.eventId});

  final String eventId;

  @override
  ConsumerState<IncomingDoorbellScreen> createState() =>
      _IncomingDoorbellScreenState();
}

class _IncomingDoorbellScreenState extends ConsumerState<IncomingDoorbellScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  bool _busy = false;
  Timer? _timeout;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _timeout?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  void _armTimeout(DoorbellEventModel event) {
    _timeout?.cancel();
    final remaining = doorbellRingTimeoutMs -
        (DateTime.now().millisecondsSinceEpoch - event.createdAt);
    if (remaining <= 0) {
      _dismiss();
      return;
    }
    _timeout = Timer(Duration(milliseconds: remaining), _dismiss);
  }

  Future<void> _acknowledge() async {
    if (_busy) return;
    final user = ref.read(authStateProvider).valueOrNull;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (user == null) return;

    setState(() => _busy = true);
    try {
      await ref.read(firestoreServiceProvider).acknowledgeDoorbell(
            eventId: widget.eventId,
            uid: user.uid,
            displayName: profile?.displayName.isNotEmpty == true
                ? profile!.displayName
                : (user.displayName ?? 'Family member'),
          );
      await ref.read(notificationServiceProvider).cancelDoorbellAlert();
      if (mounted) context.pop();
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(err))),
        );
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _dismiss() async {
    final dismissed = {...ref.read(dismissedDoorbellIdsProvider)};
    dismissed.add(widget.eventId);
    ref.read(dismissedDoorbellIdsProvider.notifier).state = dismissed;
    await ref.read(notificationServiceProvider).cancelDoorbellAlert();
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DoorbellEventModel?>(
      stream: ref.read(firestoreServiceProvider).watchDoorbellEvent(widget.eventId),
      builder: (context, snap) {
        final event = snap.data;
        if (event != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (event.status != DoorbellStatus.ringing) {
              if (Navigator.of(context).canPop()) context.pop();
              return;
            }
            if (_timeout == null) _armTimeout(event);
          });
        }

        final name = event?.ringerName ?? l10n.aFamilyMember;
        final groupName = event?.groupName ?? l10n.yourFamilyInSentence;

        return Scaffold(
          backgroundColor: AppColors.primary,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const SizedBox(height: 32),
                  Text(
                    l10n.doorbell,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: Colors.white70,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 24),
                  ScaleTransition(
                    scale: Tween<double>(begin: 0.92, end: 1.08).animate(
                      CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
                    ),
                    child: Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.doorbell,
                        size: 64,
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                  Text(
                    name,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.isAtTheDoor(groupName),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _busy ? null : _dismiss,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white70),
                            minimumSize: const Size(0, 52),
                          ),
                          child: Text(l10n.later),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _busy ? null : _acknowledge,
                          icon: const Icon(Icons.check),
                          label: Text(_busy ? l10n.answering : l10n.imComing),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: AppColors.primary,
                            minimumSize: const Size(0, 52),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

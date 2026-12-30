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
import '../../services/quick_reply.dart';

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
  bool _done = false;
  bool _left = false;
  DoorbellEventModel? _bell;
  late final Stream<DoorbellEventModel?> _event;
  Timer? _timeout;

  @override
  void initState() {
    super.initState();
    _event = ref.read(firestoreServiceProvider).watchDoorbellEvent(widget.eventId);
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

  Future<void> _answer({required bool coming}) async {
    final user = ref.read(authStateProvider).valueOrNull;
    final bell = _bell;
    if (user == null || bell == null) return;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    final name = profile?.displayName.isNotEmpty == true
        ? profile!.displayName
        : (user.displayName ?? 'Family member');
    final service = ref.read(firestoreServiceProvider);
    final answered = await service.answerDoorbell(
      eventId: widget.eventId,
      uid: user.uid,
      displayName: name,
      coming: coming,
    );
    if (!answered) return;
    // The answer already shows on the other phone, so don't wait for this.
    unawaited(
      service
          .sendQuickReply(
        uid: user.uid,
        toUid: bell.ringerUid,
        toName: bell.ringerName,
        groupId: bell.groupId,
        message: (coming ? QuickReply.coming : QuickReply.later).message,
      )
          .catchError((Object err) {
        // ignore: avoid_print
        print('[Doorbell] could not send the message: $err');
      }),
    );
  }

  Future<void> _coming() async {
    if (_busy || _done) return;
    setState(() => _busy = true);
    unawaited(ref.read(notificationServiceProvider).cancelDoorbellAlert());
    try {
      await _answer(coming: true);
      _close();
    } catch (err) {
      if (!mounted || _done) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(err))),
      );
      setState(() => _busy = false);
    }
  }

  void _later() {
    if (_busy || _done) return;
    // The screen closes at once, even when the answer can't be sent.
    unawaited(
      _answer(coming: false).catchError((Object err) {
        // ignore: avoid_print
        print('[Doorbell] could not answer "later": $err');
      }),
    );
    _dismiss();
  }

  /// Puts this bell away on this phone only.
  void _dismiss() {
    if (!mounted || _done) return;
    ref
        .read(dismissedDoorbellIdsProvider.notifier)
        .update((ids) => {...ids, widget.eventId});
    _close();
  }

  /// The answer, the saved bell and the timer can each ask to close, sometimes
  /// at once, and only the first may: the second would close the screen below.
  void _close() {
    if (!mounted || _done) return;
    _timeout?.cancel();
    unawaited(ref.read(notificationServiceProvider).cancelDoorbellAlert());
    setState(() => _done = true);
  }

  /// Waits while something else, such as a call, is on top of the bell.
  void _leaveWhenOnTop(BuildContext context) {
    if (!_done || _left || ModalRoute.isCurrentOf(context) != true) return;
    _left = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.canPop() ? context.pop() : context.go('/');
    });
  }

  @override
  Widget build(BuildContext context) {
    _leaveWhenOnTop(context);
    return StreamBuilder<DoorbellEventModel?>(
      stream: _event,
      builder: (context, snap) {
        final event = snap.data;
        if (event != null) {
          _bell = event;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            if (event.status != DoorbellStatus.ringing) {
              _close();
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
                  Text(
                    l10n.doorbellComingMeans,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    l10n.doorbellLaterMeans,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.answerAlsoSentAsMessage(name),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontSize: 14),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _busy || event == null ? null : _later,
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
                          onPressed: _busy || event == null ? null : _coming,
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

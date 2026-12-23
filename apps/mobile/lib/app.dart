import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/router.dart';
import 'core/theme.dart';
import 'models/call_session_model.dart';
import 'models/doorbell_event_model.dart';
import 'providers/call_provider.dart';
import 'providers/doorbell_provider.dart';
import 'services/auth_service.dart';
import 'services/firestore_service.dart';
import 'services/incoming_call_ringer.dart';
import 'services/notification_service.dart';
import 'widgets/account_paused_screen.dart';

class FamilyLineApp extends ConsumerStatefulWidget {
  const FamilyLineApp({super.key});

  @override
  ConsumerState<FamilyLineApp> createState() => _FamilyLineAppState();
}

class _FamilyLineAppState extends ConsumerState<FamilyLineApp>
    with WidgetsBindingObserver {
  ProviderSubscription<DoorbellEventModel?>? _doorbellSub;
  ProviderSubscription<AsyncValue<List<CallSessionModel>>>? _incomingCallSub;
  String? _presentedIncomingCallId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(notificationServiceProvider).init();
      _doorbellSub = ref.listenManual<DoorbellEventModel?>(
        incomingDoorbellProvider,
        (previous, next) {
          if (next == null || next.id == previous?.id) return;
          _alertIncomingDoorbell(ref, ref.read(routerProvider), next);
        },
        fireImmediately: true,
      );
      _incomingCallSub = ref.listenManual(
        incomingCallsProvider,
        (previous, next) {
          if (next.hasError) {
            // ignore: avoid_print
            print('[IncomingCalls] listener error: ${next.error}');
          }
          final calls = next.valueOrNull;
          if (calls == null || calls.isEmpty) {
            _presentedIncomingCallId = null;
            // The session left "ringing" (answered, declined, cancelled by the
            // caller, timed out): silence the phone.
            unawaited(ref.read(incomingCallRingerProvider).stop());
            ref.read(notificationServiceProvider).cancelIncomingCallAlert();
            return;
          }
          final call = calls.first;
          unawaited(
            ref
                .read(incomingCallRingerProvider)
                .startRinging(call.id, startedAt: call.startedAt),
          );
          _alertIncomingCall(call);
        },
        fireImmediately: true,
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(incomingCallRingerProvider).resumeIfRinging());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _doorbellSub?.close();
    _incomingCallSub?.close();
    super.dispose();
  }

  Future<void> _alertIncomingCall(CallSessionModel call) async {
    if (_presentedIncomingCallId == call.id) return;
    _presentedIncomingCallId = call.id;

    // Tell the caller this phone received the call so their screen can say
    // "Ringing" instead of guessing.
    unawaited(
      ref.read(firestoreServiceProvider).updateCallSession(call.id, {
        'deliveredAt': DateTime.now().millisecondsSinceEpoch,
      }).catchError((Object e) {
        // ignore: avoid_print
        print('[IncomingCalls] could not mark call ${call.id} delivered: $e');
      }),
    );

    final router = ref.read(routerProvider);
    final path = router.routerDelegate.currentConfiguration.uri.path;
    if (path == '/incoming/${call.id}' || path == '/call/${call.id}') return;

    final enabled = ref
            .read(currentUserProfileProvider)
            .valueOrNull
            ?.notificationsEnabled ??
        true;
    if (enabled) {
      // With the app in the foreground the full-screen incoming-call UI and
      // the ringer already alert the user, so the banner stays silent.
      final inForeground =
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
      await ref.read(notificationServiceProvider).showIncomingCallAlert(
            title: 'Incoming call',
            body: '${call.callerName} is calling you on FamilyLine',
            silent: inForeground,
          );
    }

    router.push('/incoming/${call.id}');
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final paused = ref.watch(
      currentUserProfileProvider.select((p) => p.valueOrNull?.isPaused ?? false),
    );

    return MaterialApp.router(
      title: 'FamilyLine',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      routerConfig: router,
      builder: (_, child) => paused
          ? AccountPausedScreen(onSignOut: () => ref.read(authServiceProvider).signOut())
          : child!,
    );
  }
}

Future<void> _alertIncomingDoorbell(
  WidgetRef ref,
  GoRouter router,
  DoorbellEventModel event,
) async {
  final enabled =
      ref.read(currentUserProfileProvider).valueOrNull?.notificationsEnabled ??
          true;
  if (enabled) {
    await ref.read(notificationServiceProvider).showDoorbellAlert(
          title: 'Doorbell',
          body: '${event.ringerName} rang the doorbell in ${event.groupName}',
        );
  }

  final path = router.routerDelegate.currentConfiguration.uri.path;
  if (path == '/doorbell/${event.id}') return;
  router.push('/doorbell/${event.id}');
}

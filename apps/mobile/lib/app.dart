import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/friendly_errors.dart';
import 'core/router.dart';
import 'core/theme.dart';
import 'l10n/l10n.dart';
import 'models/call_session_model.dart';
import 'models/doorbell_event_model.dart';
import 'providers/call_provider.dart';
import 'providers/doorbell_provider.dart';
import 'services/app_language.dart';
import 'services/auth_service.dart';
import 'services/call_permissions.dart';
import 'services/callkit_coordinator.dart';
import 'services/firestore_service.dart';
import 'services/incoming_call_ringer.dart';
import 'services/notification_service.dart';
import 'services/phone_directory.dart';
import 'services/quick_reply.dart';
import 'widgets/account_paused_screen.dart';
import 'widgets/keyboard_closer.dart';

class FamilyLineApp extends ConsumerStatefulWidget {
  const FamilyLineApp({super.key});

  @override
  ConsumerState<FamilyLineApp> createState() => _FamilyLineAppState();
}

class _FamilyLineAppState extends ConsumerState<FamilyLineApp>
    with WidgetsBindingObserver {
  ProviderSubscription<AsyncValue<DirectoryListing?>>? _listingSub;
  ProviderSubscription<String>? _languageSub;
  ProviderSubscription<AsyncValue<Object?>>? _authSub;
  ProviderSubscription<DoorbellEventModel?>? _doorbellSub;
  ProviderSubscription<DoorbellEventModel?>? _myDoorbellSub;
  ProviderSubscription<AsyncValue<List<CallSessionModel>>>? _incomingCallSub;
  String? _presentedIncomingCallId;
  String? _callToShow;
  bool _askedForMicrophone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _languageSub = ref.listenManual(appLanguageProvider, (_, __) => _redrawEverything());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(notificationServiceProvider).init();
      final callKit = ref.read(callKitCoordinatorProvider)
        ..onShowCall = _showAnsweredCall
        ..onAskReply = _askReply;
      unawaited(callKit.start());
      _authSub = ref.listenManual(
        authStateProvider,
        (_, __) => unawaited(_prepareToAnswerCalls()),
        fireImmediately: true,
      );
      _listingSub = ref.listenManual(directoryListingProvider, (_, next) {
        if (next.hasError) {
          // ignore: avoid_print
          print('[PhoneDirectory] could not list the number: ${next.error}');
        }
      });
      _doorbellSub = ref.listenManual<DoorbellEventModel?>(
        incomingDoorbellProvider,
        (previous, next) {
          if (next == null || next.id == previous?.id) return;
          _alertIncomingDoorbell(ref, ref.read(routerProvider), next);
        },
        fireImmediately: true,
      );
      _myDoorbellSub = ref.listenManual(myDoorbellProvider, _showDoorbellAnswer);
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
          _alertIncomingCall(calls.first);
        },
        fireImmediately: true,
      );
    });
  }

  /// Many screens are constant or keep their own state, so Flutter would leave
  /// them in the old language.
  void _redrawEverything() {
    void redraw(Element element) {
      element.markNeedsBuild();
      element.visitChildren(redraw);
    }

    redraw(context as Element);
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    ref.read(appLanguageProvider.notifier).followPhone(locales ?? const []);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(incomingCallRingerProvider).resumeIfRinging());
      unawaited(_prepareToAnswerCalls());
      final callId = _callToShow;
      if (callId != null) _showAnsweredCall(callId);
    }
  }

  /// Opens the screen of a call answered on the phone's ringing screen, once
  /// the app is visible.
  void _showAnsweredCall(String callId) {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != AppLifecycleState.resumed &&
        state != AppLifecycleState.inactive) {
      _callToShow = callId;
      return;
    }
    _callToShow = null;
    if (ref.read(callKitCoordinatorProvider).answeredCallId != callId) return;
    ref.read(routerProvider).go('/call/$callId?role=callee');
  }

  /// Opened from the notification that follows a declined call on an iPhone.
  Future<void> _askReply(String callId) async {
    await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
    final context =
        ref.read(routerProvider).routerDelegate.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final reply = await showModalBottomSheet<QuickReply>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.cantTalkSendAQuickReply,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            ListTile(
              leading: const Icon(Icons.directions_run),
              title: Text(l10n.coming),
              subtitle: Text(l10n.comingMeans),
              onTap: () => Navigator.pop(context, QuickReply.coming),
            ),
            ListTile(
              leading: const Icon(Icons.schedule),
              title: Text(l10n.later),
              subtitle: Text(l10n.laterMeans),
              onTap: () => Navigator.pop(context, QuickReply.later),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
    if (reply == null || !mounted) return;
    try {
      await ref.read(callKitCoordinatorProvider).sendReply(callId, reply);
    } catch (e) {
      // ignore: avoid_print
      print('[QuickReply] not sent: $e');
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(e))));
      }
    }
  }

  /// A locked phone cannot ask for the microphone, so ask before the first call
  /// that is answered there. Android also rings only if notifications are on.
  Future<void> _prepareToAnswerCalls() async {
    if (_askedForMicrophone ||
        kIsWeb ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ref.read(authStateProvider).valueOrNull == null) {
      return;
    }
    _askedForMicrophone = true;
    if (defaultTargetPlatform == TargetPlatform.android) {
      await ref.read(notificationServiceProvider).requestPermission();
    }
    await requestCallMediaPermissions(video: false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _languageSub?.close();
    _authSub?.close();
    _listingSub?.close();
    _doorbellSub?.close();
    _myDoorbellSub?.close();
    _incomingCallSub?.close();
    super.dispose();
  }

  /// Home shows the answer too, but the person who rang may be elsewhere.
  void _showDoorbellAnswer(DoorbellEventModel? previous, DoorbellEventModel? next) {
    if (next == null || next.id != previous?.id) return;
    final answer = _doorbellAnswer(next);
    if (answer == null || answer == _doorbellAnswer(previous!)) return;
    final context =
        ref.read(routerProvider).routerDelegate.navigatorKey.currentContext;
    if (context == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(answer)));
  }

  String? _doorbellAnswer(DoorbellEventModel event) {
    if (event.comingName case final name?) return l10n.isComing(name);
    if (event.laterName case final name?) return l10n.willComeLater(name);
    return null;
  }

  Future<void> _alertIncomingCall(CallSessionModel call) async {
    if (_presentedIncomingCallId == call.id) return;
    _presentedIncomingCallId = call.id;

    if (await ref.read(callKitCoordinatorProvider).ring(call)) return;
    // The call may have ended while the phone was being asked to ring.
    if (!mounted || _presentedIncomingCallId != call.id) return;
    unawaited(
      ref
          .read(incomingCallRingerProvider)
          .startRinging(call.id, startedAt: call.startedAt),
    );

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
            title: l10n.incomingCall,
            body: l10n.isCallingYouOnFamilyline(call.callerLabel),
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
      locale: localeFor(ref.watch(appLanguageProvider)),
      supportedLocales: [localeFor('en'), localeFor('fr')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
      builder: (_, child) => paused
          ? AccountPausedScreen(onSignOut: () => ref.read(authServiceProvider).signOut())
          : KeyboardCloser(child: child!),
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
          title: l10n.doorbell,
          body: l10n.rangTheDoorbellIn(event.ringerName, event.groupName),
        );
  }

  final path = router.routerDelegate.currentConfiguration.uri.path;
  if (path == '/doorbell/${event.id}') return;
  router.push('/doorbell/${event.id}');
}

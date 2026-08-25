import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/router.dart';
import 'core/theme.dart';
import 'models/doorbell_event_model.dart';
import 'providers/doorbell_provider.dart';
import 'services/auth_service.dart';
import 'services/notification_service.dart';

class FamilyLineApp extends ConsumerStatefulWidget {
  const FamilyLineApp({super.key});

  @override
  ConsumerState<FamilyLineApp> createState() => _FamilyLineAppState();
}

class _FamilyLineAppState extends ConsumerState<FamilyLineApp> {
  ProviderSubscription<DoorbellEventModel?>? _doorbellSub;

  @override
  void initState() {
    super.initState();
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
    });
  }

  @override
  void dispose() {
    _doorbellSub?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'FamilyLine',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      routerConfig: router,
    );
  }
}

Future<void> _alertIncomingDoorbell(
  WidgetRef ref,
  GoRouter router,
  DoorbellEventModel event,
) async {
  final enabled =
      ref.read(currentUserProfileProvider).valueOrNull?.notificationsEnabled ?? true;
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

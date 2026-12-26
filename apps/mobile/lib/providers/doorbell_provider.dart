import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants.dart';
import '../models/doorbell_event_model.dart';
import '../providers/groups_provider.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import 'safety_provider.dart';

final dismissedDoorbellIdsProvider = StateProvider<Set<String>>((ref) => {});

final doorbellEventsProvider = StreamProvider<List<DoorbellEventModel>>((ref) {
  final group = ref.watch(selectedGroupProvider);
  if (group == null) return Stream.value(const []);
  return ref.watch(firestoreServiceProvider).watchDoorbellEvents(group.id);
});

final incomingDoorbellProvider = Provider<DoorbellEventModel?>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  final dismissed = ref.watch(dismissedDoorbellIdsProvider);
  final blocked = ref.watch(blockedUidsProvider);
  final events = ref.watch(doorbellEventsProvider).valueOrNull ?? const [];
  if (uid == null) return null;

  final now = DateTime.now().millisecondsSinceEpoch;
  for (final event in events) {
    if (event.ringerUid == uid || blocked.contains(event.ringerUid)) continue;
    if (dismissed.contains(event.id)) continue;
    if (event.isActiveAt(now, doorbellRingTimeoutMs)) return event;
  }
  return null;
});

final myActiveDoorbellProvider = Provider<DoorbellEventModel?>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  final events = ref.watch(doorbellEventsProvider).valueOrNull ?? const [];
  if (uid == null) return null;
  final now = DateTime.now().millisecondsSinceEpoch;
  for (final event in events) {
    if (event.ringerUid != uid) continue;
    if (event.isActiveAt(now, doorbellRingTimeoutMs)) return event;
  }
  return null;
});

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants.dart';
import '../core/try_again.dart';
import '../models/doorbell_event_model.dart';
import '../providers/groups_provider.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import 'safety_provider.dart';

final dismissedDoorbellIdsProvider = StateProvider<Set<String>>((ref) => {});

/// The doorbell of one family, whether or not it is showing on Home.
final _familyDoorbellProvider =
    StreamProvider.autoDispose.family<List<DoorbellEventModel>, String>((ref, groupId) {
  tryAgainAfterError(ref);
  return ref.watch(firestoreServiceProvider).watchDoorbellEvents(groupId);
});

/// The doorbell of the family showing on Home.
final doorbellEventsProvider =
    Provider.autoDispose<AsyncValue<List<DoorbellEventModel>>>((ref) {
  final group = ref.watch(selectedGroupProvider);
  if (group == null) return const AsyncValue.data([]);
  return ref.watch(_familyDoorbellProvider(group.id));
});

final incomingDoorbellProvider = Provider.autoDispose<DoorbellEventModel?>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  final dismissed = ref.watch(dismissedDoorbellIdsProvider);
  final blocked = ref.watch(blockedUidsProvider);
  // A bell must ring in every family, not only the one showing on Home.
  final groups = ref.watch(userGroupsProvider).valueOrNull ?? const [];
  final events = [
    for (final group in groups)
      ...ref.watch(_familyDoorbellProvider(group.id)).valueOrNull ??
          const <DoorbellEventModel>[],
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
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

import 'dart:async';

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

/// The bells of all of this person's families, newest first. A bell must ring in
/// every family, not only the one showing on Home.
final _allDoorbellsProvider = Provider.autoDispose<List<DoorbellEventModel>>((ref) {
  final groups = ref.watch(userGroupsProvider).valueOrNull ?? const [];
  return [
    for (final group in groups)
      ...ref.watch(_familyDoorbellProvider(group.id)).valueOrNull ??
          const <DoorbellEventModel>[],
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
});

final incomingDoorbellProvider = Provider.autoDispose<DoorbellEventModel?>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  final dismissed = ref.watch(dismissedDoorbellIdsProvider);
  final blocked = ref.watch(blockedUidsProvider);
  final events = ref.watch(_allDoorbellsProvider);
  if (uid == null) return null;

  final now = DateTime.now().millisecondsSinceEpoch;
  for (final event in events) {
    if (event.ringerUid == uid || blocked.contains(event.ringerUid)) continue;
    if (dismissed.contains(event.id)) continue;
    if (event.isActiveAt(now, doorbellRingTimeoutMs)) return event;
  }
  return null;
});

/// The last bell this person rang, for as long as its answer is worth showing.
final myDoorbellProvider = Provider.autoDispose<DoorbellEventModel?>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  final event =
      ref.watch(_allDoorbellsProvider).where((e) => e.ringerUid == uid).firstOrNull;
  if (uid == null || event == null) return null;

  // Nothing is saved when a bell stops ringing by itself, so look again then.
  final age = DateTime.now().millisecondsSinceEpoch - event.createdAt;
  for (final end in const [doorbellRingTimeoutMs, doorbellAnswerShownMs]) {
    if (age > end) continue;
    final timer = Timer(Duration(milliseconds: end - age + 50), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
    return event;
  }
  return null;
});

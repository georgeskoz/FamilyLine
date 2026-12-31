import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants.dart';
import '../models/family_member_model.dart';
import '../providers/groups_provider.dart';
import '../services/app_language.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import 'safety_provider.dart';

final groupMembersProvider = StreamProvider<List<FamilyMemberModel>>((ref) {
  final group = ref.watch(selectedGroupProvider);
  if (group == null) return Stream.value([]);
  return ref.watch(firestoreServiceProvider).watchMembers(group.id);
});

/// The people in any one family, whether or not it is showing on Home.
final familyPeopleProvider =
    StreamProvider.autoDispose.family<List<FamilyMemberModel>, String>((ref, groupId) {
  return ref.watch(firestoreServiceProvider).watchMembers(groupId);
});

/// Everyone else in any of the families this person belongs to. A family that
/// hasn't loaded is left out until it has.
final relativesProvider = Provider.autoDispose<List<FamilyMemberModel>>((ref) {
  final selfUid = ref.watch(authStateProvider).valueOrNull?.uid;
  final groups = ref.watch(userGroupsProvider).valueOrNull ?? [];
  return [
    for (final group in groups)
      for (final member in ref.watch(familyPeopleProvider(group.id)).valueOrNull ??
          const <FamilyMemberModel>[])
        if (member.uid != selfUid) member,
  ];
});

/// The picture of a relative in any of this person's families, or nothing.
final relativePhotoProvider = Provider.autoDispose.family<String, String>((ref, uid) {
  for (final member in ref.watch(relativesProvider)) {
    if (member.uid == uid && (member.photoURL ?? '').isNotEmpty) return member.photoURL!;
  }
  return '';
});

typedef GroupedMembers = Map<String, List<FamilyMemberModel>>;

final groupedMembersProvider = Provider<GroupedMembers>((ref) {
  ref.watch(appLanguageProvider); // The headings are words.
  final members = ref.watch(groupMembersProvider).valueOrNull ?? [];
  final group = ref.watch(selectedGroupProvider);
  if (group == null) return {};
  final blocked = ref.watch(blockedUidsProvider);

  final grouped = <String, List<FamilyMemberModel>>{};
  final pending = <FamilyMemberModel>[];

  for (final member in members) {
    if (blocked.contains(member.uid)) continue;
    if (member.relationshipPending == true) {
      pending.add(member);
      continue;
    }
    final role = member.resolveRole(group.adminUid);
    String key;
    if (role == FamilyGroupRole.admin) {
      key = relationshipLabels[RelationshipCategory.admin]!;
    } else {
      key = relationshipLabels[member.relationship.category]!;
    }
    grouped.putIfAbsent(key, () => []).add(member);
  }

  for (final key in grouped.keys) {
    grouped[key]!.sort((a, b) => a.displayName.compareTo(b.displayName));
  }

  if (pending.isNotEmpty) {
    grouped[pendingAssignmentLabel] = pending
      ..sort((a, b) => a.displayName.compareTo(b.displayName));
  }

  final ordered = <String, List<FamilyMemberModel>>{};
  for (final label in relationshipLabels.values) {
    if (grouped.containsKey(label)) ordered[label] = grouped[label]!;
  }
  if (grouped.containsKey(pendingAssignmentLabel)) {
    ordered[pendingAssignmentLabel] = grouped[pendingAssignmentLabel]!;
  }
  return ordered;
});

final currentMemberInGroupProvider = Provider<FamilyMemberModel?>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  final members = ref.watch(groupMembersProvider).valueOrNull ?? [];
  if (uid == null) return null;
  for (final m in members) {
    if (m.uid == uid) return m;
  }
  return null;
});

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/connect_request_model.dart';
import '../models/family_group_model.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';

final selectedGroupIdProvider = StateProvider<String?>((ref) => null);

final userGroupsProvider = StreamProvider<List<FamilyGroupModel>>((ref) {
  final auth = ref.watch(authStateProvider);
  return auth.when(
    data: (user) {
      if (user == null) return Stream.value([]);
      return ref.watch(firestoreServiceProvider).watchGroupsForUser(user.uid);
    },
    loading: () => Stream.value([]),
    error: (_, __) => Stream.value([]),
  );
});

final selectedGroupProvider = Provider<FamilyGroupModel?>((ref) {
  final groups = ref.watch(userGroupsProvider).valueOrNull ?? [];
  final selectedId = ref.watch(selectedGroupIdProvider);
  if (groups.isEmpty) return null;
  if (selectedId != null) {
    return groups.cast<FamilyGroupModel?>().firstWhere(
          (g) => g?.id == selectedId,
          orElse: () => groups.first,
        );
  }
  return groups.first;
});

final groupsNotifierProvider =
    StateNotifierProvider<GroupsNotifier, AsyncValue<List<FamilyGroupModel>>>(
  (ref) => GroupsNotifier(ref),
);

class GroupsNotifier extends StateNotifier<AsyncValue<List<FamilyGroupModel>>> {
  GroupsNotifier(this.ref) : super(const AsyncValue.loading()) {
    ref.listen(userGroupsProvider, (_, next) {
      state = next;
      final selected = ref.read(selectedGroupIdProvider);
      final groups = next.valueOrNull;
      if (groups != null && groups.isNotEmpty && selected == null) {
        ref.read(selectedGroupIdProvider.notifier).state = groups.first.id;
      }
    });
  }

  final Ref ref;

  void selectGroup(String groupId) {
    ref.read(selectedGroupIdProvider.notifier).state = groupId;
  }
}

final incomingConnectRequestsProvider =
    StreamProvider<List<ConnectRequestModel>>((ref) {
  final group = ref.watch(selectedGroupProvider);
  final profile = ref.watch(currentUserProfileProvider).valueOrNull;
  if (group == null || profile == null || group.adminUid != profile.uid) {
    return Stream.value(const []);
  }
  return ref.watch(firestoreServiceProvider).watchConnectRequests(group.id);
});

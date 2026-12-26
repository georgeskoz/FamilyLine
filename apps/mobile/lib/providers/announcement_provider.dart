import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/announcement_model.dart';
import '../providers/groups_provider.dart';
import '../services/firestore_service.dart';
import 'safety_provider.dart';

class RankedAnnouncement {
  const RankedAnnouncement({
    required this.announcement,
    required this.isDirect,
  });

  final AnnouncementModel announcement;
  final bool isDirect;
}

final announcementFeedProvider =
    StreamProvider<List<AnnouncementModel>>((ref) {
  final group = ref.watch(selectedGroupProvider);
  if (group == null) return Stream.value(const []);
  final ids = [group.id, ...group.connectedGroupIds ?? const <String>[]];
  return ref.watch(firestoreServiceProvider).watchAnnouncementsForGroups(ids);
});

final rankedAnnouncementsProvider = Provider<List<RankedAnnouncement>>((ref) {
  final group = ref.watch(selectedGroupProvider);
  final items = ref.watch(announcementFeedProvider).valueOrNull ?? const [];
  if (group == null) return const [];
  final blocked = ref.watch(blockedUidsProvider);
  final hidden = ref.watch(hiddenContentProvider);

  final ranked = items
      .where((item) => !blocked.contains(item.authorUid) && !hidden.contains(item.id))
      .map(
        (item) => RankedAnnouncement(
          announcement: item,
          isDirect: item.groupId == group.id,
        ),
      )
      .toList();

  ranked.sort((a, b) {
    if (a.isDirect != b.isDirect) return a.isDirect ? -1 : 1;
    if (a.announcement.pinned != b.announcement.pinned) {
      return a.announcement.pinned ? -1 : 1;
    }
    return b.announcement.createdAt.compareTo(a.announcement.createdAt);
  });
  return ranked;
});

final announcementByIdProvider =
    StreamProvider.family<AnnouncementModel?, String>((ref, id) {
  if (id.isEmpty) return Stream.value(null);
  return ref.watch(firestoreServiceProvider).watchAnnouncement(id);
});

final announcementRsvpsProvider =
    StreamProvider.family<List<AnnouncementRsvp>, String>((ref, id) {
  if (id.isEmpty) return Stream.value(const []);
  return ref.watch(firestoreServiceProvider).watchAnnouncementRsvps(id);
});

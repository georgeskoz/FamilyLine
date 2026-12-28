import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/album_model.dart';
import '../providers/groups_provider.dart';
import '../services/firestore_service.dart';
import 'safety_provider.dart';

final groupAlbumsProvider = StreamProvider<List<AlbumModel>>((ref) {
  final group = ref.watch(selectedGroupProvider);
  if (group == null) return Stream.value(const []);
  return ref.watch(firestoreServiceProvider).watchAlbums(group.id);
});

final albumMediaProvider =
    StreamProvider.family<List<MediaModel>, String>((ref, albumId) {
  final blocked = ref.watch(blockedUidsProvider);
  final hidden = ref.watch(hiddenContentProvider);
  return ref.watch(firestoreServiceProvider).watchAlbumMedia(albumId).map(
        (all) => [
          for (final m in all)
            if (!blocked.contains(m.uploaderUid) && !hidden.contains(m.id)) m,
        ],
      );
});

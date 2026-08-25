import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/album_model.dart';
import '../providers/groups_provider.dart';
import '../services/firestore_service.dart';

final groupAlbumsProvider = StreamProvider<List<AlbumModel>>((ref) {
  final group = ref.watch(selectedGroupProvider);
  if (group == null) return Stream.value(const []);
  return ref.watch(firestoreServiceProvider).watchAlbums(group.id);
});

final albumMediaProvider =
    StreamProvider.family<List<MediaModel>, String>((ref, albumId) {
  return ref.watch(firestoreServiceProvider).watchAlbumMedia(albumId);
});

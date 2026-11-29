import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../models/album_model.dart';
import '../../providers/gallery_provider.dart';
import '../../providers/groups_provider.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../dashboard/widgets/group_switcher.dart';

class GalleryScreen extends ConsumerWidget {
  const GalleryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(selectedGroupProvider);
    final albumsAsync = ref.watch(groupAlbumsProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Photo Gallery'),
        actions: [
          IconButton(
            tooltip: 'New album',
            onPressed: group == null ? null : () => _createAlbum(context, ref),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          const GroupSwitcher(),
          const SizedBox(height: 16),
          if (group == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: Text('Create or join a family group to share albums.')),
            )
          else
            albumsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (err, _) => Text(
                err.toString(),
                style: const TextStyle(color: AppColors.danger),
              ),
              data: (albums) {
                if (albums.isEmpty) {
                  return Column(
                    children: [
                      const SizedBox(height: 32),
                      Icon(Icons.photo_library_outlined, size: 56, color: AppColors.primary.withValues(alpha: 0.35)),
                      const SizedBox(height: 16),
                      const Text('No albums yet. Create one to start sharing photos.'),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () => _createAlbum(context, ref),
                        child: const Text('Create First Album'),
                      ),
                    ],
                  );
                }

                return GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: albums.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 0.82,
                  ),
                  itemBuilder: (context, index) {
                    final album = albums[index];
                    final canDelete = album.createdByUid == ref.watch(authStateProvider).valueOrNull?.uid;
                    return InkWell(
                      onTap: () => context.push('/gallery/${album.id}'),
                      borderRadius: BorderRadius.circular(12),
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  album.coverUrl.isEmpty
                                      ? const ColoredBox(
                                          color: Color(0xFFF3F0EA),
                                          child: Icon(Icons.folder_open, size: 40, color: AppColors.textSecondary),
                                        )
                                      : CachedNetworkImage(
                                          imageUrl: album.coverUrl,
                                          fit: BoxFit.cover,
                                        ),
                                  if (canDelete)
                                    Positioned(
                                      top: 4,
                                      right: 4,
                                      child: IconButton(
                                        tooltip: 'Delete album',
                                        style: IconButton.styleFrom(
                                          backgroundColor: Colors.white,
                                          foregroundColor: AppColors.danger,
                                        ),
                                        onPressed: () => _deleteAlbum(context, ref, album),
                                        icon: const Icon(Icons.delete_outline),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    album.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  Text(
                                    '${album.mediaCount} ${album.mediaCount == 1 ? 'item' : 'items'}',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
        ],
      ),
    );
  }

  Future<void> _deleteAlbum(BuildContext context, WidgetRef ref, AlbumModel album) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this album?'),
        content: Text('${album.name} and its photos will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(firestoreServiceProvider).deleteAlbum(album);
    } catch (err) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _createAlbum(BuildContext context, WidgetRef ref) async {
    final group = ref.read(selectedGroupProvider);
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (group == null || profile == null) return;

    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create Album'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'e.g. Summer 2026'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            style: ElevatedButton.styleFrom(minimumSize: const Size(88, 40)),
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (name == null || name.isEmpty) return;

    try {
      final albumId = await ref.read(firestoreServiceProvider).createAlbum(
            groupId: group.id,
            name: name,
            user: profile,
          );
      if (context.mounted) context.push('/gallery/$albumId');
    } catch (err) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }
}

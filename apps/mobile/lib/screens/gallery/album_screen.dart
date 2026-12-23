import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/friendly_errors.dart';
import '../../core/theme.dart';
import '../../models/album_model.dart';
import '../../providers/gallery_provider.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/storage_service.dart';
import '../../widgets/error_notice.dart';
import '../../widgets/media_source_sheet.dart';

class AlbumScreen extends ConsumerStatefulWidget {
  const AlbumScreen({super.key, required this.albumId});

  final String albumId;

  @override
  ConsumerState<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends ConsumerState<AlbumScreen> {
  AlbumModel? _album;
  bool _loadingAlbum = true;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _loadAlbum();
  }

  Future<void> _loadAlbum() async {
    final album = await ref.read(firestoreServiceProvider).getAlbum(widget.albumId);
    if (!mounted) return;
    setState(() {
      _album = album;
      _loadingAlbum = false;
    });
  }

  Future<void> _deleteAlbum() async {
    final album = _album;
    if (album == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this album?'),
        content: Text('“${album.name}” and all its photos and videos will be gone for everyone. You can’t undo this.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep it')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: AppColors.danger)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(firestoreServiceProvider).deleteAlbum(album);
      if (mounted) context.go('/gallery');
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(err))),
      );
    }
  }

  Future<void> _upload(MediaChoice choice) async {
    final album = _album;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (album == null || profile == null) return;

    try {
      final picked = await pickFromChoice(
        choice,
        maxVideo: const Duration(minutes: 2),
      );
      if (picked == null || !mounted) return;
      final caption = await _askCaption(isVideo: picked.isVideo);
      if (caption == null || !mounted) return;

      setState(() => _uploading = true);
      final url = await ref.read(storageServiceProvider).uploadGalleryMedia(
            groupId: album.groupId,
            albumId: album.id,
            file: File(picked.file.path),
            extension: picked.extension,
          );
      await ref.read(firestoreServiceProvider).addAlbumMedia(
            album: album,
            user: profile,
            url: url,
            type: picked.isVideo ? 'video' : 'photo',
            caption: caption,
          );
      await _loadAlbum();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(err))),
      );
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  /// Returns null if the person changed their mind.
  Future<String?> _askCaption({required bool isVideo}) {
    var caption = '';
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isVideo ? 'Add this video?' : 'Add this photo?'),
        content: TextField(
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Say something about it (optional)',
          ),
          onChanged: (value) => caption = value,
          onSubmitted: (_) => Navigator.pop(ctx, caption),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, caption),
            child: const Text('Add to album'),
          ),
        ],
      ),
    );
  }

  Future<void> _add() async {
    final choice = await showMediaSourceSheet(context);
    if (choice != null && mounted) await _upload(choice);
  }

  @override
  Widget build(BuildContext context) {
    final mediaAsync = ref.watch(albumMediaProvider(widget.albumId));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(_album?.name ?? 'Album'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/gallery'),
        ),
        actions: [
          if (_album != null &&
              _album!.createdByUid == ref.watch(authStateProvider).valueOrNull?.uid)
            IconButton(
              tooltip: 'Delete album',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _deleteAlbum(),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (_loadingAlbum)
            const LinearProgressIndicator()
          else if (_album == null)
            const Text('This album is no longer available.')
          else
            ElevatedButton.icon(
              onPressed: _uploading ? null : _add,
              icon: _uploading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add_a_photo_outlined),
              label: Text(_uploading ? 'Adding…' : 'Add a photo or video'),
            ),
          const SizedBox(height: 20),
          mediaAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) => const ErrorNotice(
              'We couldn’t load these photos. Please try again in a moment.',
            ),
            data: (media) {
              if (media.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: Text(
                      'This album is empty. Add the first photo or video.',
                      textAlign: TextAlign.center,
                    )),
                );
              }

              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: media.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                itemBuilder: (context, index) {
                  final item = media[index];
                  return InkWell(
                    onTap: () => context.push('/gallery/${widget.albumId}/${item.id}'),
                    borderRadius: BorderRadius.circular(12),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (item.isVideo)
                            const ColoredBox(color: AppColors.primary)
                          else
                            CachedNetworkImage(
                              imageUrl: item.thumbnailUrl.isEmpty ? item.url : item.thumbnailUrl,
                              fit: BoxFit.cover,
                            ),
                          if (item.isVideo)
                            const Align(
                              alignment: Alignment.bottomRight,
                              child: Padding(
                                padding: EdgeInsets.all(8),
                                child: Icon(Icons.play_circle, color: Colors.white),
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
}

import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme.dart';
import '../../models/album_model.dart';
import '../../providers/gallery_provider.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/storage_service.dart';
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
  final _captionController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadAlbum();
  }

  @override
  void dispose() {
    _captionController.dispose();
    super.dispose();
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
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(firestoreServiceProvider).deleteAlbum(album);
      if (mounted) context.go('/gallery');
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.toString().replaceFirst('Exception: ', ''))),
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
            caption: _captionController.text,
          );
      _captionController.clear();
      await _loadAlbum();
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Widget _mediaButton(String label, IconData icon, MediaChoice choice, {bool filled = false}) {
    final onPressed = _uploading ? null : () => _upload(choice);
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 8)),
    );
    final child = Text(label, textAlign: TextAlign.center);
    if (filled) {
      return ElevatedButton.icon(onPressed: onPressed, icon: Icon(icon), label: child, style: style);
    }
    return OutlinedButton.icon(onPressed: onPressed, icon: Icon(icon), label: child, style: style);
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
            const Text('Album not found.')
          else ...[
            TextField(
              controller: _captionController,
              decoration: const InputDecoration(
                labelText: 'Caption for next upload (optional)',
              ),
            ),
            const SizedBox(height: 12),
            if (_uploading) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              const Text('Uploading...'),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(child: _mediaButton('Take photo', Icons.photo_camera_outlined, MediaChoice.takePhoto, filled: true)),
                const SizedBox(width: 12),
                Expanded(child: _mediaButton('Photo library', Icons.photo_library_outlined, MediaChoice.photoLibrary)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _mediaButton('Record video', Icons.videocam_outlined, MediaChoice.recordVideo, filled: true)),
                const SizedBox(width: 12),
                Expanded(child: _mediaButton('Video library', Icons.video_library_outlined, MediaChoice.videoLibrary)),
              ],
            ),
          ],
          const SizedBox(height: 20),
          mediaAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Text(err.toString(), style: const TextStyle(color: AppColors.danger)),
            data: (media) {
              if (media.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: Text('This album is empty. Upload your first photo or video.')),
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

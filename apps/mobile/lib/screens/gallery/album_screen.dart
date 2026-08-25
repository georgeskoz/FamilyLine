import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme.dart';
import '../../models/album_model.dart';
import '../../providers/gallery_provider.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/storage_service.dart';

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

  Future<void> _upload({required bool isVideo}) async {
    final album = _album;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (album == null || profile == null) return;

    final picker = ImagePicker();
    final picked = isVideo
        ? await picker.pickVideo(source: ImageSource.gallery)
        : await picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return;

    setState(() => _uploading = true);
    try {
      final url = await ref.read(storageServiceProvider).uploadGalleryMedia(
            groupId: album.groupId,
            albumId: album.id,
            file: File(picked.path),
            extension: isVideo ? 'mp4' : 'jpg',
          );
      await ref.read(firestoreServiceProvider).addAlbumMedia(
            album: album,
            user: profile,
            url: url,
            type: isVideo ? 'video' : 'photo',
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
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _uploading ? null : () => _upload(isVideo: false),
                    icon: const Icon(Icons.photo),
                    label: Text(_uploading ? 'Uploading...' : 'Photo'),
                    style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _uploading ? null : () => _upload(isVideo: true),
                    icon: const Icon(Icons.videocam),
                    label: const Text('Video'),
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                  ),
                ),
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

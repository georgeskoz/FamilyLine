import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../l10n/l10n.dart';
import '../../models/album_model.dart';
import '../../models/report_model.dart';
import '../../providers/gallery_provider.dart';
import '../../widgets/media_player_view.dart';
import '../../widgets/safety_actions.dart';

class MediaViewerScreen extends ConsumerWidget {
  const MediaViewerScreen({
    super.key,
    required this.albumId,
    required this.mediaId,
  });

  final String albumId;
  final String mediaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mediaAsync = ref.watch(albumMediaProvider(albumId));
    final items = mediaAsync.valueOrNull ?? const <MediaModel>[];
    final index = items.indexWhere((item) => item.id == mediaId);
    final item = index >= 0 ? items[index] : null;
    final prev = index > 0 ? items[index - 1] : null;
    final next = index >= 0 && index < items.length - 1 ? items[index + 1] : null;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(item?.isVideo == true ? l10n.video : l10n.photo),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/gallery/$albumId'),
        ),
        actions: [
          if (item != null)
            SafetyMenu(
              color: Colors.white,
              onDone: () => context.go('/gallery/$albumId'),
              target: ReportTarget(
                type: ReportType.media,
                id: item.id,
                personUid: item.uploaderUid,
                personName: item.uploaderName,
                groupId: item.groupId,
                text: item.caption,
                mediaUrl: item.url,
                mediaType: item.isVideo ? 'video' : 'photo',
              ),
            ),
        ],
      ),
      body: item == null
          ? Center(
              child: mediaAsync.isLoading
                  ? const CircularProgressIndicator(color: Colors.white)
                  : Text(
                      l10n.thisIsNoLongerInThe,
                      style: const TextStyle(color: Colors.white),
                    ),
            )
          : Column(
              children: [
                Expanded(
                  child: item.isVideo
                      ? MediaPlayerView(key: ValueKey(item.id), url: item.url)
                      : InteractiveViewer(
                          child: CachedNetworkImage(
                            imageUrl: item.url,
                            fit: BoxFit.contain,
                          ),
                        ),
                ),
                Container(
                  width: double.infinity,
                  color: Colors.black87,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (item.caption.isNotEmpty)
                        Text(
                          item.caption,
                          style: const TextStyle(color: Colors.white, fontSize: 16),
                        ),
                      const SizedBox(height: 8),
                      Text(
                        [
                          if (item.uploaderName.isNotEmpty) item.uploaderName,
                          if (item.uploadedAt > 0)
                            timeago.format(
                              DateTime.fromMillisecondsSinceEpoch(item.uploadedAt),
                            ),
                        ].join(' · '),
                        style: const TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: prev == null
                                  ? null
                                  : () => context.go('/gallery/$albumId/${prev.id}'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white54),
                              ),
                              child: Text(l10n.previous),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: next == null
                                  ? null
                                  : () => context.go('/gallery/$albumId/${next.id}'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: const BorderSide(color: Colors.white54),
                              ),
                              child: Text(l10n.next),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

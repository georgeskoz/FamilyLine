import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants.dart';
import '../../core/friendly_errors.dart';
import '../../core/theme.dart';
import '../../models/moment_model.dart';
import '../../providers/groups_provider.dart';
import '../../models/report_model.dart';
import '../../providers/safety_provider.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/storage_service.dart';
import '../../widgets/media_player_view.dart';
import '../../widgets/media_source_sheet.dart';
import '../../widgets/safety_actions.dart';
import 'widgets/announcement_card.dart';

class MomentsScreen extends ConsumerStatefulWidget {
  const MomentsScreen({super.key});

  @override
  ConsumerState<MomentsScreen> createState() => _MomentsScreenState();
}

class _MomentsScreenState extends ConsumerState<MomentsScreen> {
  bool _uploading = false;

  Future<void> _pickAndUpload(MediaChoice choice) async {
    final group = ref.read(selectedGroupProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    if (group == null || user == null) return;

    PickedMedia? picked;
    while (mounted) {
      try {
        picked = await pickFromChoice(
          choice,
          maxVideo: const Duration(seconds: maxMomentDurationSeconds),
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(friendlyError(e))),
          );
        }
        return;
      }
      if (picked == null) return;
      if (choice != MediaChoice.takePhoto || picked.bytes == null) break;
      final keep = await confirmCapturedPhoto(context, picked.bytes!);
      if (keep == true) break;
      if (keep == null) return;
    }
    if (picked == null || !mounted) return;

    setState(() => _uploading = true);
    try {
      final url = await ref.read(storageServiceProvider).uploadMomentMedia(
            groupId: group.id,
            uid: user.uid,
            file: File(picked.file.path),
            extension: picked.extension,
          );

      final moment = MomentModel(
        id: const Uuid().v4(),
        groupId: group.id,
        senderUid: user.uid,
        senderName: user.displayName ?? 'Member',
        type: picked.isVideo ? MomentType.video : MomentType.photo,
        url: url,
        duration: picked.durationSeconds,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
      await ref.read(firestoreServiceProvider).addMoment(moment);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(e, fallback: 'We couldn’t share that. Please try again.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _openMoment(MomentModel moment) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  SafetyMenu(
                    color: Colors.white,
                    onDone: () => Navigator.pop(ctx),
                    target: ReportTarget(
                      type: ReportType.moment,
                      id: moment.id,
                      personUid: moment.senderUid,
                      personName: moment.senderName,
                      groupId: moment.groupId,
                      mediaUrl: moment.url,
                      mediaType: moment.type.name,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    color: Colors.white,
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Expanded(
                child: moment.type == MomentType.photo
                    ? InteractiveViewer(
                        child: CachedNetworkImage(
                          imageUrl: moment.url,
                          fit: BoxFit.contain,
                        ),
                      )
                    : MediaPlayerView(
                        url: moment.url,
                        audioOnly: moment.type == MomentType.voice,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final group = ref.watch(selectedGroupProvider);
    final blocked = ref.watch(blockedUidsProvider);
    final hidden = ref.watch(hiddenContentProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Moments'),
      ),
      floatingActionButton: group == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _uploading ? null : () => _showUploadOptions(context),
              icon: _uploading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.add_a_photo),
              label: Text(_uploading ? 'Sharing…' : 'Share'),
            ),
      body: group == null
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Join or start a family on the Home screen, then share moments with them here.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : StreamBuilder<List<MomentModel>>(
              stream: ref.read(firestoreServiceProvider).watchMoments(group.id),
              builder: (context, snap) {
                final moments = [
                  for (final m in snap.data ?? const <MomentModel>[])
                    if (!blocked.contains(m.senderUid) && !hidden.contains(m.id)) m,
                ];
                return CustomScrollView(
                  slivers: [
                    const SliverPadding(
                      padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
                      sliver: SliverToBoxAdapter(child: AnnouncementFeedSection()),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                      sliver: SliverToBoxAdapter(
                        child: Text(
                          'Photos and videos',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ),
                    ),
                    if (snap.hasError)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 24, 16, 88),
                          child: Text(
                            'We couldn’t load your family’s photos. Please try again in a moment.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    else if (moments.isEmpty)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(16, 24, 16, 88),
                          child: Center(
                            child: Text(
                              'Nothing here yet. Tap Share to add the first photo.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 88),
                        sliver: SliverGrid(
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 8,
                            mainAxisSpacing: 8,
                          ),
                          delegate: SliverChildBuilderDelegate(
                            (_, i) {
                              final m = moments[i];
                              return Card(
                                clipBehavior: Clip.hardEdge,
                                child: InkWell(
                                  onTap: () => _openMoment(m),
                                  child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    if (m.type == MomentType.photo)
                                      CachedNetworkImage(
                                        imageUrl: m.url,
                                        fit: BoxFit.cover,
                                      )
                                    else
                                      Container(
                                        color: AppColors.primary.withValues(alpha: 0.1),
                                        child: Center(
                                          child: Icon(
                                            m.type == MomentType.voice
                                                ? Icons.mic
                                                : Icons.play_circle_fill,
                                            size: 48,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ),
                                    Positioned(
                                      left: 8,
                                      bottom: 8,
                                      child: Text(
                                        m.senderName,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                          shadows: [
                                            Shadow(color: Colors.black54, blurRadius: 4),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                  ),
                                ),
                              );
                            },
                            childCount: moments.length,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
    );
  }

  Future<void> _showUploadOptions(BuildContext context) async {
    final choice = await showMediaSourceSheet(context);
    if (choice != null && mounted) await _pickAndUpload(choice);
  }
}

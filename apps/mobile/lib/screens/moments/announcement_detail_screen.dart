import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../core/friendly_errors.dart';
import '../../core/theme.dart';
import '../../models/announcement_model.dart';
import '../../providers/announcement_provider.dart';
import '../../providers/groups_provider.dart';
import '../../models/report_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../widgets/safety_actions.dart';
import 'widgets/announcement_card.dart';
import 'widgets/announcement_event_rsvp.dart';

class AnnouncementDetailScreen extends ConsumerWidget {
  const AnnouncementDetailScreen({super.key, required this.announcementId});

  final String announcementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(announcementByIdProvider(announcementId));
    final group = ref.watch(selectedGroupProvider);
    final ranked = ref.watch(rankedAnnouncementsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Family news'),
        actions: [
          if (async.valueOrNull case final news?)
            SafetyMenu(
              onDone: () => context.canPop() ? context.pop() : context.go('/moments'),
              target: ReportTarget(
                type: ReportType.announcement,
                id: news.id,
                personUid: news.authorUid,
                personName: news.authorName,
                groupId: news.groupId,
                text: [news.title, news.body].where((t) => t.trim().isNotEmpty).join('\n\n'),
                mediaUrl: news.media.isEmpty ? '' : news.media.first.url,
                mediaType: news.media.isEmpty ? '' : 'photo',
              ),
            ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => const Center(
          child: Text('We couldn’t load this news. Please try again in a moment.'),
        ),
        data: (announcement) {
          if (announcement == null) {
            return const Center(child: Text('This news is no longer available.'));
          }

          final isDirect = announcement.groupId == group?.id;
          final alreadyInFeed = ranked
              .where((item) => item.isDirect)
              .any((item) => item.announcement.originId == announcement.originId);
          final canShare = !isDirect && group != null && !alreadyInFeed;
          final when = announcement.createdAt > 0
              ? timeago.format(
                  DateTime.fromMillisecondsSinceEpoch(announcement.createdAt),
                )
              : '';

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.announcementFill,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.announcementBorder, width: 1.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          announcementCategoryIcon(announcement.category),
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          announcementBadgeLabel(announcement),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                        const Spacer(),
                        Icon(
                          announcement.isPublic ? Icons.public : Icons.push_pin,
                          color: AppColors.announcementBorder,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      announcement.title,
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      [
                        announcement.authorName,
                        isDirect ? 'Your family' : announcement.groupName,
                        if (announcement.isPublic) 'Public',
                        if (when.isNotEmpty) when,
                      ].join(' · '),
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                    if (announcement.isSharedCopy) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Shared from ${announcement.sharedFromGroupName}',
                        style: const TextStyle(
                          color: AppColors.announcementBorder,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (announcement.body.trim().isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(announcement.body, style: const TextStyle(height: 1.4, fontSize: 16)),
                    ],
                    AnnouncementEventDetailsView(announcement: announcement),
                  ],
                ),
              ),
              if (!ref.watch(isFromOtherFamilyProvider(announcement.groupId)))
                AnnouncementRsvpSection(announcement: announcement),
              if (announcement.media.isNotEmpty) ...[
                const SizedBox(height: 16),
                for (final media in announcement.media) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      children: [
                        CachedNetworkImage(
                          imageUrl: media.url,
                          fit: BoxFit.cover,
                          width: double.infinity,
                        ),
                        if (media.isFlyer)
                          Positioned(
                            left: 12,
                            top: 12,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.9),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'Card',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
              if (canShare) ...[
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  onPressed: () => _share(context, ref, announcement),
                  icon: const Icon(Icons.ios_share),
                  label: const Text('Share to my family feed'),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _share(
    BuildContext context,
    WidgetRef ref,
    AnnouncementModel announcement,
  ) async {
    final group = ref.read(selectedGroupProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (group == null || user == null) return;

    try {
      await ref.read(firestoreServiceProvider).shareAnnouncement(
            source: announcement,
            intoGroup: group,
            uid: user.uid,
            displayName: profile?.displayName.isNotEmpty == true
                ? profile!.displayName
                : (user.displayName ?? 'Family member'),
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Shared to your family feed.')),
        );
        context.pop();
      }
    } catch (err) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(err, fallback: 'We couldn’t share that. Please try again.'))),
        );
      }
    }
  }
}

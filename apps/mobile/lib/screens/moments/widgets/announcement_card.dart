import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../../core/friendly_errors.dart';
import '../../../core/theme.dart';
import '../../../models/announcement_model.dart';
import '../../../providers/announcement_provider.dart';
import '../../../providers/groups_provider.dart';
import '../../../services/auth_service.dart';
import '../../../services/firestore_service.dart';

IconData announcementCategoryIcon(AnnouncementCategory category) {
  switch (category) {
    case AnnouncementCategory.birth:
      return Icons.child_care;
    case AnnouncementCategory.wedding:
      return Icons.favorite;
    case AnnouncementCategory.passing:
      return Icons.local_florist;
    case AnnouncementCategory.celebration:
      return Icons.celebration;
    case AnnouncementCategory.other:
      return Icons.campaign;
    case AnnouncementCategory.custom:
      return Icons.edit_note;
  }
}

class AnnouncementCard extends ConsumerWidget {
  const AnnouncementCard({
    super.key,
    required this.item,
    this.compact = false,
  });

  final RankedAnnouncement item;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final announcement = item.announcement;
    final group = ref.watch(selectedGroupProvider);
    final alreadyInFeed = (ref.watch(rankedAnnouncementsProvider))
        .where((entry) => entry.isDirect)
        .any((entry) => entry.announcement.originId == announcement.originId);
    final isPublicNews = ref.watch(isFromOtherFamilyProvider(announcement.groupId));
    final canShare = !item.isDirect && group != null && !alreadyInFeed;
    final when = announcement.createdAt > 0
        ? timeago.format(DateTime.fromMillisecondsSinceEpoch(announcement.createdAt))
        : '';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => context.push('/moments/announcement/${announcement.id}'),
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          decoration: BoxDecoration(
            color: AppColors.announcementFill,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.announcementBorder, width: 1.5),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            announcementCategoryIcon(announcement.category),
                            size: 14,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            announcementBadgeLabel(announcement),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      announcement.isPublic ? Icons.public : Icons.push_pin,
                      size: 16,
                      color: AppColors.announcementBorder,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      item.isDirect
                          ? (announcement.isPublic ? 'Your family · Public' : 'Your family')
                          : isPublicNews
                              ? 'Public'
                              : 'Linked family',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: item.isDirect
                            ? AppColors.primary
                            : AppColors.announcementBorder,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  announcement.title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                ),
                if (announcement.eventDetails?.honoreeNames?.trim().isNotEmpty == true) ...[
                  const SizedBox(height: 4),
                  Text(
                    announcement.eventDetails!.honoreeNames!.trim(),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
                if (announcement.eventDetails != null) ...[
                  Builder(
                    builder: (_) {
                      final d = announcement.eventDetails!;
                      final date = formatAnnouncementDate(d.eventDateMs);
                      final place = d.ceremonyLocation?.trim().isNotEmpty == true
                          ? d.ceremonyLocation!.trim()
                          : d.locationName?.trim();
                      final bits = [
                        if (date.isNotEmpty) date,
                        if (d.eventTimeText?.trim().isNotEmpty == true)
                          d.eventTimeText!.trim(),
                        if (place != null && place.isNotEmpty) place,
                      ];
                      if (bits.isEmpty) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          bits.join(' · '),
                          style: const TextStyle(fontSize: 13, color: AppColors.primary),
                        ),
                      );
                    },
                  ),
                ],
                if (announcement.eventDetails?.rsvpEnabled == true && !isPublicNews) ...[
                  const SizedBox(height: 6),
                  const Text(
                    'Are you coming? Tap to answer',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.announcementBorder,
                    ),
                  ),
                ],
                if (announcement.body.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    announcement.body,
                    maxLines: compact ? 3 : 6,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(height: 1.35),
                  ),
                ],
                if (announcement.media.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 88,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: announcement.media.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, index) {
                        final media = announcement.media[index];
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Stack(
                            children: [
                              CachedNetworkImage(
                                imageUrl: media.url,
                                width: 88,
                                height: 88,
                                fit: BoxFit.cover,
                              ),
                              if (media.isFlyer)
                                const Positioned(
                                  right: 4,
                                  top: 4,
                                  child: _FlyerBadge(),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  [
                    announcement.authorName,
                    announcement.isSharedCopy
                        ? 'shared from ${announcement.sharedFromGroupName}'
                        : announcement.groupName,
                    if (when.isNotEmpty) when,
                  ].where((part) => part.trim().isNotEmpty).join(' · '),
                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                ),
                if (canShare) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => _share(context, ref, announcement),
                      icon: const Icon(Icons.ios_share, size: 18),
                      label: const Text('Share to my family'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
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
          const SnackBar(content: Text('Shared with your family.')),
        );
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

class _FlyerBadge extends StatelessWidget {
  const _FlyerBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Text(
        'Card',
        style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class AnnouncementFeedSection extends ConsumerWidget {
  const AnnouncementFeedSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feedAsync = ref.watch(announcementFeedProvider);
    final ranked = ref.watch(rankedAnnouncementsProvider);
    final direct = ranked.where((item) => item.isDirect).toList();
    final connected = ranked.where((item) => !item.isDirect).toList();
    final public = ref.watch(publicNewsProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.push_pin, color: AppColors.announcementBorder),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Family news',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
              ),
            ),
            TextButton.icon(
              onPressed: () => context.push('/moments/new-announcement'),
              icon: const Icon(Icons.campaign_outlined),
              label: const Text('Add news'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        feedAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (_, __) => const Text(
            'We couldn’t load the news. Please try again in a moment.',
            style: TextStyle(color: AppColors.dangerText),
          ),
          data: (_) {
            if (ranked.isEmpty) {
              return Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.announcementFill,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.announcementBorder.withValues(alpha: 0.5)),
                ),
                child: const Text(
                  'No news yet. Share a birthday, a wedding, a new baby or anything the family should know.',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (direct.isNotEmpty) ...[
                  const _SectionLabel(text: 'Your family'),
                  for (final item in direct) ...[
                    AnnouncementCard(item: item, compact: true),
                    const SizedBox(height: 10),
                  ],
                ],
                if (connected.isNotEmpty) ...[
                  const _SectionLabel(text: 'Linked families'),
                  for (final item in connected) ...[
                    AnnouncementCard(item: item, compact: true),
                    const SizedBox(height: 10),
                  ],
                ],
              ],
            );
          },
        ),
        if (public.isNotEmpty) ...[
          const SizedBox(height: 8),
          const _SectionLabel(text: 'News from other families'),
          for (final news in public.take(3)) ...[
            AnnouncementCard(
              item: RankedAnnouncement(announcement: news, isDirect: false),
              compact: true,
            ),
            const SizedBox(height: 10),
          ],
          if (public.length > 3)
            TextButton(
              onPressed: () => context.push('/moments/public-news'),
              child: const Text('See more public news'),
            ),
        ],
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
          color: AppColors.announcementBorder,
        ),
      ),
    );
  }
}

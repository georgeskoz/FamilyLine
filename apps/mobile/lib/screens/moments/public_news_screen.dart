import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../providers/announcement_provider.dart';
import 'widgets/announcement_card.dart';

/// News that other families shared with everyone on FamilyLine.
class PublicNewsScreen extends ConsumerWidget {
  const PublicNewsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final news = ref.watch(publicNewsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.newsFromOtherFamilies)),
      body: news.isEmpty
          ? Center(child: Text(l10n.noPublicNewsRightNow))
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: news.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) => AnnouncementCard(
                item: RankedAnnouncement(announcement: news[i], isDirect: false),
                compact: true,
              ),
            ),
    );
  }
}

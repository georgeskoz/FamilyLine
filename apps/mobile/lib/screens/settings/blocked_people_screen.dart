import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../services/auth_service.dart';
import '../../widgets/safety_actions.dart';

class BlockedPeopleScreen extends ConsumerWidget {
  const BlockedPeopleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentUserProfileProvider).valueOrNull;
    final blocked = (profile?.blockedPeople.entries.toList() ?? [])
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));

    return Scaffold(
      appBar: AppBar(title: Text(l10n.peopleYouveBlocked)),
      body: blocked.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  l10n.youHaventBlockedAnyoneToBlock,
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Column(
                    children: [
                      for (final MapEntry(key: uid, value: name) in blocked)
                        ListTile(
                          title: Text(name),
                          trailing: TextButton(
                            onPressed: () => unblockPerson(context, uid, name),
                            child: Text(l10n.unblock, semanticsLabel: l10n.unblockName(name)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

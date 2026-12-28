import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
      appBar: AppBar(title: const Text('People you’ve blocked')),
      body: blocked.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'You haven’t blocked anyone. To block someone, open your chat with them '
                  'and tap the three dots.',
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
                            child: Text('Unblock', semanticsLabel: 'Unblock $name'),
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

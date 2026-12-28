import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../providers/contacts_provider.dart';
import '../../services/phone_contacts.dart';
import 'contact_sheet.dart';

/// The phone's own contact list, to call, message or invite from.
class ContactsTab extends ConsumerStatefulWidget {
  const ContactsTab({super.key, required this.query});

  final String query;

  @override
  ConsumerState<ContactsTab> createState() => _ContactsTabState();
}

class _ContactsTabState extends ConsumerState<ContactsTab> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // They may have added someone, or changed the setting, while away.
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.invalidate(phoneContactsProvider),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _ask() async {
    try {
      await ref.read(phoneBookProvider).askForAccess();
    } finally {
      if (mounted) ref.invalidate(phoneContactsProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ref.watch(phoneContactsProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => _Notice(
            text: 'We couldn’t open your contacts. You can still use the keypad.',
            button: 'Try again',
            onPressed: () => ref.invalidate(phoneContactsProvider),
          ),
          data: (contacts) => switch (contacts.access) {
            ContactsAccess.notAsked => _Notice(
                text: 'See the people saved on your phone here, so you can call, message or '
                    'invite them. Your contacts stay on your phone.',
                button: 'Continue',
                onPressed: _ask,
              ),
            ContactsAccess.denied => _Notice(
                text: 'FamilyLine can’t see your contacts. To show them here, open Settings '
                    'and turn on Contacts.',
                button: 'Open Settings',
                onPressed: () => ref.read(phoneBookProvider).openSettings(),
              ),
            _ => _list(onlySome: contacts.access == ContactsAccess.some),
          },
        );
  }

  Widget _list({required bool onlySome}) {
    final entries = _matching(ref.watch(contactEntriesProvider), widget.query);
    return CustomScrollView(
      slivers: [
        if (onlySome)
          SliverToBoxAdapter(
            child: _Notice(
              text: 'You’re seeing only the contacts you chose to share.',
              button: 'Show more in Settings',
              onPressed: () => ref.read(phoneBookProvider).openSettings(),
            ),
          ),
        if (entries.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                widget.query.isEmpty
                    ? 'There’s no one with a phone number in your contacts.'
                    : 'No contacts match “${widget.query}”.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.only(bottom: 96),
          sliver: SliverList.builder(
            itemCount: entries.length,
            itemBuilder: (context, index) {
              final (:contact, :relative) = entries[index];
              return ListTile(
                minTileHeight: 64,
                leading: CircleAvatar(
                  radius: 22,
                  backgroundColor: AppColors.accent.withValues(alpha: 0.3),
                  child: contact.name.isEmpty
                      ? const Icon(Icons.person, color: AppColors.primary)
                      : Text(
                          initialsFromName(contact.name),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                ),
                title: Text(
                  contact.label,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
                ),
                subtitle: relative != null
                    ? const Text(
                        'On FamilyLine',
                        style: TextStyle(
                          color: AppColors.voiceCallText,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    : contact.name.isEmpty
                        ? null
                        : Text(contact.numbers.first),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showContactSheet(context, contact, relative),
              );
            },
          ),
        ),
      ],
    );
  }
}

List<ContactEntry> _matching(List<ContactEntry> entries, String query) {
  if (query.isEmpty) return entries;
  final name = query.toLowerCase();
  final digits = query.replaceAll(RegExp(r'\D'), '');
  return [
    for (final entry in entries)
      if (entry.contact.name.toLowerCase().contains(name) ||
          (digits.length >= 3 &&
              entry.contact.numbers
                  .any((n) => n.replaceAll(RegExp(r'\D'), '').contains(digits))))
        entry,
  ];
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.button, required this.onPressed});

  final String text;
  final String button;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      child: Column(
        children: [
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 16),
          ElevatedButton(onPressed: onPressed, child: Text(button)),
        ],
      ),
    );
  }
}

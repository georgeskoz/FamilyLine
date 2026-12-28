import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/family_member_model.dart';
import '../services/phone_contacts.dart';
import 'members_provider.dart';

class PhoneContacts {
  const PhoneContacts({required this.access, this.people = const []});

  final ContactsAccess access;
  final List<PhoneContact> people;
}

/// The phone's contact list, if FamilyLine may show it. Never asks.
final phoneContactsProvider = FutureProvider.autoDispose<PhoneContacts>((ref) async {
  final book = ref.watch(phoneBookProvider);
  final access = await book.access();
  if (!access.canRead) return PhoneContacts(access: access);
  final people = [...await book.people()]
    ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  return PhoneContacts(access: access, people: people);
});

typedef ContactEntry = ({PhoneContact contact, FamilyMemberModel? relative});

/// Each contact, with the relative they are on FamilyLine if any.
final contactEntriesProvider = Provider.autoDispose<List<ContactEntry>>((ref) {
  final people = ref.watch(phoneContactsProvider).valueOrNull?.people ?? const [];
  final relatives = ref
      .watch(relativesProvider)
      .where((relative) => (relative.phone ?? '').isNotEmpty)
      .toList();
  return [
    for (final contact in people)
      (contact: contact, relative: findRelative(contact, relatives)),
  ];
});

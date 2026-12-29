import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';

import '../core/constants.dart';
import 'auth_service.dart';
import 'firestore_service.dart';

/// Someone found by their phone number, whether or not they are family.
class DirectoryPerson {
  const DirectoryPerson({required this.uid, required this.displayName, required this.number});

  final String uid;

  /// The name they gave themselves. Nobody has checked it.
  final String displayName;

  /// With its country code, such as +15145550142.
  final String number;
}

/// Whether people outside the family can find the signed-in person.
enum DirectoryListing {
  /// They saved no number.
  noNumber,

  /// Their number is not complete, or its country could not be worked out.
  unclearNumber,

  /// Children are only reachable by their family.
  minor,

  /// Someone else already uses this number on FamilyLine.
  taken,
  listed,
}

/// [number] with its country code, or null if it is not a complete phone
/// number. [country] is where a number without a country code is dialled from.
String? fullPhoneNumber(String number, {required String country}) {
  if (number.contains(RegExp('[*#]'))) return null;
  try {
    final parsed = PhoneNumber.parse(
      number.replaceAll('(0)', ''),
      callerCountry: IsoCode.values.asNameMap()[country],
    );
    if (parsed.isValid()) return parsed.international;
    // Countries that share a code, such as the US and Canada, call each other
    // without it, so the number may be valid in one of the others.
    final code = parsed.countryCode;
    for (final full in ['+$code${parsed.nsn}', if (parsed.nsn.startsWith(code)) '+${parsed.nsn}']) {
      final neighbour = PhoneNumber.parse(full);
      if (neighbour.isValid()) return neighbour.international;
    }
    return null;
  } on PhoneNumberException {
    return null;
  }
}

/// The country of the person's own number if it says so, else the region their
/// phone is set to.
String homeCountry(String ownNumber) {
  if (ownNumber.trim().startsWith('+')) {
    try {
      return PhoneNumber.parse(ownNumber).isoCode.name;
    } on PhoneNumberException {
      // Use the phone's region.
    }
  }
  return PlatformDispatcher.instance.locale.countryCode ?? '';
}

/// Lists the signed-in person under their number so that any adult who knows
/// it can call them, and keeps that in step with their profile. The app
/// watches this for as long as it runs.
final directoryListingProvider = FutureProvider<DirectoryListing?>((ref) async {
  final me = ref.watch(currentUserProfileProvider.select((profile) {
    final user = profile.valueOrNull;
    return user == null
        ? null
        : (name: user.displayName, phone: user.phone, isMinor: isUserMinor(user));
  }));
  if (me == null) return null;
  final profile = ref.read(currentUserProfileProvider).requireValue!;
  final number =
      me.isMinor ? null : fullPhoneNumber(me.phone, country: homeCountry(me.phone));

  final listed = await ref.read(firestoreServiceProvider).listPhoneNumber(profile, number);
  if (me.phone.trim().isEmpty) return DirectoryListing.noNumber;
  if (me.isMinor) return DirectoryListing.minor;
  if (number == null) return DirectoryListing.unclearNumber;
  return listed ? DirectoryListing.listed : DirectoryListing.taken;
});

enum LookupResult {
  found,
  notFound,

  /// Not a whole phone number, so nothing was looked up.
  incomplete,

  /// The signed-in person is a child, who can't look up strangers.
  familyOnly,
}

typedef NumberLookup = ({LookupResult result, DirectoryPerson? person});

/// Who uses a phone number on FamilyLine. An error means it couldn't be
/// checked, which must not be shown as "not on FamilyLine". Only a complete number is
/// looked up, and only the one asked about: never the whole contact list.
final numberLookupProvider =
    FutureProvider.autoDispose.family<NumberLookup, String>((ref, number) async {
  final me = ref.watch(currentUserProfileProvider.select((profile) {
    final user = profile.valueOrNull;
    return user == null ? null : (phone: user.phone, isMinor: isUserMinor(user));
  }));
  if (me == null) throw StateError('The profile has not loaded');
  final full = fullPhoneNumber(number, country: homeCountry(me.phone));
  if (full == null) return (result: LookupResult.incomplete, person: null);
  if (me.isMinor) return (result: LookupResult.familyOnly, person: null);
  final person = await ref
      .read(firestoreServiceProvider)
      .findByPhoneNumber(full)
      .timeout(const Duration(seconds: 6));
  return (result: person == null ? LookupResult.notFound : LookupResult.found, person: person);
});

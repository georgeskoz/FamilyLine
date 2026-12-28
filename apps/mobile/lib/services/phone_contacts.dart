import 'package:flutter/foundation.dart';
import 'package:flutter_contacts/flutter_contacts.dart' as fc;
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/family_member_model.dart';

/// One person from the phone's contact list.
class PhoneContact {
  const PhoneContact({required this.name, required this.numbers});

  final String name;
  final List<String> numbers;

  /// Their name, or their number if they were saved without one.
  String get label => name.isNotEmpty ? name : (numbers.firstOrNull ?? '');
}

/// Opens the phone's own contact list and returns the person chosen, or null
/// if it was closed. The system shows the list, so FamilyLine only ever sees
/// the one person chosen and needs no permission to read the others.
typedef PickPhoneContact = Future<PhoneContact?> Function();

final pickPhoneContactProvider = Provider<PickPhoneContact>((ref) {
  return () async {
    final contact = await FlutterNativeContactPicker().selectContact();
    if (contact == null) return null;
    return PhoneContact(
      name: (contact.fullName ?? '').trim(),
      numbers: contact.phoneNumbers ?? const [],
    );
  };
});

/// Digits without the "00" or "0" people put in front, which differ between a
/// number saved for calling at home and one saved for calling from abroad.
String _significantDigits(String number) =>
    number.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+'), '');

/// Whether two numbers reach the same phone, even if only one of them has its
/// country code. Seven digits is the shortest local part in common use.
bool isSamePhone(String a, String b) {
  // "+44 (0)20…" is a common way to write a number that has both forms.
  final x = _significantDigits(a.replaceAll('(0)', ''));
  final y = _significantDigits(b.replaceAll('(0)', ''));
  if (x.length < 7 || y.length < 7) return false;
  if (x == y) return true;
  // Two numbers that both name their country must match in full.
  if (_hasCountryCode(a) && _hasCountryCode(b)) return false;
  return x.endsWith(y) || y.endsWith(x);
}

bool _hasCountryCode(String number) {
  final trimmed = number.trim();
  return trimmed.startsWith('+') || trimmed.startsWith('00');
}

/// The relative this contact already is on FamilyLine, if any.
FamilyMemberModel? findRelative(
  PhoneContact contact,
  Iterable<FamilyMemberModel> relatives,
) {
  for (final relative in relatives) {
    final phone = relative.phone ?? '';
    if (contact.numbers.any((number) => isSamePhone(number, phone))) {
      return relative;
    }
  }
  return null;
}

/// Opens the Messages app with [message] typed and, if given, [number] filled
/// in. iPhone and Android expect a different character before the message.
Uri textMessageUri(String message, {String number = ''}) {
  final to = number.replaceAll(RegExp(r'[^\d+]'), '');
  if (message.isEmpty) return Uri.parse('sms:$to');
  final separator = defaultTargetPlatform == TargetPlatform.iOS ? '&' : '?';
  return Uri.parse('sms:$to${separator}body=${Uri.encodeComponent(message)}');
}

/// Whether iPhone lets FamilyLine show the contact list.
enum ContactsAccess {
  notAsked,
  denied,

  /// Only the contacts the person ticked (iOS 18 and later).
  some,
  all;

  bool get canRead => this == some || this == all;
}

/// The phone's whole contact list. It is read when needed and only ever held
/// in memory: never saved by FamilyLine and never sent anywhere.
abstract class PhoneBook {
  Future<ContactsAccess> access();
  Future<ContactsAccess> askForAccess();
  Future<void> openSettings();

  /// Everyone who has a phone number.
  Future<List<PhoneContact>> people();
}

class DevicePhoneBook implements PhoneBook {
  const DevicePhoneBook();

  static ContactsAccess _toAccess(fc.PermissionStatus status) => switch (status) {
        fc.PermissionStatus.granted => ContactsAccess.all,
        fc.PermissionStatus.limited => ContactsAccess.some,
        fc.PermissionStatus.denied ||
        fc.PermissionStatus.notDetermined =>
          ContactsAccess.notAsked,
        fc.PermissionStatus.permanentlyDenied ||
        fc.PermissionStatus.restricted =>
          ContactsAccess.denied,
      };

  @override
  Future<ContactsAccess> access() async =>
      _toAccess(await fc.FlutterContacts.permissions.check(fc.PermissionType.read));

  @override
  Future<ContactsAccess> askForAccess() async =>
      _toAccess(await fc.FlutterContacts.permissions.request(fc.PermissionType.read));

  @override
  Future<void> openSettings() => fc.FlutterContacts.permissions.openSettings();

  @override
  Future<List<PhoneContact>> people() async {
    final contacts = await fc.FlutterContacts.getAll(
      properties: {fc.ContactProperty.phone},
    );
    return [
      for (final contact in contacts)
        if (contact.phones.isNotEmpty)
          PhoneContact(
            name: (contact.displayName ?? '').trim(),
            numbers: {for (final phone in contact.phones) phone.number}.toList(),
          ),
    ];
  }
}

final phoneBookProvider = Provider<PhoneBook>((ref) => const DevicePhoneBook());

/// Opens the Phone or Messages app. False if the phone has no app for it.
final openUriProvider = Provider<Future<bool> Function(Uri)>(
  (ref) => (uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  },
);

/// A normal phone call, made by the Phone app.
Uri phoneCallUri(String number) =>
    Uri(scheme: 'tel', path: number.replaceAll(RegExp(r'[^\d+*#]'), ''));

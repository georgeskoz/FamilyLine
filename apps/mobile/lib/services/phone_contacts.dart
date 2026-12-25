import 'package:flutter/foundation.dart';
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/family_member_model.dart';

/// One person chosen from the phone's contact list.
class PhoneContact {
  const PhoneContact({required this.name, required this.numbers});

  final String name;
  final List<String> numbers;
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
  final separator = defaultTargetPlatform == TargetPlatform.iOS ? '&' : '?';
  return Uri.parse('sms:$to${separator}body=${Uri.encodeComponent(message)}');
}

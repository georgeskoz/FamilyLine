import 'package:firebase_auth/firebase_auth.dart';

import '../l10n/l10n.dart';

/// An error whose [message] was written for the person using the app.
abstract interface class FriendlyException implements Exception {
  String get message;
}

String get _offlineMessage =>
    l10n.weCantReachFamilylineRightNow;

Map<String, String> get _authMessages => {
  'invalid-email': l10n.thatEmailAddressDoesntLookRight,
  'invalid-credential': l10n.thatEmailAndPasswordDontMatch,
  'wrong-password': l10n.thatEmailAndPasswordDontMatch,
  'user-not-found': l10n.thatEmailAndPasswordDontMatch,
  'user-disabled': l10n.thisAccountHasBeenTurnedOff,
  'email-already-in-use': l10n.thereIsAlreadyAnAccountWith,
  'weak-password': l10n.pleaseChooseALongerPassword,
  'password-does-not-meet-requirements': l10n.pleaseChooseALongerPassword,
  'too-many-requests': l10n.tooManyTriesPleaseWaitA,
  'invalid-phone-number':
      l10n.thatPhoneNumberDoesntLookRight,
  'missing-phone-number': l10n.pleaseEnterYourPhoneNumber,
  'invalid-verification-code': l10n.thatCodeIsntRightCheckThe,
  'session-expired': l10n.thatCodeHasExpiredPleaseAsk,
};

/// Turns any error into one plain sentence a family member can act on.
///
/// Messages FamilyLine wrote itself (`Exception('Please add a title')`) are
/// kept. Technical errors become [fallback].
String friendlyError(
  Object error, {
  String? fallback,
}) {
  fallback ??= l10n.somethingWentWrongPleaseTryAgain;
  if (error is FriendlyException) return error.message;
  if (error is FirebaseException) {
    switch (error.code) {
      case 'network-request-failed':
      case 'unavailable':
      case 'deadline-exceeded':
        return _offlineMessage;
    }
    if (error is FirebaseAuthException) {
      return _authMessages[error.code] ?? fallback;
    }
    return fallback;
  }

  const prefix = 'Exception: ';
  final text = error.toString();
  if (text.startsWith(prefix)) return text.substring(prefix.length);
  return fallback;
}

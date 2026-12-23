import 'package:firebase_auth/firebase_auth.dart';

/// An error whose [message] was written for the person using the app.
abstract interface class FriendlyException implements Exception {
  String get message;
}

const _offlineMessage =
    'We can’t reach FamilyLine right now. Check your internet connection and try again.';

const _authMessages = {
  'invalid-email': 'That email address doesn’t look right. Please check it.',
  'invalid-credential': 'That email and password don’t match. Please try again.',
  'wrong-password': 'That email and password don’t match. Please try again.',
  'user-not-found': 'That email and password don’t match. Please try again.',
  'user-disabled': 'This account has been turned off. Please ask your family admin for help.',
  'email-already-in-use': 'There is already an account with this email. Try signing in instead.',
  'weak-password': 'Please choose a longer password.',
  'password-does-not-meet-requirements': 'Please choose a longer password.',
  'too-many-requests': 'Too many tries. Please wait a few minutes and try again.',
  'invalid-phone-number':
      'That phone number doesn’t look right. Start with + and your country code.',
  'missing-phone-number': 'Please enter your phone number.',
  'invalid-verification-code': 'That code isn’t right. Check the text message and try again.',
  'session-expired': 'That code has expired. Please ask for a new one.',
};

/// Turns any error into one plain sentence a family member can act on.
///
/// Messages FamilyLine wrote itself (`Exception('Please add a title')`) are
/// kept. Technical errors become [fallback].
String friendlyError(
  Object error, {
  String fallback = 'Something went wrong. Please try again.',
}) {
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

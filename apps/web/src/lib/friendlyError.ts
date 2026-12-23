const OFFLINE =
  'We can’t reach FamilyLine right now. Check your internet connection and try again.';
const NO_MATCH = 'That email and password don’t match. Please try again.';

const MESSAGES: Record<string, string> = {
  'auth/invalid-email': 'That email address doesn’t look right. Please check it.',
  'auth/invalid-credential': NO_MATCH,
  'auth/wrong-password': NO_MATCH,
  'auth/user-not-found': NO_MATCH,
  'auth/user-disabled':
    'This account has been turned off. Please ask your family admin for help.',
  'auth/email-already-in-use':
    'There is already an account with this email. Try signing in instead.',
  'auth/weak-password': 'Please choose a longer password.',
  'auth/password-does-not-meet-requirements': 'Please choose a longer password.',
  'auth/too-many-requests': 'Too many tries. Please wait a few minutes and try again.',
  'auth/invalid-phone-number':
    'That phone number doesn’t look right. Start with + and your country code.',
  'auth/missing-phone-number': 'Please enter your phone number.',
  'auth/invalid-verification-code':
    'That code isn’t right. Check the text message and try again.',
  'auth/code-expired': 'That code has expired. Please ask for a new one.',
  'auth/network-request-failed': OFFLINE,
  unavailable: OFFLINE,
};

/**
 * Turns any error into one plain sentence a family member can act on.
 * Messages FamilyLine wrote itself are kept; technical ones become `fallback`.
 */
export function friendlyError(
  error: unknown,
  fallback = 'Something went wrong. Please try again.'
): string {
  const code = (error as { code?: unknown } | null)?.code;
  if (typeof code === 'string') return MESSAGES[code] ?? fallback;
  if (error instanceof Error && error.constructor === Error && error.message) {
    return error.message;
  }
  return fallback;
}

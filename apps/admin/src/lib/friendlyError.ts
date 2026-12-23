const OFFLINE =
  'We can’t reach FamilyLine right now. Check your internet connection and try again.';
const NO_MATCH = 'That email or password isn’t right. Please try again.';

const MESSAGES: Record<string, string> = {
  'auth/invalid-email': 'That email address doesn’t look right. Please check it.',
  'auth/invalid-credential': NO_MATCH,
  'auth/wrong-password': NO_MATCH,
  'auth/user-not-found': NO_MATCH,
  'auth/user-disabled': 'This account has been turned off.',
  'auth/email-already-in-use': 'Someone already has an account with this email.',
  'auth/weak-password': 'Please choose a password with at least 6 characters.',
  'auth/too-many-requests': 'Too many tries. Please wait a few minutes and try again.',
  'auth/network-request-failed': OFFLINE,
  unavailable: OFFLINE,
};

/** One plain sentence for any error. Messages we wrote ourselves are kept. */
export function friendlyError(
  error: unknown,
  fallback = 'Something went wrong. Please try again.'
): string {
  const code = (error as { code?: unknown } | null)?.code;
  if (typeof code === 'string') return MESSAGES[code] ?? fallback;
  if (error instanceof Error && error.constructor === Error && error.message) return error.message;
  return fallback;
}

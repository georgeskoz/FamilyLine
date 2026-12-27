/** Google refuses these tokens for good, so they should be deleted. */
const DEAD_TOKEN_CODES = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
]);

/**
 * Wakes the Android app through Firebase Cloud Messaging. The message carries
 * data only: with a notification in it, Android would show that by itself and
 * the app could not ring.
 *
 * @param messaging Firebase Admin's messaging service
 */
export async function sendAndroidPush({ token, payload, expiresAtMs, messaging, now = Date.now }) {
  try {
    await messaging.send({
      token,
      data: Object.fromEntries(Object.entries(payload).map(([key, value]) => [key, String(value)])),
      android: { priority: 'high', ttl: Math.max(expiresAtMs - now(), 0) },
    });
    return { ok: true, status: 200, tokenIsDead: false };
  } catch (error) {
    if (!error.code?.startsWith('messaging/')) throw error;
    return {
      ok: false,
      status: error.code,
      reason: error.message,
      tokenIsDead: DEAD_TOKEN_CODES.has(error.code),
    };
  }
}

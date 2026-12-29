/** Firebase refuses these tokens for good, so they should be deleted. */
const DEAD_TOKEN_CODES = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
]);

/**
 * Wakes the Android app even when it is closed. The push carries only data, so
 * that the app itself rings; Android would show a notification just once.
 */
export async function sendAndroidPush({ messaging, token, payload, expiresAtMs, now = Date.now }) {
  try {
    await messaging.send({
      token,
      data: Object.fromEntries(Object.entries(payload).map(([key, value]) => [key, String(value)])),
      android: { priority: 'high', ttl: Math.max(expiresAtMs - now(), 0) },
    });
    return { ok: true, status: 200, tokenIsDead: false };
  } catch (error) {
    if (!error.code) throw error;
    return {
      ok: false,
      status: 'firebase',
      reason: error.code,
      tokenIsDead: DEAD_TOKEN_CODES.has(error.code),
    };
  }
}

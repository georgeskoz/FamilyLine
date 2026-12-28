/** Longer than any call: a relayed call drops when its password expires. */
const PASSWORD_LIFETIME_SECONDS = 12 * 60 * 60;

/** Phones stop waiting after four seconds and call without a relay. */
const TIMEOUT_MS = 3_500;

/** The relay costs money, so it is only for people who are in a call. */
export async function isInCall({ db, callId, uid }) {
  if (typeof callId !== 'string' || !/^[\w-]{1,128}$/.test(callId)) return false;
  const call = (await db.collection('callSessions').doc(callId).get()).data();
  return (
    ['ringing', 'active'].includes(call?.status) &&
    [call.callerUid, ...(call.receiverUids ?? [])].includes(uid)
  );
}

/**
 * Asks Cloudflare for a temporary password to its call relay, which carries a
 * call when the two phones can't reach each other directly.
 *
 * @returns iceServers, as a peer connection takes them
 */
export async function createRelayServers({ keyId, apiToken, fetch = globalThis.fetch }) {
  const response = await fetch(
    `https://rtc.live.cloudflare.com/v1/turn/keys/${keyId.trim()}/credentials/generate-ice-servers`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${apiToken.trim()}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ ttl: PASSWORD_LIFETIME_SECONDS }),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    }
  );
  if (!response.ok) throw new Error(`Cloudflare answered ${response.status}`);
  const { iceServers } = await response.json();
  if (!iceServers?.some((server) => server.credential)) {
    throw new Error('Cloudflare sent no relay');
  }
  return iceServers;
}

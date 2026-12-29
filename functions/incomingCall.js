/** The caller gives up after 45 seconds; a later ring would find nobody. */
export const MAX_CALL_AGE_MS = 40_000;

/** Long enough to survive a brief loss of signal, short enough not to ring late. */
const PUSH_LIFETIME_MS = 15_000;

/**
 * Rings every phone the receiver is signed in on.
 *
 * @param db Firestore
 * @param call the new callSessions document
 * @param send sends one push and resolves to { ok, status, reason, tokenIsDead }
 */
export async function ringReceiver({ db, callId, call, createdAtMs, send, log, now = Date.now }) {
  if (call.status !== 'ringing' || !call.receiverUid) return 'not-ringing';
  if (now() - createdAtMs > MAX_CALL_AGE_MS) return 'too-old';

  const [receiver, tokens, latest] = await Promise.all([
    db.collection('users').doc(call.receiverUid).get(),
    db.collection('voipTokens').where('uid', '==', call.receiverUid).get(),
    db.collection('callSessions').doc(callId).get(),
  ]);
  if (receiver.data()?.notificationsEnabled === false) return 'notifications-off';
  if (call.callerUid in (receiver.data()?.blockedPeople ?? {})) return 'blocked';
  if (latest.data()?.status !== 'ringing') return 'already-over';
  if (tokens.empty) return 'no-phone';

  const name = String(call.callerName ?? '').slice(0, 60);
  const payload = {
    callId,
    // Anyone can choose any name, so a caller from outside the family is marked.
    callerName: call.groupId ? name : `${name || 'Someone'} (not in your family)`,
    // Apps that speak French too mark the name themselves, in the phone's language.
    ...(call.groupId ? {} : { outsiderName: name }),
    type: call.type === 'video' ? 'video' : 'voice',
    startedAt: createdAtMs,
  };

  const results = await Promise.all(
    tokens.docs.map(async (doc) => {
      try {
        const result = await send({
          token: doc.id,
          environment: doc.data().environment,
          payload,
          expiresAtMs: now() + PUSH_LIFETIME_MS,
        });
        if (result.tokenIsDead) await doc.ref.delete();
        if (!result.ok) log(`push for call ${callId} refused: ${result.status} ${result.reason}`);
        return result.ok;
      } catch (error) {
        log(`push for call ${callId} failed: ${error.message}`);
        return false;
      }
    })
  );
  return results.includes(true) ? 'sent' : 'failed';
}

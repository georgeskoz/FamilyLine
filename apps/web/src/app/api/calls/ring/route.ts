import { getAuth } from 'firebase-admin/auth';
import { getMessaging } from 'firebase-admin/messaging';
import { getAdminApp, getAdminDb, isAdminConfigured } from '@/lib/firebaseAdmin';
import { reusableProviderToken, sendVoipPush } from '../../../../../../../functions/apns.js';
import { sendAndroidPush } from '../../../../../../../functions/fcm.js';
import { ringReceiver } from '../../../../../../../functions/incomingCall.js';

export const maxDuration = 30;

const answer = (status: number, outcome: string) => Response.json({ outcome }, { status });

/**
 * Rings the other person's phones, even if the app is closed. The caller asks
 * for this right after creating the call. It does what `ringIncomingCall` in
 * `functions/` does, without needing the Blaze plan.
 */
export async function POST(request: Request) {
  if (!isAdminConfigured()) return answer(503, 'not-set-up');

  const token = request.headers.get('authorization')?.match(/^Bearer (.+)$/)?.[1];
  if (!token) return answer(401, 'signed-out');
  let uid: string;
  try {
    ({ uid } = await getAuth(getAdminApp()).verifyIdToken(token));
  } catch {
    return answer(401, 'signed-out');
  }

  const callId = (await request.json().catch(() => null))?.callId;
  if (typeof callId !== 'string' || !/^[\w-]{1,200}$/.test(callId)) return answer(400, 'bad-call');

  const db = getAdminDb();
  const session = await db.collection('callSessions').doc(callId).get();
  const call = session.data();
  // The same answer for both, so nobody can find out which calls exist.
  if (!call || !session.createTime || call.callerUid !== uid) return answer(404, 'no-call');

  const outcome = await ringReceiver({
    db,
    callId,
    call,
    createdAtMs: session.createTime.toMillis(),
    send: async (push: Push) =>
      push.environment === 'android'
        ? sendAndroidPush({ ...push, messaging: getMessaging(getAdminApp()) })
        : sendVoipPush({ ...push, ...appleCredentials() }),
    log: (message: string) => console.warn(message),
  });
  console.info(`call ${callId}: ${outcome}`);
  return answer(200, outcome);
}

interface Push {
  token: string;
  environment: string;
  payload: Record<string, unknown>;
  expiresAtMs: number;
}

function appleCredentials() {
  const { APNS_AUTH_KEY, APNS_KEY_ID } = process.env;
  if (!APNS_AUTH_KEY || !APNS_KEY_ID) throw new Error('the Apple push key is not set up');
  return {
    bundleId: process.env.IOS_BUNDLE_ID ?? 'com.ezetech.familyline',
    providerToken: reusableProviderToken({
      // Line breaks can arrive as the two characters "\\n".
      key: APNS_AUTH_KEY.replace(/\\n/g, '\n').trim(),
      keyId: APNS_KEY_ID.trim(),
      teamId: process.env.APPLE_TEAM_ID ?? 'JJ74YDGCFK',
    }),
  };
}

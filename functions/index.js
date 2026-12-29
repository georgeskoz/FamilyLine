import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import { getStorage } from 'firebase-admin/storage';
import { logger } from 'firebase-functions';
import { defineSecret, defineString } from 'firebase-functions/params';
import * as functionsV1 from 'firebase-functions/v1';
import { onDocumentCreated } from 'firebase-functions/v2/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { reusableProviderToken, sendVoipPush } from './apns.js';
import { createRelayServers, isInCall } from './callRelay.js';
import { eraseAccount } from './eraseAccount.js';
import { sendAndroidPush } from './fcm.js';
import { ringReceiver } from './incomingCall.js';

initializeApp();

const STORAGE_BUCKET = 'familyline-51af8.firebasestorage.app';

const apnsKey = defineSecret('APNS_AUTH_KEY');
const apnsKeyId = defineString('APNS_KEY_ID', {
  description: 'The 10-character Key ID of the Apple push key (.p8)',
});
const appleTeamId = defineString('APPLE_TEAM_ID', { default: 'JJ74YDGCFK' });
const bundleId = defineString('IOS_BUNDLE_ID', { default: 'com.ezetech.familyline' });
const relayToken = defineSecret('TURN_KEY_API_TOKEN');
const relayKeyId = defineString('TURN_KEY_ID', {
  description: 'The Turn Token ID of the Cloudflare Realtime TURN key',
});

/** Rings the other person's phones when a call starts, even if the app is closed. */
export const ringIncomingCall = onDocumentCreated(
  {
    document: 'callSessions/{callId}',
    secrets: [apnsKey],
    timeoutSeconds: 30,
    memory: '256MiB',
    maxInstances: 10,
  },
  async (event) => {
    if (!event.data) return;
    const { callId } = event.params;
    const outcome = await ringReceiver({
      db: getFirestore(),
      callId,
      call: event.data.data(),
      createdAtMs: event.data.createTime.toMillis(),
      send: async (push) =>
        push.environment === 'android'
          ? sendAndroidPush({ ...push, messaging: getMessaging() })
          : sendVoipPush({
              ...push,
              bundleId: bundleId.value(),
              providerToken: reusableProviderToken({
                key: apnsKey.value(),
                keyId: apnsKeyId.value(),
                teamId: appleTeamId.value(),
              }),
            }),
      log: (message) => logger.warn(message),
    });
    logger.info(`call ${callId}: ${outcome}`);
  }
);

/** Gives someone in a call a temporary password for the call relay. */
export const getCallRelay = onCall(
  { secrets: [relayToken], timeoutSeconds: 10, memory: '256MiB', maxInstances: 10 },
  async ({ auth, data }) => {
    const uid = auth?.uid;
    if (!uid) throw new HttpsError('unauthenticated', 'Sign in first.');
    if (!(await isInCall({ db: getFirestore(), callId: data?.callId, uid }))) {
      throw new HttpsError('permission-denied', 'Only for people in a call.');
    }
    try {
      return {
        iceServers: await createRelayServers({
          keyId: relayKeyId.value(),
          apiToken: relayToken.value(),
        }),
      };
    } catch (error) {
      logger.error(`no call relay: ${error.message}`);
      throw new HttpsError('unavailable', 'The call relay is not available.');
    }
  }
);

/**
 * Erases what a person leaves behind when their sign-in is deleted, in the app
 * or in the Firebase console. Only first-generation functions can hear that.
 */
export const eraseDeletedAccount = functionsV1
  .runWith({ failurePolicy: true, timeoutSeconds: 540, memory: '512MB', maxInstances: 5 })
  .auth.user()
  .onDelete(async ({ uid }) => {
    await eraseAccount({
      db: getFirestore(),
      bucket: getStorage().bucket(STORAGE_BUCKET),
      uid,
    });
    logger.info(`erased account ${uid}`);
  });

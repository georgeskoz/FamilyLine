import { initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';
import { logger } from 'firebase-functions';
import { defineSecret, defineString } from 'firebase-functions/params';
import { onDocumentCreated } from 'firebase-functions/v2/firestore';
import { reusableProviderToken, sendVoipPush } from './apns.js';
import { ringReceiver } from './incomingCall.js';

initializeApp();

const apnsKey = defineSecret('APNS_AUTH_KEY');
const apnsKeyId = defineString('APNS_KEY_ID', {
  description: 'The 10-character Key ID of the Apple push key (.p8)',
});
const appleTeamId = defineString('APPLE_TEAM_ID', { default: 'JJ74YDGCFK' });
const bundleId = defineString('IOS_BUNDLE_ID', { default: 'com.ezetech.familyline' });

/** Rings the other person's iPhone when a call starts, even if the app is closed. */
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
    const providerToken = reusableProviderToken({
      key: apnsKey.value(),
      keyId: apnsKeyId.value(),
      teamId: appleTeamId.value(),
    });
    const outcome = await ringReceiver({
      db: getFirestore(),
      callId,
      call: event.data.data(),
      createdAtMs: event.data.createTime.toMillis(),
      send: (push) => sendVoipPush({ ...push, providerToken, bundleId: bundleId.value() }),
      log: (message) => logger.warn(message),
    });
    logger.info(`call ${callId}: ${outcome}`);
  }
);

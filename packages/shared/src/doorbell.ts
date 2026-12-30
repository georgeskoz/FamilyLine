import {
  collection,
  doc,
  getDocs,
  query,
  runTransaction,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
import { getDb } from './firebaseConfig';
import { quickReplyFrom } from './quickReply';
import { DoorbellEvent, DoorbellStatus } from './types';

// The same times as the app's `core/constants.dart`.
export const DOORBELL_COOLDOWN_MS = 20_000;
export const DOORBELL_RING_TIMEOUT_MS = 45_000;
/** How long Home tells the person who rang what the answer was. */
export const DOORBELL_ANSWER_SHOWN_MS = 10 * 60_000;

const events = () => collection(getDb(), 'doorbellEvents');

/** A ring nobody answered in time stays `ringing` until someone rings again. */
export const isDoorbellRinging = (
  event: Pick<DoorbellEvent, 'status' | 'createdAt'>,
  now = Date.now()
) => event.status === 'ringing' && now - event.createdAt <= DOORBELL_RING_TIMEOUT_MS;

export async function ringDoorbell(input: {
  groupId: string;
  groupName: string;
  ringerUid: string;
  ringerName: string;
}): Promise<void> {
  const now = Date.now();
  const existing = await getDocs(query(events(), where('groupId', '==', input.groupId)));
  const batch = writeBatch(getDb());

  for (const snap of existing.docs) {
    const event = snap.data() as DoorbellEvent;
    if (event.status !== 'ringing') continue;
    if (event.ringerUid === input.ringerUid && now - event.createdAt <= DOORBELL_COOLDOWN_MS) {
      throw new Error('The doorbell was just rung. Please wait a moment.');
    }
    if (!isDoorbellRinging(event, now)) {
      batch.update(snap.ref, { status: 'expired' satisfies DoorbellStatus });
    }
  }

  batch.set(doc(events()), {
    groupId: input.groupId,
    groupName: input.groupName,
    ringerUid: input.ringerUid,
    ringerName: input.ringerName.trim() || 'Family member',
    createdAt: now,
    status: 'ringing' satisfies DoorbellStatus,
  });
  await batch.commit();
}

/**
 * Tells the person who rang that this relative is coming, now or later. The first
 * person who comes answers the bell for everyone. After "later" it goes on ringing
 * for the others, so its status stays `ringing`. False when it was no longer ringing.
 */
export const answerDoorbell = (
  eventId: string,
  uid: string,
  displayName: string,
  coming: boolean
): Promise<boolean> =>
  runTransaction(getDb(), async (transaction) => {
    const ref = doc(events(), eventId);
    const event = (await transaction.get(ref)).data() as DoorbellEvent | undefined;
    if (event?.status !== 'ringing') return false;
    transaction.update(ref, {
      ...(coming ? { status: 'acknowledged' satisfies DoorbellStatus } : {}),
      acknowledgedByUid: uid,
      acknowledgedByName: displayName.trim() || 'Family member',
      acknowledgedAt: Date.now(),
    });
    return true;
  });

/** What a relative said to the person at the door, if anyone answered. */
export function doorbellAnswer(event: DoorbellEvent): string | null {
  if (!event.acknowledgedByName || event.status === 'dismissed') return null;
  return quickReplyFrom(
    event.acknowledgedByName,
    event.status === 'acknowledged' ? 'coming' : 'later'
  );
}

/** Stops a ring for everyone. */
export const cancelDoorbell = (eventId: string) =>
  updateDoc(doc(events(), eventId), { status: 'dismissed' satisfies DoorbellStatus });

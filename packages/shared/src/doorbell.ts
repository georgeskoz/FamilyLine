import { collection, doc, getDocs, query, updateDoc, where, writeBatch } from 'firebase/firestore';
import { getDb } from './firebaseConfig';
import { DoorbellEvent, DoorbellStatus } from './types';

// The same times as the app's `core/constants.dart`.
export const DOORBELL_COOLDOWN_MS = 20_000;
export const DOORBELL_RING_TIMEOUT_MS = 45_000;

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

export const acknowledgeDoorbell = (eventId: string, uid: string, displayName: string) =>
  updateDoc(doc(events(), eventId), {
    status: 'acknowledged' satisfies DoorbellStatus,
    acknowledgedByUid: uid,
    acknowledgedByName: displayName.trim() || 'Family member',
    acknowledgedAt: Date.now(),
  });

/** Stops a ring for everyone. */
export const cancelDoorbell = (eventId: string) =>
  updateDoc(doc(events(), eventId), { status: 'dismissed' satisfies DoorbellStatus });

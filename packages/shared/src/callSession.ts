import { doc, updateDoc } from 'firebase/firestore';
import { getDb } from './firebaseConfig';
import { CallSessionStatus } from './types';

export async function updateCallSession(
  callId: string,
  patch: {
    status?: CallSessionStatus;
    answeredAt?: number | null;
    endedAt?: number | null;
  }
): Promise<void> {
  await updateDoc(doc(getDb(), 'callSessions', callId), patch);
}

export async function endCallSession(
  callId: string,
  status: CallSessionStatus = 'ended'
): Promise<void> {
  await updateCallSession(callId, {
    status,
    endedAt: Date.now(),
  });
}

export const CALL_RING_TIMEOUT_MS = 45_000;

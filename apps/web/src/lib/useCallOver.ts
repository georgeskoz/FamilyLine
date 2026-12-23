import { useEffect, useRef } from 'react';
import { doc, onSnapshot } from 'firebase/firestore';
import { getDb } from '@familyline/shared';

/**
 * Runs `onOver` when either side finishes the call. The media link can stay up
 * for many seconds after an iPhone hangs up, so it can't be relied on for this.
 */
export function useCallOver(callId: string | null | undefined, onOver: () => void) {
  const latest = useRef(onOver);
  latest.current = onOver;

  useEffect(() => {
    if (!callId) return;
    return onSnapshot(
      doc(getDb(), 'callSessions', callId),
      (snap) => {
        const status = snap.data()?.status;
        if (status === 'ended' || status === 'skipped' || status === 'no_answer') latest.current();
      },
      (err) => console.error('[call] session listener failed:', err)
    );
  }, [callId]);
}

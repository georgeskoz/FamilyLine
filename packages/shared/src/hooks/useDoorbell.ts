'use client';

import { useEffect, useState } from 'react';
import { collection, onSnapshot, query, where } from 'firebase/firestore';
import { getDb } from '../firebaseConfig';
import { DOORBELL_RING_TIMEOUT_MS, isDoorbellRinging } from '../doorbell';
import { DoorbellEvent } from '../types';

/** Doorbell rings in these families, newest first. */
export function useDoorbellEvents(groupIds: string[]) {
  const [byGroup, setByGroup] = useState<Record<string, DoorbellEvent[]>>({});
  const [, refresh] = useState(0);
  const key = [...groupIds].sort().join('\n');

  useEffect(() => {
    setByGroup({});
    const stops = key
      .split('\n')
      .filter(Boolean)
      .map((groupId) =>
        onSnapshot(
          query(collection(getDb(), 'doorbellEvents'), where('groupId', '==', groupId)),
          (snap) =>
            setByGroup((all) => ({
              ...all,
              [groupId]: snap.docs.map((d) => ({ ...d.data(), id: d.id }) as DoorbellEvent),
            })),
          (err) => {
            console.error('[doorbell] listener failed:', err);
            setByGroup((all) => ({ ...all, [groupId]: [] }));
          }
        )
      );
    return () => stops.forEach((stop) => stop());
  }, [key]);

  const events = Object.values(byGroup)
    .flat()
    .sort((a, b) => b.createdAt - a.createdAt);

  // Nothing is written when a ring times out, so look again when it does.
  const ringing = events.filter((event) => isDoorbellRinging(event));
  const nextEnd = ringing.length
    ? Math.min(...ringing.map((event) => event.createdAt)) + DOORBELL_RING_TIMEOUT_MS
    : 0;
  useEffect(() => {
    if (!nextEnd) return;
    const timer = setTimeout(() => refresh((n) => n + 1), nextEnd - Date.now() + 50);
    return () => clearTimeout(timer);
  }, [nextEnd]);

  return { events, ringing };
}

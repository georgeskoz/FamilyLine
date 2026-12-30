'use client';

import { useEffect, useState } from 'react';
import { collection, onSnapshot, query, where } from 'firebase/firestore';
import { getDb } from '../firebaseConfig';
import { DOORBELL_ANSWER_SHOWN_MS, DOORBELL_RING_TIMEOUT_MS, isDoorbellRinging } from '../doorbell';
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

  const ringing = events.filter((event) => isDoorbellRinging(event));

  // Nothing is written when a ring times out or its answer gets old, so look
  // again when that happens.
  const now = Date.now();
  const ends = events
    .flatMap(({ createdAt }) => [
      createdAt + DOORBELL_RING_TIMEOUT_MS,
      createdAt + DOORBELL_ANSWER_SHOWN_MS,
    ])
    .filter((end) => end >= now);
  const nextEnd = ends.length ? Math.min(...ends) : 0;
  useEffect(() => {
    if (!nextEnd) return;
    const timer = setTimeout(() => refresh((n) => n + 1), nextEnd - Date.now() + 50);
    return () => clearTimeout(timer);
  }, [nextEnd]);

  return { events, ringing };
}

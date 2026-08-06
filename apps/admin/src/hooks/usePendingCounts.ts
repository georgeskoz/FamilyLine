'use client';

import { useEffect, useState } from 'react';
import { collection, onSnapshot, query, where } from 'firebase/firestore';
import { getDb } from '@familyline/shared';

const noop = () => {};

export function usePendingCounts() {
  const [moderationCount, setModerationCount] = useState(0);
  const [minorsCount, setMinorsCount] = useState(0);

  useEffect(() => {
    let db;
    try {
      db = getDb();
    } catch {
      return;
    }

    const unsubs = [
      onSnapshot(
        query(collection(db, 'moments'), where('flagged', '==', true)),
        (snap) => setModerationCount(snap.size),
        noop
      ),
      onSnapshot(
        query(collection(db, 'minorJoinRequests'), where('status', '==', 'pending')),
        (snap) => setMinorsCount(snap.size),
        noop
      ),
    ];
    return () => unsubs.forEach((u) => u());
  }, []);

  return { moderationCount, minorsCount };
}

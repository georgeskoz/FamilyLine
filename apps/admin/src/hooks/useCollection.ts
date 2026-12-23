'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { DocumentData, onSnapshot, Query } from 'firebase/firestore';

export interface LiveData<T> {
  /** Null until the first result arrives. */
  data: T[] | null;
  failed: boolean;
  retry: () => void;
}

/** Live list from Firestore that reports failure instead of loading forever. */
export function useCollection<T>(
  buildQuery: () => Query<DocumentData>,
  mapDoc: (id: string, data: Record<string, unknown>) => T
): LiveData<T> {
  const [data, setData] = useState<T[] | null>(null);
  const [failed, setFailed] = useState(false);
  const [attempt, setAttempt] = useState(0);
  const buildRef = useRef(buildQuery);
  const mapRef = useRef(mapDoc);

  useEffect(() => {
    setFailed(false);
    return onSnapshot(
      buildRef.current(),
      (snap) => setData(snap.docs.map((d) => mapRef.current(d.id, d.data()))),
      (err) => {
        console.error('[admin] could not load a list:', err);
        setFailed(true);
      }
    );
  }, [attempt]);

  const retry = useCallback(() => setAttempt((n) => n + 1), []);
  return { data, failed, retry };
}

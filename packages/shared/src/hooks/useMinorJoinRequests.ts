'use client';

import { useEffect, useState } from 'react';
import { collection, onSnapshot, query, where } from 'firebase/firestore';
import { getDb } from '../firebaseConfig';
import { MinorJoinRequest } from '../types';

function mapRequest(id: string, data: Record<string, unknown>): MinorJoinRequest {
  return {
    id,
    userUid: String(data.userUid ?? ''),
    userName: String(data.userName ?? ''),
    userEmail: String(data.userEmail ?? ''),
    dateOfBirth: String(data.dateOfBirth ?? ''),
    groupId: String(data.groupId ?? ''),
    groupName: String(data.groupName ?? ''),
    relationship: data.relationship as MinorJoinRequest['relationship'],
    requestedAt: Number(data.requestedAt ?? 0),
    status: (data.status as MinorJoinRequest['status']) ?? 'pending',
    reviewedByUid: String(data.reviewedByUid ?? ''),
    reviewedAt: Number(data.reviewedAt ?? 0),
    notes: String(data.notes ?? ''),
  };
}

export function useMinorJoinRequests(userUid: string | undefined) {
  const [requests, setRequests] = useState<MinorJoinRequest[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!userUid) {
      setRequests([]);
      setLoading(false);
      setError(null);
      return;
    }

    const q = query(
      collection(getDb(), 'minorJoinRequests'),
      where('userUid', '==', userUid)
    );

    const unsubscribe = onSnapshot(
      q,
      (snap) => {
        const list = snap.docs.map((d) => mapRequest(d.id, d.data() as Record<string, unknown>));
        list.sort((a, b) => b.requestedAt - a.requestedAt);
        setRequests(list);
        setError(null);
        setLoading(false);
      },
      (err) => {
        console.error('[useMinorJoinRequests] Failed:', err);
        setRequests([]);
        setError(err instanceof Error ? err.message : 'Could not load join requests.');
        setLoading(false);
      }
    );

    return unsubscribe;
  }, [userUid]);

  const pending = requests.filter((r) => r.status === 'pending');
  return { requests, pending, loading, error };
}

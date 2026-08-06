'use client';

import { useEffect, useState } from 'react';
import { collection, onSnapshot, query, where } from 'firebase/firestore';
import { getDb } from '../firebaseConfig';
import { ConnectRequest } from '../types';

function mapConnectRequest(id: string, data: Record<string, unknown>): ConnectRequest {
  return {
    id,
    fromGroupId: String(data.fromGroupId ?? ''),
    fromGroupName: String(data.fromGroupName ?? ''),
    toGroupId: String(data.toGroupId ?? ''),
    toGroupName: String(data.toGroupName ?? ''),
    targetInviteCode: String(data.targetInviteCode ?? ''),
    requestedByUid: String(data.requestedByUid ?? ''),
    requestedByName: String(data.requestedByName ?? ''),
    status: (data.status as ConnectRequest['status']) ?? 'pending',
    createdAt: Number(data.createdAt ?? 0),
    reviewedByUid: String(data.reviewedByUid ?? ''),
    reviewedAt: Number(data.reviewedAt ?? 0),
  };
}

export function useIncomingConnectRequests(groupId: string | undefined) {
  const [requests, setRequests] = useState<ConnectRequest[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    if (!groupId) {
      setRequests([]);
      setLoading(false);
      return;
    }

    const q = query(
      collection(getDb(), 'connectRequests'),
      where('toGroupId', '==', groupId)
    );

    const unsubscribe = onSnapshot(
      q,
      (snapshot) => {
        const list = snapshot.docs
          .map((docSnap) => mapConnectRequest(docSnap.id, docSnap.data()))
          .filter((request) => request.status === 'pending')
          .sort((a, b) => b.createdAt - a.createdAt);
        setRequests(list);
        setLoading(false);
      },
      () => setLoading(false)
    );

    return unsubscribe;
  }, [groupId]);

  return { requests, loading };
}

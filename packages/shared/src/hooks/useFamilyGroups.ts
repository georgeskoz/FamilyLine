'use client';

import { useState, useEffect } from 'react';
import {
  collection,
  query,
  where,
  onSnapshot,
} from 'firebase/firestore';
import { getDb } from '../firebaseConfig';
import { FamilyGroup, FamilyMember } from '../types';
import { syncInviteCodeIndex } from '../inviteCodeIndex';

const FAMILY_GROUPS_COLLECTION = 'familyGroups';

export function formatFirestoreError(error: unknown): string {
  if (error && typeof error === 'object') {
    const firebaseError = error as { code?: string; message?: string };
    const code = firebaseError.code?.trim();
    const message = firebaseError.message?.trim();
    if (code && message) return `${code}: ${message}`;
    if (code) return code;
    if (message) return message;
  }
  if (error instanceof Error) return error.message;
  return 'Unknown Firestore error';
}

export function useFamilyGroups(userId: string | undefined, authReady = true) {
  const [groups, setGroups] = useState<FamilyGroup[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!authReady || !userId) {
      setGroups([]);
      setLoading(!authReady);
      setError(null);
      return;
    }

    setLoading(true);
    setError(null);

    const q = query(
      collection(getDb(), FAMILY_GROUPS_COLLECTION),
      where('memberUids', 'array-contains', userId)
    );

    const unsubscribe = onSnapshot(
      q,
      (snapshot) => {
        const groupList = snapshot.docs
          .map((docSnap) => ({
            id: docSnap.id,
            ...docSnap.data(),
          })) as FamilyGroup[];
        const activeGroups = groupList.filter((g) => !g.archived);
        activeGroups.sort((a, b) => (b.createdAt ?? 0) - (a.createdAt ?? 0));
        setGroups(activeGroups);
        setError(null);
        setLoading(false);

        for (const group of activeGroups) {
          if (group.adminUid === userId) {
            void syncInviteCodeIndex(group).catch(() => undefined);
          }
        }
      },
      (snapshotError) => {
        const details = formatFirestoreError(snapshotError);
        console.error('[useFamilyGroups] Failed to load family groups:', {
          collection: FAMILY_GROUPS_COLLECTION,
          userId,
          error: snapshotError,
          details,
        });
        setError(details);
        setLoading(false);
      }
    );

    return unsubscribe;
  }, [userId, authReady]);

  return { groups, loading, error };
}

export function useFamilyMembers(groupId: string | undefined) {
  const [members, setMembers] = useState<FamilyMember[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    if (!groupId) {
      setMembers([]);
      setLoading(false);
      return;
    }

    const q = query(
      collection(getDb(), 'familyMembers'),
      where('groupId', '==', groupId)
    );

    const unsubscribe = onSnapshot(
      q,
      (snapshot) => {
        const memberList = snapshot.docs
          .map((docSnap) => {
            const data = docSnap.data();
            return {
              id: docSnap.id,
              ...data,
              role: data.role === 'admin' || data.role === 'member' ? data.role : undefined,
              relationshipPending: Boolean(data.relationshipPending),
            };
          }) as FamilyMember[];
        memberList.sort((a, b) => {
          const roleA = a.role === 'admin' || a.relationship === 'admin' ? 0 : 1;
          const roleB = b.role === 'admin' || b.relationship === 'admin' ? 0 : 1;
          if (roleA !== roleB) return roleA - roleB;
          return a.displayName.localeCompare(b.displayName);
        });
        setMembers(memberList);
        setLoading(false);
      },
      (snapshotError) => {
        console.error('[useFamilyMembers] Failed to load family members:', {
          groupId,
          error: snapshotError,
          details: formatFirestoreError(snapshotError),
        });
        setLoading(false);
      }
    );

    return unsubscribe;
  }, [groupId]);

  return { members, loading };
}

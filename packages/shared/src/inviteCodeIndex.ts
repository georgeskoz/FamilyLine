import { collection, doc, getDoc, getDocs, query, setDoc, where } from 'firebase/firestore';
import { getDb } from './firebaseConfig';
import { FamilyGroup } from './types';

export interface InviteCodeIndexEntry {
  groupId: string;
  groupName: string;
  adminUid: string;
  createdAt: number;
}

export function normalizeInviteCode(code: string): string {
  return code.replace(/[^A-Z0-9]/gi, '').toUpperCase();
}

/** Public lookup table so invite codes work for join/connect without reading full group docs. */
export async function syncInviteCodeIndex(
  group: Pick<FamilyGroup, 'id' | 'name' | 'inviteCode' | 'adminUid'>
): Promise<void> {
  const code = normalizeInviteCode(group.inviteCode);
  if (code.length !== 6) return;

  await setDoc(doc(getDb(), 'inviteCodeIndex', code), {
    groupId: group.id,
    groupName: group.name,
    adminUid: group.adminUid,
    createdAt: Date.now(),
  } satisfies InviteCodeIndexEntry);
}

function groupFromIndex(index: InviteCodeIndexEntry, normalized: string): FamilyGroup {
  return {
    id: index.groupId,
    name: index.groupName,
    inviteCode: normalized,
    adminUid: index.adminUid,
    memberUids: [],
    connectedGroupIds: [],
    createdAt: index.createdAt,
  };
}

function isPermissionDenied(error: unknown): boolean {
  return (
    typeof error === 'object' &&
    error !== null &&
    'code' in error &&
    String((error as { code?: string }).code).includes('permission-denied')
  );
}

export async function findGroupByInviteCode(inviteCode: string): Promise<FamilyGroup | null> {
  const normalized = normalizeInviteCode(inviteCode);
  if (normalized.length !== 6) return null;

  try {
    const indexSnap = await getDoc(doc(getDb(), 'inviteCodeIndex', normalized));
    if (indexSnap.exists()) {
      const index = indexSnap.data() as InviteCodeIndexEntry;
      try {
        const groupSnap = await getDoc(doc(getDb(), 'familyGroups', index.groupId));
        if (groupSnap.exists()) {
          return { id: groupSnap.id, ...groupSnap.data() } as FamilyGroup;
        }
      } catch (error) {
        if (!isPermissionDenied(error)) throw error;
      }
      return groupFromIndex(index, normalized);
    }
  } catch (error) {
    if (!isPermissionDenied(error)) throw error;
  }

  // Legacy fallback when the index doc is missing.
  try {
    const snapshot = await getDocs(
      query(collection(getDb(), 'familyGroups'), where('inviteCode', '==', normalized))
    );
    if (snapshot.empty) return null;

    const docSnap = snapshot.docs[0];
    const group = { id: docSnap.id, ...docSnap.data() } as FamilyGroup;
    void syncInviteCodeIndex(group).catch(() => undefined);
    return group;
  } catch (error) {
    if (isPermissionDenied(error)) return null;
    throw error;
  }
}

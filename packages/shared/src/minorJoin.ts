import {
  doc,
  getDoc,
  updateDoc,
  writeBatch,
  arrayUnion,
  collection,
  addDoc,
  query,
  where,
  getDocs,
} from 'firebase/firestore';
import { getDb } from './firebaseConfig';
import { Relationship } from './relationships';
import { MinorJoinRequest, User } from './types';
import { familyMemberDocId } from './constants';
import { DEFAULT_MINOR_AGE_THRESHOLD } from './minorProtection';
import { normalizeInviteCode } from './inviteCodeIndex';

export async function getMinorAgeThreshold(): Promise<number> {
  try {
    const snap = await getDoc(doc(getDb(), 'appConfig', 'global'));
    if (snap.exists()) {
      const value = Number(snap.data().minorAgeThreshold);
      if (!Number.isNaN(value) && value > 0) return value;
    }
  } catch {
    // Fall back to default when config is unavailable
  }
  return DEFAULT_MINOR_AGE_THRESHOLD;
}

export async function addUserToFamilyGroup(params: {
  uid: string;
  groupId: string;
  displayName: string;
  phone?: string;
  photoURL?: string;
  relationship: Relationship;
  /** Required when joining yourself: the security rules check it. */
  inviteCode?: string;
}): Promise<void> {
  const batch = writeBatch(getDb());
  batch.update(doc(getDb(), 'familyGroups', params.groupId), {
    memberUids: arrayUnion(params.uid),
  });
  batch.set(doc(getDb(), 'familyMembers', familyMemberDocId(params.uid, params.groupId)), {
    uid: params.uid,
    groupId: params.groupId,
    displayName: params.displayName,
    phone: params.phone ?? '',
    photoURL: params.photoURL ?? '',
    relationship: params.relationship,
    role: 'member',
    relationshipPending: false,
    joinedAt: Date.now(),
    ...(params.inviteCode ? { inviteCode: normalizeInviteCode(params.inviteCode) } : {}),
  });
  await batch.commit();
}

export async function submitMinorJoinRequest(params: {
  user: Pick<User, 'uid' | 'displayName' | 'email' | 'dateOfBirth'>;
  groupId: string;
  groupName: string;
  relationship: Relationship;
}): Promise<string> {
  const existing = await getDocs(
    query(
      collection(getDb(), 'minorJoinRequests'),
      where('userUid', '==', params.user.uid),
      where('groupId', '==', params.groupId),
      where('status', '==', 'pending')
    )
  );
  if (!existing.empty) {
    throw new Error('You’ve already asked to join this family. The family admin will answer soon.');
  }

  const docRef = await addDoc(collection(getDb(), 'minorJoinRequests'), {
    userUid: params.user.uid,
    userName: params.user.displayName,
    userEmail: params.user.email ?? '',
    dateOfBirth: params.user.dateOfBirth ?? '',
    groupId: params.groupId,
    groupName: params.groupName,
    relationship: params.relationship,
    requestedAt: Date.now(),
    status: 'pending',
  });
  return docRef.id;
}

export async function approveMinorJoinRequest(
  request: Pick<MinorJoinRequest, 'id' | 'userUid' | 'userName' | 'groupId' | 'relationship'>,
  reviewedByUid: string,
  notes = ''
): Promise<void> {
  const userSnap = await getDoc(doc(getDb(), 'users', request.userUid));
  const userData = userSnap.data();

  await addUserToFamilyGroup({
    uid: request.userUid,
    groupId: request.groupId,
    displayName: request.userName ?? userData?.displayName ?? 'Member',
    phone: userData?.phone ?? '',
    photoURL: userData?.photoURL ?? '',
    relationship: (request.relationship as Relationship) ?? 'cousin',
  });

  await updateDoc(doc(getDb(), 'minorJoinRequests', request.id), {
    status: 'approved',
    reviewedByUid,
    reviewedAt: Date.now(),
    notes,
  });
}

export async function rejectMinorJoinRequest(
  requestId: string,
  reviewedByUid: string,
  notes = ''
): Promise<void> {
  await updateDoc(doc(getDb(), 'minorJoinRequests', requestId), {
    status: 'rejected',
    reviewedByUid,
    reviewedAt: Date.now(),
    notes,
  });
}

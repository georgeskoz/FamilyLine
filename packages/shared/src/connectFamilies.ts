import {
  doc,
  getDoc,
  setDoc,
  arrayUnion,
  writeBatch,
} from 'firebase/firestore';
import { getDb } from './firebaseConfig';
import { ConnectRequest } from './types';
import { findGroupByInviteCode } from './inviteCodeIndex';

export { findGroupByInviteCode } from './inviteCodeIndex';

export async function createConnectRequest(input: {
  fromGroupId: string;
  fromGroupName: string;
  targetInviteCode: string;
  requestedByUid: string;
  requestedByName: string;
}): Promise<void> {
  const targetGroup = await findGroupByInviteCode(input.targetInviteCode);
  if (!targetGroup) {
    throw new Error('Family group not found. Check the invite code and try again.');
  }
  if (targetGroup.id === input.fromGroupId) {
    throw new Error('You cannot connect a family group to itself.');
  }

  const requestId = `${input.fromGroupId}_${targetGroup.id}`;
  const existing = await getDoc(doc(getDb(), 'connectRequests', requestId));
  if (existing.exists()) {
    const status = existing.data()?.status;
    if (status === 'pending') {
      throw new Error('A connection request to this family is already pending.');
    }
    if (status === 'accepted') {
      throw new Error('These families are already connected.');
    }
  }

  await setDoc(doc(getDb(), 'connectRequests', requestId), {
    fromGroupId: input.fromGroupId,
    fromGroupName: input.fromGroupName,
    toGroupId: targetGroup.id,
    toGroupName: targetGroup.name,
    targetInviteCode: input.targetInviteCode.trim().toUpperCase(),
    requestedByUid: input.requestedByUid,
    requestedByName: input.requestedByName,
    status: 'pending',
    createdAt: Date.now(),
  });
}

export async function respondToConnectRequest(
  request: ConnectRequest,
  action: 'accepted' | 'rejected',
  reviewerUid: string
): Promise<void> {
  const requestRef = doc(getDb(), 'connectRequests', request.id);
  const fromGroupRef = doc(getDb(), 'familyGroups', request.fromGroupId);
  const toGroupRef = doc(getDb(), 'familyGroups', request.toGroupId);

  const batch = writeBatch(getDb());
  batch.update(requestRef, {
    status: action,
    reviewedByUid: reviewerUid,
    reviewedAt: Date.now(),
  });

  if (action === 'accepted') {
    // Only read the groups when needed: an admin cannot see the other family,
    // and rejecting a request must still work.
    const [fromSnap, toSnap] = await Promise.all([getDoc(fromGroupRef), getDoc(toGroupRef)]);
    if (!fromSnap.exists() || !toSnap.exists()) {
      throw new Error('One or both family groups no longer exist.');
    }
    const fromMembers = (fromSnap.data()?.memberUids ?? []) as string[];
    const toMembers = (toSnap.data()?.memberUids ?? []) as string[];
    batch.update(fromGroupRef, {
      connectedGroupIds: arrayUnion(request.toGroupId),
      memberUids: arrayUnion(...toMembers),
    });
    batch.update(toGroupRef, {
      connectedGroupIds: arrayUnion(request.fromGroupId),
      memberUids: arrayUnion(...fromMembers),
    });
  }

  await batch.commit();
}

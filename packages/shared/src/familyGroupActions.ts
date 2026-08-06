import {
  arrayRemove,
  doc,
  getDoc,
  writeBatch,
} from 'firebase/firestore';
import { getDb } from './firebaseConfig';
import { familyMemberDocId } from './constants';

export async function leaveFamilyGroup(uid: string, groupId: string): Promise<void> {
  const groupRef = doc(getDb(), 'familyGroups', groupId);
  const groupSnap = await getDoc(groupRef);
  if (!groupSnap.exists()) {
    throw new Error('Group not found.');
  }

  const group = groupSnap.data();
  if (group.adminUid === uid) {
    throw new Error('Admins cannot leave. Transfer admin to another member first.');
  }

  if (!(group.memberUids ?? []).includes(uid)) {
    throw new Error('You are not a member of this group.');
  }

  const batch = writeBatch(getDb());
  batch.update(groupRef, {
    memberUids: arrayRemove(uid),
  });
  batch.delete(doc(getDb(), 'familyMembers', familyMemberDocId(uid, groupId)));
  await batch.commit();
}

export async function transferGroupAdmin(
  groupId: string,
  currentAdminUid: string,
  newAdminUid: string
): Promise<void> {
  if (currentAdminUid === newAdminUid) {
    throw new Error('Select a different member to transfer admin to.');
  }

  const groupRef = doc(getDb(), 'familyGroups', groupId);
  const groupSnap = await getDoc(groupRef);
  if (!groupSnap.exists()) {
    throw new Error('Group not found.');
  }

  const group = groupSnap.data();
  if (group.adminUid !== currentAdminUid) {
    throw new Error('Only the current admin can transfer ownership.');
  }

  if (!(group.memberUids ?? []).includes(newAdminUid)) {
    throw new Error('That person is not a member of this group.');
  }

  const currentAdminMemberId = familyMemberDocId(currentAdminUid, groupId);
  const newAdminMemberId = familyMemberDocId(newAdminUid, groupId);
  const currentAdminMemberRef = doc(getDb(), 'familyMembers', currentAdminMemberId);
  const newAdminMemberRef = doc(getDb(), 'familyMembers', newAdminMemberId);

  const [currentMemberSnap, newMemberSnap] = await Promise.all([
    getDoc(currentAdminMemberRef),
    getDoc(newAdminMemberRef),
  ]);

  if (!newMemberSnap.exists()) {
    throw new Error('Could not find the new admin membership.');
  }

  const batch = writeBatch(getDb());
  batch.update(groupRef, { adminUid: newAdminUid });
  batch.update(newAdminMemberRef, {
    role: 'admin',
    relationship: 'admin',
    relationshipPending: false,
  });

  if (currentMemberSnap.exists()) {
    batch.update(currentAdminMemberRef, {
      role: 'member',
      relationship: 'cousin',
      relationshipPending: true,
    });
  }

  await batch.commit();
}

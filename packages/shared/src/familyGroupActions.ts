import {
  arrayRemove,
  collection,
  doc,
  DocumentReference,
  getDocFromServer,
  getDocsFromServer,
  query,
  runTransaction,
  Transaction,
  where,
} from 'firebase/firestore';
import { getDb } from './firebaseConfig';
import { familyMemberDocId, generateInviteCode } from './constants';
import { normalizeInviteCode } from './inviteCodeIndex';
import { FamilyGroup, FamilyMember } from './types';

// The same steps as the app's `firestore_service.dart`. Keep the two together.
// They are transactions because a batch made without a connection is saved up
// and applied later, which nobody expects here.

const groupRef = (groupId: string) => doc(getDb(), 'familyGroups', groupId);
const memberRef = (uid: string, groupId: string) =>
  doc(getDb(), 'familyMembers', familyMemberDocId(uid, groupId));

const ADMIN_MEMBERSHIP = { role: 'admin', relationship: 'admin', relationshipPending: false };

async function groupIn(tx: Transaction, groupId: string): Promise<FamilyGroup> {
  const snap = await tx.get(groupRef(groupId));
  if (!snap.exists()) throw new Error('This family no longer exists.');
  return { ...snap.data(), id: snap.id } as FamilyGroup;
}

async function groupRunBy(tx: Transaction, groupId: string, adminUid: string) {
  const group = await groupIn(tx, groupId);
  if (group.adminUid !== adminUid) throw new Error('Only the family admin can do this.');
  return group;
}

/** The new admin's membership, once it is certain they are still in the family. */
async function successorIn(tx: Transaction, group: FamilyGroup, uid: string) {
  const ref = memberRef(uid, group.id);
  const snap = await tx.get(ref);
  if (!snap.exists() || !group.memberUids.includes(uid)) {
    throw new Error('That person is no longer in this family.');
  }
  return ref;
}

/**
 * The lookup entry for the family's current code, if it has one. Deleting an
 * entry that isn't there is refused by the security rules.
 */
async function codeIndexIn(tx: Transaction, group: FamilyGroup) {
  const code = normalizeInviteCode(group.inviteCode ?? '');
  if (!code) return null;
  const snap = await tx.get(doc(getDb(), 'inviteCodeIndex', code));
  return snap.data()?.groupId === group.id ? snap.ref : null;
}

/**
 * The family's own people, straight from the server. People who are only here
 * through a linked family are left out.
 */
export async function fetchFamilyPeople(groupId: string): Promise<FamilyMember[]> {
  const [group, members] = await Promise.all([
    getDocFromServer(groupRef(groupId)),
    getDocsFromServer(query(collection(getDb(), 'familyMembers'), where('groupId', '==', groupId))),
  ]);
  const roster: string[] = group.data()?.memberUids ?? [];
  return members.docs
    .map((d) => ({ ...d.data(), id: d.id }) as FamilyMember)
    .filter((m) => roster.includes(m.uid));
}

/**
 * Leaves a family. An admin must name `newAdminUid` to take over, unless nobody
 * else is left. Then the family is archived: everything in it is kept, and
 * FamilyLine support can bring it back.
 */
export async function leaveFamilyGroup(
  uid: string,
  group: FamilyGroup,
  newAdminUid?: string
): Promise<void> {
  const onlyLinkedThroughThis = await linkedOnlyThrough(group, uid);
  if (group.adminUid === uid && !newAdminUid) {
    const people = await fetchFamilyPeople(group.id);
    if (people.some((m) => m.uid !== uid)) {
      throw new Error('Someone else is in this family now. Please choose a new admin first.');
    }
  }

  await runTransaction(getDb(), async (tx) => {
    const current = await groupIn(tx, group.id);
    const ownRef = memberRef(uid, group.id);
    const ownSnap = await tx.get(ownRef);

    if (current.adminUid !== uid) {
      tx.update(groupRef(group.id), { memberUids: arrayRemove(uid) });
      if (ownSnap.exists()) tx.delete(ownRef);
    } else if (newAdminUid) {
      const successor = await successorIn(tx, current, newAdminUid);
      tx.update(groupRef(group.id), { adminUid: newAdminUid, memberUids: arrayRemove(uid) });
      tx.update(successor, ADMIN_MEMBERSHIP);
      if (ownSnap.exists()) tx.delete(ownRef);
    } else if (group.adminUid !== uid) {
      throw new Error('You’re the family admin now. Please choose a new admin first.');
    } else {
      const code = await codeIndexIn(tx, current);
      tx.update(groupRef(group.id), { archived: true });
      // Nobody should be able to join a family that is closed.
      if (code) tx.delete(code);
    }

    for (const linked of onlyLinkedThroughThis) {
      tx.update(linked, { memberUids: arrayRemove(uid) });
    }
  });
}

/**
 * Linking two families puts everyone on both lists. These are the linked
 * families `uid` would keep seeing after leaving `group` without having any
 * other reason to be in them.
 */
async function linkedOnlyThrough(group: FamilyGroup, uid: string): Promise<DocumentReference[]> {
  const linkedIds = group.connectedGroupIds ?? [];
  if (linkedIds.length === 0) return [];

  const memberships = await getDocsFromServer(
    query(collection(getDb(), 'familyMembers'), where('uid', '==', uid))
  );
  const own = new Set(memberships.docs.map((m) => m.data().groupId as string));
  // Older accounts can lack a record; never take those out by guesswork.
  if (!own.has(group.id)) return [];

  const families = await getDocsFromServer(
    query(collection(getDb(), 'familyGroups'), where('memberUids', 'array-contains', uid))
  );
  return families.docs
    .filter((d) => {
      const connected: string[] = d.data().connectedGroupIds ?? [];
      return (
        linkedIds.includes(d.id) &&
        !own.has(d.id) &&
        d.data().adminUid !== uid &&
        !connected.some((id) => id !== group.id && own.has(id))
      );
    })
    .map((d) => d.ref);
}

/**
 * Takes someone out of the family. The family code changes with it, or they
 * could walk straight back in with the one they already have.
 */
export async function removeFamilyMember(
  groupId: string,
  adminUid: string,
  memberUid: string
): Promise<void> {
  if (memberUid === adminUid) {
    throw new Error('To leave the family yourself, choose “Leave this family”.');
  }
  const newCode = generateInviteCode();
  await runTransaction(getDb(), async (tx) => {
    const group = await groupRunBy(tx, groupId, adminUid);
    const member = memberRef(memberUid, groupId);
    const memberSnap = await tx.get(member);
    const oldCode = await codeIndexIn(tx, group);

    tx.update(groupRef(groupId), { memberUids: arrayRemove(memberUid), inviteCode: newCode });
    if (memberSnap.exists()) tx.delete(member);
    if (oldCode) tx.delete(oldCode);
    tx.set(doc(getDb(), 'inviteCodeIndex', newCode), {
      groupId,
      groupName: group.name,
      adminUid,
      createdAt: Date.now(),
    });
  });
}

/**
 * Makes someone else the admin. The old admin stays as a member and is asked
 * how they are related, because "admin" was stored in its place.
 */
export async function transferGroupAdmin(
  groupId: string,
  currentAdminUid: string,
  newAdminUid: string
): Promise<void> {
  if (currentAdminUid === newAdminUid) {
    throw new Error('Please choose someone else to be the admin.');
  }
  await runTransaction(getDb(), async (tx) => {
    const group = await groupRunBy(tx, groupId, currentAdminUid);
    const successor = await successorIn(tx, group, newAdminUid);
    const oldAdmin = memberRef(currentAdminUid, groupId);
    const oldSnap = await tx.get(oldAdmin);

    tx.update(groupRef(groupId), { adminUid: newAdminUid });
    tx.update(successor, ADMIN_MEMBERSHIP);
    if (oldSnap.exists()) {
      tx.update(oldAdmin, { role: 'member', relationship: 'cousin', relationshipPending: true });
    }
  });
}

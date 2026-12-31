import { collection, doc, getDocs, query, updateDoc, where, writeBatch } from 'firebase/firestore';
import { getDb } from './firebaseConfig';
import { Relationship } from './relationships';

export async function assignMemberRelationship(
  memberId: string,
  relationship: Relationship
): Promise<void> {
  if (relationship === 'admin') {
    throw new Error('Use group admin role instead of admin relationship.');
  }

  await updateDoc(doc(getDb(), 'familyMembers', memberId), {
    relationship,
    relationshipPending: false,
  });
}

/** Relatives see the name and phone stored on each family roster, not the profile. */
export async function updateNameOnFamilyRosters(
  uid: string,
  patch: { displayName?: string; phone?: string }
): Promise<void> {
  const memberships = await getDocs(
    query(collection(getDb(), 'familyMembers'), where('uid', '==', uid))
  );
  const batch = writeBatch(getDb());
  memberships.docs.forEach((member) => batch.update(member.ref, patch));
  await batch.commit();
}

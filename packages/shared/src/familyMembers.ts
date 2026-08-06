import { doc, updateDoc } from 'firebase/firestore';
import { getDb } from './firebaseConfig';
import { Relationship } from './types';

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

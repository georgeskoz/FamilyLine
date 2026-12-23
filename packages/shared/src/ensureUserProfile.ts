import { doc, getDoc, setDoc } from 'firebase/firestore';
import { User as FirebaseUser } from 'firebase/auth';
import { getDb } from './firebaseConfig';
import { updateNameOnFamilyRosters } from './familyMembers';
import { User } from './types';
import { minorFieldsFromDateOfBirth } from './minorProtection';

/** Create a users/{uid} profile if missing; merge fields when updating. */
export async function ensureUserProfile(
  firebaseUser: FirebaseUser,
  patch: Partial<Omit<User, 'uid'>> = {}
): Promise<void> {
  const ref = doc(getDb(), 'users', firebaseUser.uid);
  const existing = await getDoc(ref);

  if (!existing.exists()) {
    const { dateOfBirth: dob, ...restPatch } = patch;
    const minorData =
      dob !== undefined ? minorFieldsFromDateOfBirth(dob) : { isMinor: patch.isMinor ?? false };

    await setDoc(ref, {
      uid: firebaseUser.uid,
      displayName:
        patch.displayName ??
        firebaseUser.displayName ??
        firebaseUser.email?.split('@')[0] ??
        'New User',
      phone: patch.phone ?? firebaseUser.phoneNumber ?? '',
      email: patch.email ?? firebaseUser.email ?? '',
      photoURL: patch.photoURL ?? firebaseUser.photoURL ?? '',
      role: patch.role ?? 'member',
      createdAt: patch.createdAt ?? Date.now(),
      status: patch.status ?? 'active',
      dateOfBirth: dob ?? '',
      ...restPatch,
      ...minorData,
    });
    return;
  }

  if (Object.keys(patch).length > 0) {
    const mergeData = {
      ...patch,
      ...(patch.dateOfBirth !== undefined ? minorFieldsFromDateOfBirth(patch.dateOfBirth) : {}),
    };
    await setDoc(ref, mergeData, { merge: true });

    const { displayName, phone } = patch;
    if (displayName !== undefined || phone !== undefined) {
      await updateNameOnFamilyRosters(firebaseUser.uid, {
        ...(displayName !== undefined ? { displayName } : {}),
        ...(phone !== undefined ? { phone } : {}),
      });
    }
  }
}

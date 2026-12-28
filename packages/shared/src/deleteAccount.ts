import {
  deleteUser,
  EmailAuthProvider,
  reauthenticateWithCredential,
  User as FirebaseUser,
} from 'firebase/auth';
import { doc, getDoc, writeBatch } from 'firebase/firestore';
import { getDb } from './firebaseConfig';

/** Whether `deleteAccount` needs the person's password. */
export const hasPassword = (user: FirebaseUser) =>
  user.providerData.some((provider) => provider.providerId === 'password');

/**
 * Deletes the sign-in for good. That starts `eraseDeletedAccount` in
 * `functions/`, which removes everything stored about the person.
 *
 * Firebase only allows this soon after signing in. Without a password to prove
 * it, `auth/requires-recent-login` means signing in again first.
 */
export async function deleteAccount(user: FirebaseUser, password?: string): Promise<void> {
  if (password && user.email) {
    await reauthenticateWithCredential(user, EmailAuthProvider.credential(user.email, password));
  }
  await unlistPhoneNumber(user.uid);
  await deleteUser(user);
}

/**
 * The server also does this, but nobody should reach a deleted account in the
 * meantime. It must not keep anyone from deleting theirs.
 */
async function unlistPhoneNumber(uid: string): Promise<void> {
  try {
    const db = getDb();
    const profile = doc(db, 'users', uid);
    const number = (await getDoc(profile)).data()?.directoryNumber;
    if (!number) return;
    const entry = await getDoc(doc(db, 'phoneDirectory', number));
    const batch = writeBatch(db);
    batch.update(profile, { directoryNumber: '' });
    if (entry.data()?.uid === uid) batch.delete(entry.ref);
    await batch.commit();
  } catch (err) {
    console.error('[account] could not unlist the phone number:', err);
  }
}

import {
  collection,
  doc,
  getDocs,
  query,
  where,
  writeBatch,
} from 'firebase/firestore';
import { updateProfile, User as FirebaseUser } from 'firebase/auth';
import { getDownloadURL, ref, uploadBytes } from 'firebase/storage';
import { getDb, getStorageInstance } from './firebaseConfig';
import { ensureUserProfile } from './ensureUserProfile';

const MAX_AVATAR_BYTES = 5 * 1024 * 1024;

export async function uploadProfilePhoto(
  firebaseUser: FirebaseUser,
  file: File
): Promise<string> {
  if (!file.type.startsWith('image/')) {
    throw new Error('Please choose an image file.');
  }
  if (file.size > MAX_AVATAR_BYTES) {
    throw new Error('Image must be 5MB or smaller.');
  }

  const uid = firebaseUser.uid;
  const storageRef = ref(getStorageInstance(), `users/${uid}/avatar.jpg`);
  await uploadBytes(storageRef, file, {
    contentType: file.type || 'image/jpeg',
    customMetadata: { uploadedAt: String(Date.now()) },
  });

  const photoURL = await getDownloadURL(storageRef);

  await updateProfile(firebaseUser, { photoURL });
  await ensureUserProfile(firebaseUser, { photoURL });

  const memberships = await getDocs(
    query(collection(getDb(), 'familyMembers'), where('uid', '==', uid))
  );
  if (!memberships.empty) {
    const batch = writeBatch(getDb());
    memberships.docs.forEach((memberDoc) => {
      batch.update(memberDoc.ref, { photoURL });
    });
    await batch.commit();
  }

  return photoURL;
}

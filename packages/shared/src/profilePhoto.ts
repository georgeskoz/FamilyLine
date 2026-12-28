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
import { describeMediaFile, describeUploadError } from './mediaUpload';

const MAX_AVATAR_BYTES = 5 * 1024 * 1024;

export async function uploadProfilePhoto(
  firebaseUser: FirebaseUser,
  file: File
): Promise<string> {
  const media = describeMediaFile(file);
  if (media?.kind !== 'photo') {
    throw new Error('Please choose an image file.');
  }
  if (file.size > MAX_AVATAR_BYTES) {
    throw new Error('Image must be 5MB or smaller.');
  }

  const uid = firebaseUser.uid;
  const storageRef = ref(getStorageInstance(), `users/${uid}/avatar.jpg`);
  let photoURL: string;
  try {
    await uploadBytes(storageRef, file, {
      contentType: media.contentType,
      customMetadata: { uploadedAt: String(Date.now()) },
    });
    photoURL = await getDownloadURL(storageRef);
  } catch (err) {
    console.error('[upload] profile photo failed:', err);
    throw new Error(describeUploadError(err));
  }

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

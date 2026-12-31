import { collection, doc, getDocs, query, where, writeBatch } from 'firebase/firestore';
import { updateProfile, User as FirebaseUser } from 'firebase/auth';
import { getDownloadURL, ref, uploadBytes } from 'firebase/storage';
import { getDb, getStorageInstance } from './firebaseConfig';
import { describeMediaFile, describeUploadError } from './mediaUpload';

const MAX_AVATAR_BYTES = 5 * 1024 * 1024;
const LONGEST_SIDE = 480;
/** Every relative downloads this with the family list, so it stays small. */
const MAX_INLINE_LENGTH = 80 * 1024;

/**
 * The photo if it is short enough to copy into a chat or a link, or nothing.
 * Until online file storage exists, a small picture is saved as text (a `data:`
 * address) in `photoURL`; read those from the family roster instead.
 */
export function linkablePhoto(photo: string | null | undefined): string {
  return !photo || photo.startsWith('data:') ? '' : photo;
}

/** A small JPEG of the picture as a `data:` address. */
async function inlinePhoto(file: File): Promise<string> {
  const picture = await createImageBitmap(file);
  const scale = Math.min(1, LONGEST_SIDE / Math.max(picture.width, picture.height));
  const canvas = document.createElement('canvas');
  canvas.width = Math.max(1, Math.round(picture.width * scale));
  canvas.height = Math.max(1, Math.round(picture.height * scale));
  const context = canvas.getContext('2d');
  if (!context) throw new Error('No canvas');
  // JPEG has no see-through parts; they would turn black.
  context.fillStyle = '#fff';
  context.fillRect(0, 0, canvas.width, canvas.height);
  context.imageSmoothingQuality = 'high';
  context.drawImage(picture, 0, 0, canvas.width, canvas.height);
  picture.close();
  for (let quality = 0.75; ; quality -= 0.15) {
    const text = canvas.toDataURL('image/jpeg', quality);
    if (text.length <= MAX_INLINE_LENGTH || quality <= 0.3) return text;
  }
}

/** Uploads the picture, or makes a small copy to save with the profile. */
async function storePhoto(uid: string, file: File, contentType: string): Promise<string> {
  try {
    const storageRef = ref(getStorageInstance(), `users/${uid}/avatar.jpg`);
    await uploadBytes(storageRef, file, {
      contentType,
      customMetadata: { uploadedAt: String(Date.now()) },
    });
    return await getDownloadURL(storageRef);
  } catch (err) {
    console.error('[upload] profile photo failed, saving a small copy:', err);
    try {
      return await inlinePhoto(file);
    } catch (copyErr) {
      console.error('[upload] could not make a small copy:', copyErr);
      throw new Error(describeUploadError(err));
    }
  }
}

export async function uploadProfilePhoto(firebaseUser: FirebaseUser, file: File): Promise<string> {
  const media = describeMediaFile(file);
  if (media?.kind !== 'photo') {
    throw new Error('Please choose an image file.');
  }
  if (file.size > MAX_AVATAR_BYTES) {
    throw new Error('Image must be 5MB or smaller.');
  }

  const uid = firebaseUser.uid;
  const photoURL = await storePhoto(uid, file, media.contentType);

  // The sign-in account only has room for a web address.
  if (linkablePhoto(photoURL)) await updateProfile(firebaseUser, { photoURL });

  const memberships = await getDocs(
    query(collection(getDb(), 'familyMembers'), where('uid', '==', uid))
  );
  const batch = writeBatch(getDb());
  batch.set(doc(getDb(), 'users', uid), { photoURL }, { merge: true });
  memberships.docs.forEach((member) => batch.update(member.ref, { photoURL }));
  await batch.commit();

  return photoURL;
}

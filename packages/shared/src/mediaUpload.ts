import { FirebaseError } from 'firebase/app';
import { getDownloadURL, ref, uploadBytesResumable } from 'firebase/storage';
import { getStorageInstance } from './firebaseConfig';

/** Matches the limit in storage.rules. */
export const MAX_MEDIA_BYTES = 500 * 1024 * 1024;

const TYPE_BY_EXTENSION: Record<string, string> = {
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  png: 'image/png',
  gif: 'image/gif',
  webp: 'image/webp',
  heic: 'image/heic',
  heif: 'image/heif',
  mp4: 'video/mp4',
  m4v: 'video/mp4',
  mov: 'video/quicktime',
  webm: 'video/webm',
};

const EXTENSION_BY_TYPE: Record<string, string> = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/gif': 'gif',
  'image/webp': 'webp',
  'image/heic': 'heic',
  'image/heif': 'heif',
  'video/mp4': 'mp4',
  'video/quicktime': 'mov',
  'video/webm': 'webm',
  'audio/mp4': 'm4a',
  'audio/webm': 'webm',
  'audio/ogg': 'ogg',
};

// MP4 with H.264/AAC comes first because iPhones cannot play WebM. Browsers
// that can only record WebM still work, but only for people on the website.
const RECORDER_TYPES = {
  voice: ['audio/mp4;codecs=mp4a.40.2', 'audio/mp4', 'audio/webm;codecs=opus', 'audio/webm'],
  video: [
    'video/mp4;codecs=avc1.42E01E,mp4a.40.2',
    'video/mp4;codecs=avc1.64003E,mp4a.40.2',
    'video/mp4',
    'video/webm',
  ],
};

const baseType = (type: string) => type.split(';')[0].trim().toLowerCase();

/** Best recording format this browser supports, or undefined for its default. */
export function pickRecorderMimeType(kind: 'voice' | 'video'): string | undefined {
  return RECORDER_TYPES[kind].find((type) => MediaRecorder.isTypeSupported(type));
}

/**
 * What a chosen file really is. Browsers leave `type` empty for formats they
 * don't know, such as iPhone HEIC photos on Windows, so fall back to the name.
 */
export function describeMediaFile(
  file: Pick<File, 'name' | 'type'>
): { kind: 'photo' | 'video'; contentType: string } | null {
  const extension = file.name.includes('.')
    ? file.name.split('.').pop()!.toLowerCase()
    : '';
  const contentType = baseType(file.type) || TYPE_BY_EXTENSION[extension] || '';
  if (contentType === 'image/svg+xml') return null;
  if (contentType.startsWith('image/')) return { kind: 'photo', contentType };
  if (contentType.startsWith('video/')) return { kind: 'video', contentType };
  return null;
}

/** Plain-language reason an upload failed. */
export function describeUploadError(err: unknown): string {
  const code = err instanceof FirebaseError ? err.code.replace('storage/', '') : '';
  switch (code) {
    case 'object-not-found':
    case 'bucket-not-found':
    case 'project-not-found':
      return 'Photo and video storage is not switched on for FamilyLine yet, so nothing was uploaded.';
    case 'unauthorized':
    case 'unauthenticated':
      return 'You do not have permission to upload here. Sign in again and retry.';
    case 'quota-exceeded':
      return 'FamilyLine storage is full or has reached its limit for now.';
    case 'retry-limit-exceeded':
      return 'The connection was lost during the upload. Check your internet and try again.';
    default:
      return err instanceof Error && err.message ? err.message : 'Upload failed. Please try again.';
  }
}

/**
 * Uploads to `{pathWithoutExtension}.{ext}` and returns the download URL.
 * Throws an Error whose message can be shown to the person.
 */
export async function uploadMedia(
  pathWithoutExtension: string,
  data: Blob,
  mimeType: string
): Promise<string> {
  if (data.size === 0) throw new Error('That file is empty. Please try another one.');
  if (data.size >= MAX_MEDIA_BYTES) {
    throw new Error('That file is too large. The limit is 500 MB.');
  }
  const contentType = baseType(mimeType);
  const extension =
    EXTENSION_BY_TYPE[contentType] ??
    (contentType.split('/')[1] ?? '').replace(/[^a-z0-9]/g, '');
  try {
    const storageRef = ref(getStorageInstance(), `${pathWithoutExtension}.${extension || 'bin'}`);
    await uploadBytesResumable(storageRef, data, { contentType });
    return await getDownloadURL(storageRef);
  } catch (err) {
    console.error('[upload] failed:', err);
    throw new Error(describeUploadError(err));
  }
}

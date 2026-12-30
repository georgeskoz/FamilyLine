import { cert, getApps, initializeApp, type App } from 'firebase-admin/app';
import { initializeFirestore, type Firestore } from 'firebase-admin/firestore';

/**
 * Server only: this account can read and change everything. The key is the
 * whole JSON file from Firebase, kept in Vercel's settings.
 *
 * Stay on firebase-admin 13. Version 14 crashes on Vercel, where `require` can't
 * load ES modules. Check an update with NODE_OPTIONS=--no-experimental-require-module.
 */
export const isAdminConfigured = () => Boolean(process.env.FIREBASE_SERVICE_ACCOUNT);

export function getAdminApp(): App {
  const [existing] = getApps();
  if (existing) return existing;
  const account = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT ?? '');
  return initializeApp({ credential: cert(account), projectId: account.project_id });
}

/** Over plain HTTPS, which starts faster when the server was asleep. */
export const getAdminDb = (): Firestore => initializeFirestore(getAdminApp(), { preferRest: true });

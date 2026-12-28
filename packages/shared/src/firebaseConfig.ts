import { initializeApp, getApps, FirebaseApp, FirebaseOptions } from 'firebase/app';
import { getAuth, Auth } from 'firebase/auth';
import { getFirestore, Firestore } from 'firebase/firestore';
import { getDatabase, Database } from 'firebase/database';
import { getStorage, FirebaseStorage } from 'firebase/storage';
import { getFunctions, Functions } from 'firebase/functions';
import { getAnalytics, Analytics } from 'firebase/analytics';
import { getFirebasePublicEnv, isFirebaseConfigured } from './firebaseEnv';

function buildFirebaseConfig(): FirebaseOptions {
  const env = getFirebasePublicEnv();
  const config: FirebaseOptions = {
    apiKey: env.apiKey,
    authDomain: env.authDomain,
    projectId: env.projectId,
    storageBucket: env.storageBucket,
    messagingSenderId: env.messagingSenderId,
    appId: env.appId,
    databaseURL: env.databaseURL,
  };

  if (env.measurementId) {
    config.measurementId = env.measurementId;
  }

  return config;
}

function getFirebaseApp(): FirebaseApp {
  if (!isFirebaseConfigured()) {
    throw new Error(
      'Firebase is not configured. Add your project credentials to apps/web/.env.local and apps/admin/.env.local, then restart the dev server.'
    );
  }
  if (getApps().length === 0) {
    return initializeApp(buildFirebaseConfig());
  }
  return getApps()[0];
}

let appInstance: FirebaseApp | undefined;
let authInstance: Auth | undefined;
let dbInstance: Firestore | undefined;
let rtdbInstance: Database | undefined;
let storageInstance: FirebaseStorage | undefined;
let analyticsInstance: Analytics | null | undefined;

export function getAuthInstance(): Auth {
  if (!authInstance) {
    if (!appInstance) appInstance = getFirebaseApp();
    authInstance = getAuth(appInstance);
  }
  return authInstance;
}

export function getDb(): Firestore {
  if (!dbInstance) {
    if (!appInstance) appInstance = getFirebaseApp();
    dbInstance = getFirestore(appInstance);
  }
  return dbInstance;
}

export function getRtdb(): Database {
  if (!rtdbInstance) {
    if (!appInstance) appInstance = getFirebaseApp();
    rtdbInstance = getDatabase(appInstance);
  }
  return rtdbInstance;
}

export function getStorageInstance(): FirebaseStorage {
  if (!storageInstance) {
    if (!appInstance) appInstance = getFirebaseApp();
    storageInstance = getStorage(appInstance);
  }
  return storageInstance;
}

export function getFunctionsInstance(): Functions {
  return getFunctions(getAppInstance());
}

export function getAnalyticsInstance(): Analytics | null {
  if (typeof window === 'undefined') {
    return null;
  }
  if (analyticsInstance !== undefined) {
    return analyticsInstance;
  }
  const { measurementId } = getFirebasePublicEnv();
  if (!measurementId) {
    analyticsInstance = null;
    return null;
  }
  if (!appInstance) appInstance = getFirebaseApp();
  analyticsInstance = getAnalytics(appInstance);
  return analyticsInstance;
}

export function getAppInstance(): FirebaseApp {
  if (!appInstance) appInstance = getFirebaseApp();
  return appInstance;
}

export { isFirebaseConfigured, buildFirebaseConfig, getFirebasePublicEnv };

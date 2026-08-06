const PLACEHOLDER_PREFIXES = ['your_', 'YOUR_'];

function isValidEnvValue(value: string | undefined): boolean {
  if (!value || value.trim().length === 0) return false;
  return !PLACEHOLDER_PREFIXES.some((prefix) => value.startsWith(prefix));
}

/** Static env reads — required so Next.js inlines values in the client bundle. */
export function getFirebasePublicEnv() {
  return {
    apiKey: process.env.NEXT_PUBLIC_FIREBASE_API_KEY?.trim() ?? '',
    authDomain: process.env.NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN?.trim() ?? '',
    projectId: process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID?.trim() ?? '',
    storageBucket: process.env.NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET?.trim() ?? '',
    messagingSenderId: process.env.NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID?.trim() ?? '',
    appId: process.env.NEXT_PUBLIC_FIREBASE_APP_ID?.trim() ?? '',
    databaseURL: process.env.NEXT_PUBLIC_FIREBASE_DATABASE_URL?.trim() ?? '',
    measurementId: process.env.NEXT_PUBLIC_FIREBASE_MEASUREMENT_ID?.trim() ?? '',
  };
}

export function isFirebaseConfigured(): boolean {
  const env = getFirebasePublicEnv();
  return (
    isValidEnvValue(env.apiKey) &&
    isValidEnvValue(env.authDomain) &&
    isValidEnvValue(env.projectId) &&
    isValidEnvValue(env.storageBucket) &&
    isValidEnvValue(env.messagingSenderId) &&
    isValidEnvValue(env.appId) &&
    isValidEnvValue(env.databaseURL)
  );
}

export function getMissingFirebaseEnvKeys(): string[] {
  const env = getFirebasePublicEnv();
  const keys: string[] = [];
  if (!isValidEnvValue(env.apiKey)) keys.push('NEXT_PUBLIC_FIREBASE_API_KEY');
  if (!isValidEnvValue(env.authDomain)) keys.push('NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN');
  if (!isValidEnvValue(env.projectId)) keys.push('NEXT_PUBLIC_FIREBASE_PROJECT_ID');
  if (!isValidEnvValue(env.storageBucket)) keys.push('NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET');
  if (!isValidEnvValue(env.messagingSenderId)) keys.push('NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID');
  if (!isValidEnvValue(env.appId)) keys.push('NEXT_PUBLIC_FIREBASE_APP_ID');
  if (!isValidEnvValue(env.databaseURL)) keys.push('NEXT_PUBLIC_FIREBASE_DATABASE_URL');
  return keys;
}

export const FIREBASE_PUBLIC_ENV_KEYS = [
  'NEXT_PUBLIC_FIREBASE_API_KEY',
  'NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN',
  'NEXT_PUBLIC_FIREBASE_PROJECT_ID',
  'NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET',
  'NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID',
  'NEXT_PUBLIC_FIREBASE_APP_ID',
  'NEXT_PUBLIC_FIREBASE_DATABASE_URL',
  'NEXT_PUBLIC_FIREBASE_MEASUREMENT_ID',
] as const;

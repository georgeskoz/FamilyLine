import { initializeApp, deleteApp, getApps, getApp } from 'firebase/app';
import {
  getAuth,
  createUserWithEmailAndPassword,
  updateProfile,
  signOut,
} from 'firebase/auth';
import { getFirestore, doc, setDoc, updateDoc } from 'firebase/firestore';
import { getDb, getFirebasePublicEnv, UserRole, UserStatus } from '@familyline/shared';
import { calcAge } from './normalize';

const SECONDARY_APP_NAME = 'AdminUserCreator';

export interface CreateUserInput {
  displayName: string;
  email: string;
  phone: string;
  password: string;
  role: UserRole;
  dateOfBirth: string;
  status: UserStatus;
}

async function getSecondaryApp() {
  const existing = getApps().find((a) => a.name === SECONDARY_APP_NAME);
  if (existing) {
    await deleteApp(existing);
  }

  const env = getFirebasePublicEnv();
  return initializeApp(
    {
      apiKey: env.apiKey,
      authDomain: env.authDomain,
      projectId: env.projectId,
      storageBucket: env.storageBucket,
      messagingSenderId: env.messagingSenderId,
      appId: env.appId,
      databaseURL: env.databaseURL,
    },
    SECONDARY_APP_NAME
  );
}

export async function createUserAccount(input: CreateUserInput): Promise<string> {
  const app = await getSecondaryApp();

  try {
    const auth = getAuth(app);
    const db = getFirestore(app);

    const cred = await createUserWithEmailAndPassword(
      auth,
      input.email.trim(),
      input.password
    );
    const uid = cred.user.uid;

    await updateProfile(cred.user, { displayName: input.displayName.trim() });

    const age = calcAge(input.dateOfBirth);
    const isMinor = age !== null && age < 18;

    await setDoc(doc(db, 'users', uid), {
      uid,
      displayName: input.displayName.trim(),
      email: input.email.trim(),
      phone: input.phone.trim(),
      photoURL: '',
      role: 'member',
      dateOfBirth: input.dateOfBirth,
      isMinor,
      status: 'active',
      suspended: false,
      createdAt: Date.now(),
    });

    // New accounts may only create themselves as active members. The signed-in
    // super admin then grants anything else.
    if (input.role !== 'member' || input.status !== 'active') {
      await updateDoc(doc(getDb(), 'users', uid), {
        role: input.role,
        status: input.status,
        suspended: input.status === 'suspended',
      });
    }

    await signOut(auth);
    return uid;
  } finally {
    try {
      await deleteApp(getApp(SECONDARY_APP_NAME));
    } catch {
      await deleteApp(app);
    }
  }
}

export function getFirebaseAuthErrorMessage(code: string): string {
  switch (code) {
    case 'auth/email-already-in-use':
      return 'This email is already registered.';
    case 'auth/invalid-email':
      return 'Invalid email address.';
    case 'auth/weak-password':
      return 'Password must be at least 6 characters.';
    default:
      return 'Failed to create user. Please try again.';
  }
}

'use client';

import { createContext, useContext, ReactNode } from 'react';
import { useAuth } from '@familyline/shared';
import { User } from '@familyline/shared';
import { User as FirebaseUser } from 'firebase/auth';

interface AuthContextValue {
  firebaseUser: FirebaseUser | null;
  userProfile: User | null;
  loading: boolean;
  profileError: string | null;
}

const AuthContext = createContext<AuthContextValue>({
  firebaseUser: null,
  userProfile: null,
  loading: true,
  profileError: null,
});

export function AuthProvider({ children }: { children: ReactNode }) {
  const auth = useAuth();
  return <AuthContext.Provider value={auth}>{children}</AuthContext.Provider>;
}

export function useAuthContext() {
  return useContext(AuthContext);
}

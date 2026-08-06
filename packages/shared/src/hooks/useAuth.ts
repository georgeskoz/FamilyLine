'use client';

import { useState, useEffect } from 'react';
import { onAuthStateChanged, User as FirebaseUser } from 'firebase/auth';
import { doc, onSnapshot } from 'firebase/firestore';
import { getAuthInstance, getDb } from '../firebaseConfig';
import { ensureUserProfile } from '../ensureUserProfile';
import { User } from '../types';

export function useAuth() {
  const [firebaseUser, setFirebaseUser] = useState<FirebaseUser | null>(null);
  const [userProfile, setUserProfile] = useState<User | null>(null);
  const [loading, setLoading] = useState(true);
  const [profileError, setProfileError] = useState<string | null>(null);

  useEffect(() => {
    let unsubProfile: (() => void) | undefined;

    const unsubscribeAuth = onAuthStateChanged(getAuthInstance(), (user) => {
      unsubProfile?.();
      unsubProfile = undefined;
      setFirebaseUser(user);
      setProfileError(null);

      if (!user) {
        setUserProfile(null);
        setLoading(false);
        return;
      }

      void ensureUserProfile(user, {
        email: user.email ?? '',
        displayName: user.displayName ?? undefined,
      }).catch((err) => {
        console.warn('[useAuth] ensureUserProfile failed:', err);
      });

      unsubProfile = onSnapshot(
        doc(getDb(), 'users', user.uid),
        (userDoc) => {
          if (userDoc.exists()) {
            setUserProfile(userDoc.data() as User);
          } else {
            setUserProfile(null);
          }
          setProfileError(null);
          setLoading(false);
        },
        (err) => {
          console.error('[useAuth] Profile listener failed:', err);
          setUserProfile(null);
          setProfileError(
            err instanceof Error ? err.message : 'Could not load your profile.'
          );
          setLoading(false);
        }
      );
    });

    return () => {
      unsubscribeAuth();
      unsubProfile?.();
    };
  }, []);

  return { firebaseUser, userProfile, loading, profileError };
}

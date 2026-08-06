'use client';

import { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { onAuthStateChanged } from 'firebase/auth';
import { doc, getDoc } from 'firebase/firestore';
import { getAuthInstance, getDb, User } from '@familyline/shared';

export function AdminGuard({ children }: { children: React.ReactNode }) {
  const router = useRouter();
  const [loading, setLoading] = useState(true);
  const [authorized, setAuthorized] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => {
    let active = true;

    const unsubscribe = onAuthStateChanged(getAuthInstance(), async (user) => {
      if (!active) return;

      setError('');
      setAuthorized(false);

      if (!user) {
        setLoading(false);
        router.replace('/login');
        return;
      }

      try {
        const userDoc = await getDoc(doc(getDb(), 'users', user.uid));
        if (!active) return;

        if (userDoc.exists() && (userDoc.data() as User).role === 'super_admin') {
          setAuthorized(true);
        } else {
          await getAuthInstance().signOut();
          router.replace('/login');
        }
      } catch (err) {
        if (!active) return;
        setError(err instanceof Error ? err.message : 'Failed to verify admin access');
        await getAuthInstance().signOut().catch(() => {});
        router.replace('/login');
      } finally {
        if (active) setLoading(false);
      }
    });

    return () => {
      active = false;
      unsubscribe();
    };
  }, [router]);

  if (loading) {
    return (
      <div className="flex min-h-screen flex-col items-center justify-center gap-3 bg-gray-50">
        <div className="h-8 w-8 animate-spin rounded-full border-4 border-gray-200 border-t-gray-900" />
        <p className="text-sm text-gray-500">Loading admin panel...</p>
      </div>
    );
  }

  if (!authorized) {
    return (
      <div className="flex min-h-screen flex-col items-center justify-center gap-3 bg-gray-50 px-4">
        <p className="text-sm text-gray-600">Redirecting to login...</p>
        {error && <p className="max-w-md text-center text-sm text-red-600">{error}</p>}
      </div>
    );
  }

  return <>{children}</>;
}

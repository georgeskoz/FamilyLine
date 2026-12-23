'use client';

import { useEffect } from 'react';
import { useRouter } from 'next/navigation';
import { AccountPaused } from '@/components/AccountPaused';
import { useAuthContext } from '@/components/AuthProvider';

export function AuthGuard({ children }: { children: React.ReactNode }) {
  const { firebaseUser, userProfile, loading } = useAuthContext();
  const router = useRouter();

  useEffect(() => {
    if (!loading && !firebaseUser) {
      router.replace('/welcome');
    }
  }, [firebaseUser, loading, router]);

  if (loading) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-warm-white">
        <div className="h-10 w-10 animate-spin rounded-full border-4 border-navy/20 border-t-navy" />
      </div>
    );
  }

  if (!firebaseUser) return null;

  if (userProfile?.suspended || userProfile?.status === 'suspended') return <AccountPaused />;

  return <>{children}</>;
}

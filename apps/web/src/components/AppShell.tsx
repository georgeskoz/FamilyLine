'use client';

import { ReactNode } from 'react';
import { BottomNav, AppHeader } from './BottomNav';
import { IncomingCallManager } from './IncomingCallManager';
import { IncomingDoorbell } from './IncomingDoorbell';
import { SafetyProvider } from './Safety';
import { FirestorePermissionBanner } from './FirestorePermissionBanner';
import { useAuthContext } from './AuthProvider';
import { AgreeToTermsScreen } from './AgreeToTerms';
import { TERMS_VERSION, useFamilyGroups } from '@familyline/shared';

interface AppShellProps {
  children: ReactNode;
  title?: string;
  hideHeader?: boolean;
}

export function AppShell({ children, title, hideHeader = false }: AppShellProps) {
  const { firebaseUser, userProfile, loading, profileError } = useAuthContext();
  const authReady = !loading && !!firebaseUser;
  const { groups, error: groupsError } = useFamilyGroups(firebaseUser?.uid, authReady);
  const mustAgree = !!userProfile && userProfile.acceptedTerms !== TERMS_VERSION;

  return (
    <div className="min-h-screen bg-surface pb-24">
      {!hideHeader && <AppHeader />}
      <main className="mx-auto max-w-lg px-4 py-4">
        <FirestorePermissionBanner message={profileError ?? groupsError} />
        {mustAgree ? (
          <AgreeToTermsScreen uid={userProfile.uid} />
        ) : (
          <>
            {title && <h1 className="mb-4 text-2xl font-bold text-navy">{title}</h1>}
            <SafetyProvider>{children}</SafetyProvider>
          </>
        )}
      </main>
      {!mustAgree && <BottomNav />}
      <IncomingDoorbell groups={groups} />
      <IncomingCallManager />
    </div>
  );
}

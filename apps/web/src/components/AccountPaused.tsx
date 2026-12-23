'use client';

import { signOut } from 'firebase/auth';
import { getAuthInstance } from '@familyline/shared';
import { AuthPageLayout } from '@/components/AuthPageLayout';

/** Shown instead of the app when an admin has suspended this account. */
export function AccountPaused() {
  return (
    <AuthPageLayout tagline="">
      <div className="auth-card text-center">
        <h1 className="text-xl font-bold text-navy">Your account is paused</h1>
        <p className="mt-3 text-navy/80">
          A FamilyLine admin has paused this account, so you can’t call, message or see your
          family’s photos for now.
        </p>
        <p className="mt-3 text-navy/80">
          If you think this is a mistake, ask your family to contact FamilyLine for you.
        </p>
        <button
          type="button"
          onClick={() => void signOut(getAuthInstance())}
          className="btn-secondary mt-6 w-full"
        >
          Sign out
        </button>
      </div>
    </AuthPageLayout>
  );
}

'use client';

import { useEffect } from 'react';

interface FirestorePermissionBannerProps {
  message?: string | null;
}

export function FirestorePermissionBanner({ message }: FirestorePermissionBannerProps) {
  const show = Boolean(message?.includes('permission'));

  useEffect(() => {
    if (show) {
      console.error(
        '[FamilyLine] Firestore refused a read. Check that firestore.rules are deployed.',
        message
      );
    }
  }, [show, message]);

  if (!show) return null;

  return (
    <div
      role="alert"
      className="mb-6 rounded-xl border border-amber-200 bg-amber-50 px-4 py-4 text-amber-950"
    >
      <p className="font-semibold">Some things aren’t loading right now</p>
      <p className="mt-1 text-sm">
        It’s not something you did. Please try again in a few minutes. If it keeps happening, sign
        out and back in.
      </p>
    </div>
  );
}

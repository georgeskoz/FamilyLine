'use client';

import { AlertTriangle } from 'lucide-react';

interface FirestorePermissionBannerProps {
  message?: string | null;
}

export function FirestorePermissionBanner({ message }: FirestorePermissionBannerProps) {
  if (!message?.includes('permission')) return null;

  return (
    <div className="mb-6 rounded-xl border border-amber-200 bg-amber-50 px-4 py-4 text-sm text-amber-950">
      <div className="flex gap-3">
        <AlertTriangle className="mt-0.5 h-5 w-5 shrink-0 text-amber-600" />
        <div>
          <p className="font-semibold">Firebase permissions need updating</p>
          <p className="mt-1 text-amber-900/80">
            Your app is signed in, but Firestore rules in the cloud are out of date. Deploy the
            rules from this project to Firebase project <strong>familyline-51af8</strong>:
          </p>
          <pre className="mt-3 overflow-x-auto rounded-lg bg-white/80 p-3 text-xs text-navy">
            npx firebase-tools login{'\n'}
            npx firebase-tools deploy --only firestore:rules,firestore:indexes
          </pre>
          <p className="mt-2 text-xs text-amber-800/80">
            Or paste the contents of <code>firestore.rules</code> into Firebase Console → Firestore
            → Rules → Publish.
          </p>
          <p className="mt-2 font-mono text-xs text-red-700">{message}</p>
        </div>
      </div>
    </div>
  );
}

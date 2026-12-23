'use client';

import { useEffect } from 'react';

export default function GlobalError({
  error,
  reset,
}: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  useEffect(() => {
    console.error('[FamilyLine] page error:', error);
  }, [error]);

  return (
    <html lang="en">
      <body className="flex min-h-screen items-center justify-center bg-surface p-6 font-sans">
        <div className="w-full max-w-md rounded-2xl border border-navy/10 bg-white p-6 shadow-sm">
          <h1 className="text-xl font-bold text-navy">Something went wrong</h1>
          <p className="mt-2 text-navy/70">
            It’s not something you did. Try again, and if it still doesn’t work, close this page and
            open it again in a few minutes.
          </p>
          <button
            type="button"
            onClick={reset}
            className="mt-6 w-full rounded-full bg-brand px-4 py-3 font-semibold text-white"
          >
            Try again
          </button>
        </div>
      </body>
    </html>
  );
}

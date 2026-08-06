'use client';

export default function GlobalError({
  error,
  reset,
}: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  const isPermission = error.message.includes('permission');

  return (
    <html lang="en">
      <body className="flex min-h-screen items-center justify-center bg-surface p-6 font-sans">
        <div className="w-full max-w-md rounded-2xl border border-navy/10 bg-white p-6 shadow-sm">
          <h1 className="text-xl font-bold text-navy">Something went wrong</h1>
          <p className="mt-2 text-sm text-navy/70">{error.message}</p>
          {isPermission && (
            <div className="mt-4 rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-950">
              <p className="font-semibold">Firestore rules need to be deployed</p>
              <p className="mt-1">
                Run in your project folder:
              </p>
              <pre className="mt-2 overflow-x-auto rounded bg-white p-2 text-xs">
                npx firebase-tools login{'\n'}
                npx firebase-tools deploy --only firestore:rules,firestore:indexes
              </pre>
            </div>
          )}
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

interface FirebaseSetupProps {
  appName: string;
  envPath: string;
}

export function FirebaseSetup({ appName, envPath }: FirebaseSetupProps) {
  return (
    <div className="flex min-h-screen items-center justify-center bg-gray-50 px-4">
      <div className="w-full max-w-lg rounded-lg border bg-white p-8 shadow-sm">
        <div className="mb-6 text-center">
          <h1 className="text-2xl font-bold text-gray-900">Firebase Setup Required</h1>
          <p className="mt-2 text-gray-600">{appName} needs Firebase credentials before it can run.</p>
        </div>

        <ol className="mb-6 space-y-3 text-sm text-gray-700">
          <li>
            <strong>1.</strong> Open{' '}
            <a
              href="https://console.firebase.google.com"
              target="_blank"
              rel="noopener noreferrer"
              className="text-blue-600 underline"
            >
              Firebase Console
            </a>{' '}
            and create or select a project.
          </li>
          <li>
            <strong>2.</strong> Copy config from <strong>Project Settings → Your apps → Web app</strong>.
          </li>
          <li>
            <strong>3.</strong> Paste into <code className="rounded bg-gray-100 px-1">{envPath}</code>.
          </li>
          <li>
            <strong>4.</strong> Restart: <code className="rounded bg-gray-100 px-1">npm run dev</code>
          </li>
        </ol>

        <div className="rounded-md bg-gray-50 p-4 text-xs font-mono text-gray-700">
          <pre>{`NEXT_PUBLIC_FIREBASE_API_KEY=AIza...
NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN=your-project.firebaseapp.com
NEXT_PUBLIC_FIREBASE_PROJECT_ID=your-project-id
NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET=your-project.appspot.com
NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID=123456789
NEXT_PUBLIC_FIREBASE_APP_ID=1:123456789:web:abc123
NEXT_PUBLIC_FIREBASE_DATABASE_URL=https://your-project-default-rtdb.firebaseio.com`}</pre>
        </div>
      </div>
    </div>
  );
}

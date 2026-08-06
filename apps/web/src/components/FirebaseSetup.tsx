interface FirebaseSetupProps {
  appName: string;
  envPath: string;
}

export function FirebaseSetup({ appName, envPath }: FirebaseSetupProps) {
  return (
    <div className="flex min-h-screen items-center justify-center bg-[#faf8f5] px-4">
      <div className="w-full max-w-lg rounded-2xl border border-[#1e3a5f]/10 bg-white p-8 shadow-sm">
        <div className="mb-6 text-center">
          <div className="mx-auto mb-4 flex h-14 w-14 items-center justify-center rounded-xl bg-[#1e3a5f]">
            <span className="text-lg font-bold text-white">FL</span>
          </div>
          <h1 className="text-2xl font-bold text-[#1e3a5f]">Firebase Setup Required</h1>
          <p className="mt-2 text-[#1e3a5f]/60">{appName} needs Firebase credentials before it can run.</p>
        </div>

        <ol className="mb-6 space-y-3 text-sm text-[#1e3a5f]/80">
          <li>
            <strong>1.</strong> Open{' '}
            <a
              href="https://console.firebase.google.com"
              target="_blank"
              rel="noopener noreferrer"
              className="text-[#e07a5f] underline"
            >
              Firebase Console
            </a>{' '}
            and create or select a project.
          </li>
          <li>
            <strong>2.</strong> Go to <strong>Project Settings → Your apps → Web app</strong> and copy the config
            values.
          </li>
          <li>
            <strong>3.</strong> Paste them into <code className="rounded bg-gray-100 px-1">{envPath}</code> (and the
            matching admin env file).
          </li>
          <li>
            <strong>4.</strong> Enable <strong>Authentication</strong>, <strong>Firestore</strong>,{' '}
            <strong>Realtime Database</strong>, and <strong>Storage</strong> in Firebase Console.
          </li>
          <li>
            <strong>5.</strong> Restart the dev server: <code className="rounded bg-gray-100 px-1">npm run dev</code>
          </li>
        </ol>

        <div className="rounded-xl bg-gray-50 p-4 text-xs font-mono text-gray-700">
          <p className="mb-2 font-sans text-sm font-semibold text-gray-900">Example .env.local</p>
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

import type { Metadata } from 'next';
import './globals.css';
import { isFirebaseConfigured } from '@/lib/firebase-env';
import { FirebaseSetup } from '@/components/FirebaseSetup';

export const metadata: Metadata = {
  title: 'FamilyLine — Stay Connected',
  description: 'Private family communication — voice, video, and moments for your family.',
  manifest: '/manifest.json',
};

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  if (!isFirebaseConfigured()) {
    return (
      <html lang="en">
        <body className="font-sans">
          <FirebaseSetup appName="FamilyLine Web" envPath="apps/web/.env.local" />
        </body>
      </html>
    );
  }

  const { AuthProvider } = await import('@/components/AuthProvider');

  return (
    <html lang="en">
      <body className="font-sans">
        <AuthProvider>{children}</AuthProvider>
      </body>
    </html>
  );
}

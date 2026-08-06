import type { Metadata } from 'next';
import './globals.css';
import { isFirebaseConfigured } from '@/lib/firebase-env';
import { FirebaseSetup } from '@/components/FirebaseSetup';
import { AdminProviders } from '@/components/providers/AdminProviders';

export const metadata: Metadata = {
  title: 'FamilyLine Admin',
  description: 'FamilyLine administration dashboard',
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  if (!isFirebaseConfigured()) {
    return (
      <html lang="en">
        <body className="font-sans">
          <FirebaseSetup appName="FamilyLine Admin" envPath="apps/admin/.env.local" />
        </body>
      </html>
    );
  }

  return (
    <html lang="en">
      <body className="font-sans">
        <AdminProviders>{children}</AdminProviders>
      </body>
    </html>
  );
}

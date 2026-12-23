'use client';

import Link from 'next/link';
import { AuthPageLayout } from '@/components/AuthPageLayout';

export default function WelcomePage() {
  return (
    <AuthPageLayout tagline="A private place for your family to call, message and share photos.">
      <div className="space-y-4">
        <div className="auth-card">
          <h1 className="text-lg font-bold text-navy">Did someone send you a code?</h1>
          <p className="mb-4 mt-1 text-navy/70">Your family is waiting for you.</p>
          <Link href="/join" className="btn-navy w-full py-4 text-lg">
            Join my family
          </Link>
        </div>

        <div className="auth-card">
          <h2 className="text-lg font-bold text-navy">Been here before?</h2>
          <Link href="/login" className="btn-secondary mt-4 w-full py-4 text-lg">
            Sign in
          </Link>
        </div>

        <p className="pt-2 text-center text-navy/70">
          First in your family?{' '}
          <Link
            href="/login?new=1"
            className="inline-flex min-h-touch items-center font-semibold text-brand underline"
          >
            Create an account
          </Link>
        </p>
      </div>
    </AuthPageLayout>
  );
}

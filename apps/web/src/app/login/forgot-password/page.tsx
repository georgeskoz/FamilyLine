'use client';

import { useState } from 'react';
import Link from 'next/link';
import { sendPasswordResetEmail } from 'firebase/auth';
import { ArrowLeft, Lock, Mail } from 'lucide-react';
import { getAuthInstance } from '@familyline/shared';
import { AuthPageLayout } from '@/components/AuthPageLayout';
import { friendlyError } from '@/lib/friendlyError';

export default function ForgotPasswordPage() {
  const [email, setEmail] = useState('');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');
  const [sent, setSent] = useState(false);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setLoading(true);
    setError('');
    try {
      await sendPasswordResetEmail(getAuthInstance(), email);
      setSent(true);
    } catch (err) {
      const code = (err as { code?: string } | null)?.code;
      // Don't reveal whether an address has an account.
      if (code === 'auth/user-not-found') setSent(true);
      else setError(friendlyError(err, 'We couldn’t send the link. Please try again.'));
    } finally {
      setLoading(false);
    }
  };

  return (
    <AuthPageLayout tagline="" variant="plain">
      <div className="mb-6 flex items-center justify-between">
        <Link
          href="/login"
          className="flex min-h-touch min-w-touch items-center justify-center text-brand"
          aria-label="Back to sign in"
        >
          <ArrowLeft className="h-6 w-6" />
        </Link>
        <span className="font-bold text-brand">FamilyLine</span>
        <span className="min-w-touch" aria-hidden />
      </div>

      <div className="mb-8 rounded-2xl bg-surface px-6 py-8 text-center">
        <div className="mx-auto mb-4 flex h-16 w-16 items-center justify-center rounded-full bg-brand">
          <Lock className="h-8 w-8 text-white" />
        </div>
        <h1 className="text-2xl font-bold text-brand">Forgot your password?</h1>
        <p className="mt-2 text-sm text-navy/60">
          It happens to everyone. We&apos;ll email you a link to choose a new one.
        </p>
      </div>

      <div className="auth-card">
        {sent ? (
          <div className="text-center">
            <p className="font-semibold text-navy">Check your email</p>
            <p className="mt-2 text-sm text-navy/60">
              If <strong>{email}</strong> has an account, we&apos;ve sent a link to choose a new
              password. If you don&apos;t see it, look in your spam folder.
            </p>
            <Link href="/login" className="btn-navy mt-6 inline-flex w-full">
              Back to sign in
            </Link>
          </div>
        ) : (
          <form onSubmit={handleSubmit} className="space-y-4">
            {error && (
              <div className="rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">{error}</div>
            )}
            <div>
              <label className="mb-1 block text-sm font-semibold text-brand">
                Email
              </label>
              <div className="relative">
                <Mail className="absolute left-3 top-1/2 h-5 w-5 -translate-y-1/2 text-navy/30" />
                <input
                  type="email"
                  placeholder="name@email.com"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  className="input-field-icon"
                  required
                />
              </div>
            </div>
            <button type="submit" disabled={loading} className="btn-navy w-full py-4">
              {loading ? 'Sending…' : 'Email me a link'}
            </button>
          </form>
        )}
      </div>

      <Link
        href="/login"
        className="mt-8 flex items-center justify-center gap-2 text-sm font-semibold text-brand"
      >
        <ArrowLeft className="h-4 w-4" />
        Back to sign in
      </Link>
    </AuthPageLayout>
  );
}

'use client';

import { useState } from 'react';
import Link from 'next/link';
import { sendPasswordResetEmail } from 'firebase/auth';
import { ArrowLeft, HelpCircle, Lock, Mail, Send } from 'lucide-react';
import { getAuthInstance } from '@familyline/shared';
import { AuthPageLayout } from '@/components/AuthPageLayout';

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
      setError(err instanceof Error ? err.message : 'Could not send recovery link.');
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
        <button
          type="button"
          className="flex min-h-touch min-w-touch items-center justify-center rounded-full text-brand"
          aria-label="Help"
        >
          <HelpCircle className="h-6 w-6" />
        </button>
      </div>

      <div className="mb-8 rounded-2xl bg-surface px-6 py-8 text-center">
        <div className="mx-auto mb-4 flex h-16 w-16 items-center justify-center rounded-full bg-brand">
          <Lock className="h-8 w-8 text-white" />
        </div>
        <h1 className="text-2xl font-bold text-brand">Forgot Password?</h1>
        <p className="mt-2 text-sm text-navy/60">
          No worries, it happens to the best of us. Let&apos;s get you back to your family.
        </p>
      </div>

      <div className="auth-card">
        {sent ? (
          <div className="text-center">
            <p className="font-semibold text-navy">Recovery link sent!</p>
            <p className="mt-2 text-sm text-navy/60">
              Check your inbox at <strong>{email}</strong> for instructions to reset your password.
            </p>
            <Link href="/login" className="btn-navy mt-6 inline-flex w-full">
              Back to Sign In
            </Link>
          </div>
        ) : (
          <form onSubmit={handleSubmit} className="space-y-4">
            {error && (
              <div className="rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">{error}</div>
            )}
            <div>
              <label className="mb-1 block text-sm font-semibold text-brand">
                Email or Phone Number
              </label>
              <div className="relative">
                <Mail className="absolute left-3 top-1/2 h-5 w-5 -translate-y-1/2 text-navy/30" />
                <input
                  type="email"
                  placeholder="grandpa@family.com"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  className="input-field-icon"
                  required
                />
              </div>
              <p className="mt-1.5 text-xs text-navy/50">
                We&apos;ll send a secure link to reset your password.
              </p>
            </div>
            <button type="submit" disabled={loading} className="btn-navy w-full py-4">
              {loading ? 'Sending...' : 'Send Recovery Link'}
              {!loading && <Send className="h-5 w-5" />}
            </button>
          </form>
        )}
      </div>

      <Link
        href="/login"
        className="mt-8 flex items-center justify-center gap-2 text-sm font-semibold text-brand"
      >
        <ArrowLeft className="h-4 w-4" />
        Back to Sign In
      </Link>
    </AuthPageLayout>
  );
}

'use client';

import { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import {
  signInWithEmailAndPassword,
  onAuthStateChanged,
  sendPasswordResetEmail,
} from 'firebase/auth';
import { doc, getDoc } from 'firebase/firestore';
import { getAuthInstance, getDb, User } from '@familyline/shared';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { friendlyError } from '@/lib/friendlyError';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';

export default function AdminLoginPage() {
  const router = useRouter();
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [loading, setLoading] = useState(false);
  const [checkingSession, setCheckingSession] = useState(true);
  const [error, setError] = useState('');
  const [notice, setNotice] = useState('');

  useEffect(() => {
    const unsubscribe = onAuthStateChanged(getAuthInstance(), async (user) => {
      if (!user) {
        setCheckingSession(false);
        return;
      }
      try {
        const userDoc = await getDoc(doc(getDb(), 'users', user.uid));
        if (userDoc.exists() && (userDoc.data() as User).role === 'super_admin') {
          router.replace('/');
          return;
        }
      } catch {
        // Ignore — show login form
      }
      setCheckingSession(false);
    });
    return unsubscribe;
  }, [router]);

  const handleLogin = async (e: React.FormEvent) => {
    e.preventDefault();
    setLoading(true);
    setError('');
    setNotice('');
    try {
      const cred = await signInWithEmailAndPassword(getAuthInstance(), email, password);
      const userDoc = await getDoc(doc(getDb(), 'users', cred.user.uid));
      if (!userDoc.exists() || (userDoc.data() as User).role !== 'super_admin') {
        await getAuthInstance().signOut();
        setError('This account can’t open the admin panel. Sign in with the owner account.');
        return;
      }
      router.replace('/');
    } catch (err) {
      setError(friendlyError(err, 'We couldn’t sign you in. Please try again.'));
    } finally {
      setLoading(false);
    }
  };

  const handleForgotPassword = async () => {
    setError('');
    setNotice('');
    if (!email.trim()) {
      setError('Type your email above first, then choose “Forgot password?” again.');
      return;
    }
    try {
      await sendPasswordResetEmail(getAuthInstance(), email.trim());
    } catch (err) {
      // Don't reveal whether an address has an account.
      if ((err as { code?: string } | null)?.code !== 'auth/user-not-found') {
        setError(friendlyError(err, 'We couldn’t send the email. Please try again.'));
        return;
      }
    }
    setNotice('If that email has an account, a link to choose a new password is on its way.');
  };

  return (
    <div className="flex min-h-screen items-center justify-center bg-gray-50 px-4">
      {checkingSession ? (
        <div className="flex flex-col items-center gap-3">
          <div className="h-8 w-8 animate-spin rounded-full border-4 border-gray-200 border-t-gray-900" />
          <p className="text-sm text-gray-500">Loading…</p>
        </div>
      ) : (
        <Card className="w-full max-w-md">
          <CardHeader className="text-center">
            <CardTitle className="text-2xl">FamilyLine Admin</CardTitle>
            <CardDescription>Sign in with the owner account</CardDescription>
          </CardHeader>
          <CardContent>
            {error && (
              <div
                className="mb-4 rounded-md bg-red-50 px-4 py-3 text-sm text-red-700"
                role="alert"
              >
                {error}
              </div>
            )}
            {notice && (
              <div
                className="mb-4 rounded-md bg-green-50 px-4 py-3 text-sm text-green-800"
                role="status"
              >
                {notice}
              </div>
            )}
            <form onSubmit={handleLogin} className="space-y-4">
              <div>
                <label htmlFor="email" className="mb-1 block text-sm font-medium">
                  Email
                </label>
                <Input
                  id="email"
                  type="email"
                  autoComplete="username"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  required
                />
              </div>
              <div>
                <label htmlFor="password" className="mb-1 block text-sm font-medium">
                  Password
                </label>
                <Input
                  id="password"
                  type="password"
                  autoComplete="current-password"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  required
                />
              </div>
              <Button type="submit" className="w-full" disabled={loading}>
                {loading ? 'Signing in…' : 'Sign in'}
              </Button>
              <Button
                type="button"
                variant="link"
                className="w-full"
                onClick={handleForgotPassword}
              >
                Forgot password?
              </Button>
            </form>
          </CardContent>
        </Card>
      )}
    </div>
  );
}

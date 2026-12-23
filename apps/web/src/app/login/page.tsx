'use client';

import { useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import {
  signInWithEmailAndPassword,
  createUserWithEmailAndPassword,
  RecaptchaVerifier,
  signInWithPhoneNumber,
  ConfirmationResult,
} from 'firebase/auth';
import { getAuthInstance, ensureUserProfile, minorFieldsFromDateOfBirth } from '@familyline/shared';
import { ArrowRight, Eye, EyeOff, Lock, Mail, Phone, Shield, User } from 'lucide-react';
import { AuthPageLayout } from '@/components/AuthPageLayout';

type AuthMode = 'phone' | 'email';

export default function LoginPage() {
  const router = useRouter();
  const [mode, setMode] = useState<AuthMode>('email');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [phone, setPhone] = useState('');
  const [profilePhone, setProfilePhone] = useState('');
  const [otp, setOtp] = useState('');
  const [displayName, setDisplayName] = useState('');
  const [dateOfBirth, setDateOfBirth] = useState('');
  const [isSignUp, setIsSignUp] = useState(false);
  const [showPassword, setShowPassword] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');
  const [confirmation, setConfirmation] = useState<ConfirmationResult | null>(null);

  const handleEmailAuth = async (e: React.FormEvent) => {
    e.preventDefault();
    setLoading(true);
    setError('');
    try {
      if (isSignUp) {
        const cred = await createUserWithEmailAndPassword(getAuthInstance(), email, password);
        await ensureUserProfile(cred.user, {
          displayName: displayName || email.split('@')[0] || 'New User',
          phone: profilePhone.trim(),
          email,
          ...(dateOfBirth ? minorFieldsFromDateOfBirth(dateOfBirth) : {}),
        });
      } else {
        const cred = await signInWithEmailAndPassword(getAuthInstance(), email, password);
        await ensureUserProfile(cred.user, {
          email: cred.user.email ?? email,
        });
      }
      router.replace('/');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Authentication failed');
    } finally {
      setLoading(false);
    }
  };

  const handleSendOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    setLoading(true);
    setError('');
    try {
      const recaptcha = new RecaptchaVerifier(getAuthInstance(), 'recaptcha-container', {
        size: 'invisible',
      });
      const result = await signInWithPhoneNumber(getAuthInstance(), phone, recaptcha);
      setConfirmation(result);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Failed to send verification code');
    } finally {
      setLoading(false);
    }
  };

  const handleVerifyOtp = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!confirmation) return;
    setLoading(true);
    setError('');
    try {
      const cred = await confirmation.confirm(otp);
      await ensureUserProfile(cred.user, {
        ...(displayName.trim() ? { displayName: displayName.trim() } : {}),
        phone,
        ...(dateOfBirth ? minorFieldsFromDateOfBirth(dateOfBirth) : {}),
      });
      router.replace('/');
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Invalid verification code');
    } finally {
      setLoading(false);
    }
  };

  return (
    <AuthPageLayout tagline="Your digital hearth. Connect with those who matter most in a safe, private space.">
      <div className="auth-card">
        <h1 className="text-xl font-bold text-navy">
          {isSignUp ? 'Create an Account' : 'Welcome Back'}
        </h1>

        <div className="mb-6 mt-4 flex rounded-full bg-surface p-1">
          <button
            type="button"
            onClick={() => {
              setMode('email');
              setError('');
              setConfirmation(null);
            }}
            className={`flex flex-1 min-h-touch items-center justify-center gap-2 rounded-full text-sm font-semibold transition-colors ${
              mode === 'email' ? 'bg-white text-brand shadow-sm' : 'text-navy/50'
            }`}
          >
            <Mail className="h-4 w-4" />
            Email
          </button>
          <button
            type="button"
            onClick={() => {
              setMode('phone');
              setError('');
              setConfirmation(null);
            }}
            className={`flex flex-1 min-h-touch items-center justify-center gap-2 rounded-full text-sm font-semibold transition-colors ${
              mode === 'phone' ? 'bg-white text-brand shadow-sm' : 'text-navy/50'
            }`}
          >
            <Phone className="h-4 w-4" />
            Phone
          </button>
        </div>

        {error && (
          <div className="mb-4 rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">{error}</div>
        )}

        {mode === 'email' ? (
          <form onSubmit={handleEmailAuth} className="space-y-4">
            {isSignUp && (
              <>
                <div>
                  <label className="mb-1 block text-sm font-medium text-navy/70">Full Name</label>
                  <div className="relative">
                    <User className="absolute left-3 top-1/2 h-5 w-5 -translate-y-1/2 text-navy/30" />
                    <input
                      type="text"
                      placeholder="How your family knows you"
                      value={displayName}
                      onChange={(e) => setDisplayName(e.target.value)}
                      className="input-field-icon"
                      required
                    />
                  </div>
                </div>
                <input
                  type="tel"
                  placeholder="Phone number (optional)"
                  value={profilePhone}
                  onChange={(e) => setProfilePhone(e.target.value)}
                  className="input-field"
                />
                <div>
                  <label className="mb-1 block text-sm font-medium text-navy/70">Date of Birth</label>
                  <input
                    type="date"
                    value={dateOfBirth}
                    onChange={(e) => setDateOfBirth(e.target.value)}
                    className="input-field"
                    required
                  />
                </div>
              </>
            )}
            <div>
              <label className="mb-1 block text-sm font-medium text-navy/70">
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
            <div>
              <div className="mb-1 flex items-center justify-between">
                <label className="text-sm font-medium text-navy/70">Password</label>
                {!isSignUp && (
                  <Link href="/login/forgot-password" className="text-xs font-semibold text-brand">
                    Forgot Password?
                  </Link>
                )}
              </div>
              <div className="relative">
                <Lock className="absolute left-3 top-1/2 h-5 w-5 -translate-y-1/2 text-navy/30" />
                <input
                  type={showPassword ? 'text' : 'password'}
                  placeholder={isSignUp ? 'At least 12 characters' : 'Password'}
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  className="input-field-icon pr-11"
                  required
                  minLength={isSignUp ? 12 : 6}
                />
                <button
                  type="button"
                  onClick={() => setShowPassword(!showPassword)}
                  className="absolute right-3 top-1/2 -translate-y-1/2 text-navy/40"
                  aria-label={showPassword ? 'Hide password' : 'Show password'}
                >
                  {showPassword ? <EyeOff className="h-5 w-5" /> : <Eye className="h-5 w-5" />}
                </button>
              </div>
            </div>

            {!isSignUp && (
              <p className="rounded-lg bg-surface px-3 py-2 text-center text-xs font-medium text-navy/60">
                Your connection is secured with end-to-end encryption.
              </p>
            )}

            <button type="submit" disabled={loading} className="btn-navy w-full py-4">
              {loading ? 'Please wait...' : isSignUp ? 'Create Account' : 'Sign In'}
              {!loading && <ArrowRight className="h-5 w-5" />}
            </button>

            <div className="relative py-2">
              <div className="absolute inset-0 flex items-center">
                <div className="w-full border-t border-navy/10" />
              </div>
              <div className="relative flex justify-center">
                <span className="bg-white px-3 text-xs text-navy/40">OR</span>
              </div>
            </div>

            {isSignUp ? (
              <button
                type="button"
                onClick={() => setIsSignUp(false)}
                className="w-full text-center text-sm text-navy/60 hover:text-navy"
              >
                Already have an account? Sign in
              </button>
            ) : (
              <>
                <p className="text-center text-sm text-navy/60">New to the family circle?</p>
                <Link href="/join" className="btn-gold w-full py-4">
                  Join with Invite Code
                </Link>
                <button
                  type="button"
                  onClick={() => setIsSignUp(true)}
                  className="btn-secondary w-full"
                >
                  Create an Account
                </button>
              </>
            )}
          </form>
        ) : confirmation ? (
          <form onSubmit={handleVerifyOtp} className="space-y-4">
            <input
              type="text"
              placeholder="Enter 6-digit code"
              value={otp}
              onChange={(e) => setOtp(e.target.value)}
              className="input-field text-center text-2xl tracking-widest"
              maxLength={6}
              required
            />
            <button type="submit" disabled={loading} className="btn-navy w-full">
              {loading ? 'Verifying...' : 'Verify Code'}
            </button>
          </form>
        ) : (
          <form onSubmit={handleSendOtp} className="space-y-4">
            {isSignUp && (
              <>
                <input
                  type="text"
                  placeholder="Your name"
                  value={displayName}
                  onChange={(e) => setDisplayName(e.target.value)}
                  className="input-field"
                  required
                />
                <label className="block">
                  <span className="mb-1 block text-sm font-medium text-navy/70">Date of birth</span>
                  <input
                    type="date"
                    value={dateOfBirth}
                    onChange={(e) => setDateOfBirth(e.target.value)}
                    className="input-field"
                    required
                  />
                </label>
              </>
            )}
            <input
              type="tel"
              placeholder="+1 555 123 4567"
              value={phone}
              onChange={(e) => setPhone(e.target.value)}
              className="input-field"
              required
            />
            <button type="submit" disabled={loading} className="btn-navy w-full">
              {loading ? 'Sending...' : 'Send Verification Code'}
            </button>
          </form>
        )}

        <div id="recaptcha-container" />
      </div>

      <p className="mt-8 flex items-center justify-center gap-2 text-xs text-navy/50">
        <Shield className="h-3.5 w-3.5" />
        FamilyLine Encrypted &amp; Secure
      </p>
    </AuthPageLayout>
  );
}

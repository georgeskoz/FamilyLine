'use client';

import { useEffect, useState } from 'react';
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
import { Eye, EyeOff, Lock, Mail, Phone, User } from 'lucide-react';
import { AgreeToTermsBox, agreedToTerms } from '@/components/AgreeToTerms';
import { AuthPageLayout } from '@/components/AuthPageLayout';
import { friendlyError } from '@/lib/friendlyError';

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
  const [agreed, setAgreed] = useState(false);
  const [showPassword, setShowPassword] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');
  const [confirmation, setConfirmation] = useState<ConfirmationResult | null>(null);

  useEffect(() => {
    if (new URLSearchParams(window.location.search).has('new')) setIsSignUp(true);
  }, []);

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
          ...agreedToTerms(),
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
      setError(friendlyError(err));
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
      setError(friendlyError(err, 'We couldn’t send the code. Please try again.'));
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
      setError(friendlyError(err, 'That code didn’t work. Please try again.'));
    } finally {
      setLoading(false);
    }
  };

  return (
    <AuthPageLayout tagline="A private place for your family to call, message and share photos.">
      <div className="auth-card">
        <h1 className="text-xl font-bold text-navy">
          {isSignUp ? 'Create your account' : 'Welcome back'}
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
                  <label className="mb-1 block text-sm font-medium text-navy/70">Your name</label>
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
                  <label className="mb-1 block text-sm font-medium text-navy/70">Date of birth</label>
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
                  <Link href="/login/forgot-password" className="text-sm font-semibold text-brand">
                    Forgot your password?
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

            {isSignUp && <AgreeToTermsBox agreed={agreed} onChange={setAgreed} />}

            <button type="submit" disabled={loading} className="btn-navy w-full py-4">
              {loading ? 'Please wait…' : isSignUp ? 'Create account' : 'Sign in'}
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
                onClick={() => {
                  setIsSignUp(false);
                  setError('');
                }}
                className="w-full text-center text-sm text-navy/60 hover:text-navy"
              >
                Already have an account? Sign in
              </button>
            ) : (
              <>
                <p className="text-center text-sm text-navy/60">New to FamilyLine?</p>
                <Link href="/join" className="btn-gold w-full py-4">
                  Join with a family code
                </Link>
                <button
                  type="button"
                  onClick={() => {
                    setIsSignUp(true);
                    setError('');
                  }}
                  className="btn-secondary w-full"
                >
                  Create an account
                </button>
              </>
            )}
          </form>
        ) : confirmation ? (
          <form onSubmit={handleVerifyOtp} className="space-y-4">
            <p className="text-navy/70">
              We sent a text to {phone}. Type the 6-digit code here.
            </p>
            <input
              type="text"
              placeholder="123456"
              aria-label="6-digit code"
              inputMode="numeric"
              autoComplete="one-time-code"
              value={otp}
              onChange={(e) => setOtp(e.target.value)}
              className="input-field text-center text-2xl tracking-widest"
              maxLength={6}
              required
            />
            <button type="submit" disabled={loading} className="btn-navy w-full">
              {loading ? 'Checking…' : 'Sign in'}
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirmation(null);
                setOtp('');
                setError('');
              }}
              className="min-h-touch w-full text-center text-sm font-semibold text-brand"
            >
              Didn’t get it? Try again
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
            <label className="block">
              <span className="mb-1 block text-sm font-medium text-navy/70">Phone number</span>
              <input
                type="tel"
                placeholder="+1 555 123 4567"
                value={phone}
                onChange={(e) => setPhone(e.target.value)}
                className="input-field"
                autoComplete="tel"
                required
              />
              <span className="mt-1 block text-sm text-navy/60">
                Start with + and your country code. We’ll text you a code.
              </span>
            </label>
            <button type="submit" disabled={loading} className="btn-navy w-full">
              {loading ? 'Sending…' : 'Text me a code'}
            </button>
          </form>
        )}

        <div id="recaptcha-container" />
      </div>
    </AuthPageLayout>
  );
}

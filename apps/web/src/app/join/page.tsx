'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { createUserWithEmailAndPassword, signOut } from 'firebase/auth';
import { doc, getDoc } from 'firebase/firestore';
import { ArrowRight, Eye, EyeOff, KeyRound, Lock, Mail, ShieldCheck, User } from 'lucide-react';
import {
  getAuthInstance,
  getDb,
  ensureUserProfile,
  minorFieldsFromDateOfBirth,
  isUserMinor,
  getMinorAgeThreshold,
  submitMinorJoinRequest,
  addUserToFamilyGroup,
  Relationship,
  ASSIGNABLE_RELATIONSHIPS,
  findGroupByInviteCode,
  familyMemberDocId,
} from '@familyline/shared';
import { AuthPageLayout } from '@/components/AuthPageLayout';
import { useAuthContext } from '@/components/AuthProvider';

const JOIN_LABELS: Record<Exclude<Relationship, 'admin'>, string> = {
  parent: 'Parent',
  sibling: 'Sibling',
  uncle_aunt: 'Uncle / Aunt',
  cousin: 'Cousin',
  niece_nephew: 'Niece / Nephew',
  in_law: 'In-law',
};

function joinErrorMessage(err: unknown): string {
  const code = (err as { code?: string } | null)?.code ?? '';
  if (code === 'auth/email-already-in-use') {
    return 'This email already has an account. Sign in below, then join with your invite code.';
  }
  if (code === 'auth/invalid-email') return 'Please enter a valid email address.';
  if (code === 'auth/network-request-failed' || code.endsWith('unavailable')) {
    return 'Could not connect. Check your internet connection and try again.';
  }
  if (code.endsWith('permission-denied')) {
    return 'We could not add you to this family. Ask your family admin for a new invite code and try again.';
  }
  return err instanceof Error ? err.message : 'Could not join family circle.';
}

export default function JoinPage() {
  const router = useRouter();
  const { firebaseUser, userProfile, loading: authLoading } = useAuthContext();
  const [inviteCode, setInviteCode] = useState('');
  const [displayName, setDisplayName] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [dateOfBirth, setDateOfBirth] = useState('');
  const [relationship, setRelationship] = useState<Relationship>('cousin');
  const [showPassword, setShowPassword] = useState(false);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  // Someone who already has an account only needs a code. Held still while
  // submitting, because creating the account signs them in halfway through.
  const [account, setAccount] = useState<{ email: string; name: string; dob: string } | null>(null);
  useEffect(() => {
    if (loading || authLoading) return;
    setAccount(
      firebaseUser
        ? {
            email: firebaseUser.email ?? '',
            name: userProfile?.displayName ?? '',
            dob: userProfile?.dateOfBirth ?? '',
          }
        : null
    );
  }, [loading, authLoading, firebaseUser, userProfile]);

  const handleJoin = async (e: React.FormEvent) => {
    e.preventDefault();
    setLoading(true);
    setError('');

    const normalized = inviteCode.replace(/[^A-Z0-9]/gi, '').toUpperCase();
    if (normalized.length !== 6) {
      setError('Please enter a valid 6-character invite code.');
      setLoading(false);
      return;
    }

    try {
      const name = account?.name || displayName.trim();
      const dob = account?.dob || dateOfBirth;

      // Invite codes can only be looked up by someone signed in, so the account
      // comes first. If a later step fails they stay signed in and can retry.
      let user = getAuthInstance().currentUser;
      if (!user) {
        user = (await createUserWithEmailAndPassword(getAuthInstance(), email, password)).user;
      }
      if (!account?.name || !account.dob) {
        await ensureUserProfile(user, {
          email: user.email ?? email,
          ...(account?.name ? {} : { displayName: name }),
          ...(account?.dob ? {} : minorFieldsFromDateOfBirth(dob)),
        });
      }

      const group = await findGroupByInviteCode(normalized);
      if (!group) {
        setError(
          account
            ? 'Group not found. Check your invite code and try again.'
            : 'Your account is ready, but we could not find that invite code. Check it and try again.'
        );
        return;
      }

      const groupId = group.id;
      const groupName = group.name ?? 'Family';

      const membership = await getDoc(
        doc(getDb(), 'familyMembers', familyMemberDocId(user.uid, groupId))
      );
      if (membership.exists()) {
        router.replace('/');
        return;
      }

      const threshold = await getMinorAgeThreshold();
      const isMinor = userProfile?.isMinor || minorFieldsFromDateOfBirth(dob).isMinor;

      if (isUserMinor({ dateOfBirth: dob, isMinor }, threshold)) {
        await submitMinorJoinRequest({
          user: {
            uid: user.uid,
            displayName: name,
            email: user.email ?? email,
            dateOfBirth: dob,
          },
          groupId,
          groupName,
          relationship,
        });
      } else {
        await addUserToFamilyGroup({
          uid: user.uid,
          displayName: name,
          groupId,
          relationship,
          inviteCode: normalized,
          photoURL: userProfile?.photoURL ?? '',
          phone: userProfile?.phone ?? '',
        });
      }

      router.replace('/');
    } catch (err) {
      setError(joinErrorMessage(err));
    } finally {
      setLoading(false);
    }
  };

  return (
    <AuthPageLayout tagline="The Digital Hearth for your loved ones.">
      <div className="auth-card">
        <h1 className="text-xl font-bold text-navy">Join Your Family</h1>
        <p className="mt-1 text-sm text-navy/60">
          {account
            ? 'Enter your invite code to connect with your circle.'
            : 'Enter your details to connect with your circle.'}
        </p>

        {error && (
          <div className="mt-4 rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">{error}</div>
        )}

        <form onSubmit={handleJoin} className="mt-6 space-y-5">
          <div>
            <label className="mb-2 flex items-center gap-2 text-sm font-semibold text-brand">
              <KeyRound className="h-4 w-4" />
              Family Invite Code
            </label>
            <input
              type="text"
              placeholder="ENTER THE 6-DIGIT CODE"
              value={inviteCode}
              onChange={(e) =>
                setInviteCode(
                  e.target.value
                    .replace(/[^A-Z0-9]/gi, '')
                    .toUpperCase()
                    .slice(0, 6)
                )
              }
              className="input-field text-center font-bold tracking-[0.25em]"
              maxLength={6}
              required
            />
            <p className="mt-1.5 flex items-center gap-1 text-xs text-navy/50">
              <KeyRound className="h-3 w-3" />
              This code was shared by a family member.
            </p>
          </div>

          <div className="relative py-2">
            <div className="absolute inset-0 flex items-center">
              <div className="w-full border-t border-navy/10" />
            </div>
            <div className="relative flex justify-center">
              <span className="bg-white px-3 text-xs font-bold uppercase tracking-wider text-navy/40">
                Your Info
              </span>
            </div>
          </div>

          {!account?.name && (
            <div>
              <label className="mb-1 block text-sm font-medium text-navy/70">Full Name</label>
              <div className="relative">
                <User className="absolute left-3 top-1/2 h-5 w-5 -translate-y-1/2 text-navy/30" />
                <input
                  type="text"
                  placeholder="Grandma Rose or Uncle Ben"
                  value={displayName}
                  onChange={(e) => setDisplayName(e.target.value)}
                  className="input-field-icon"
                  required
                />
              </div>
            </div>
          )}

          {!account && (
            <div>
              <label className="mb-1 block text-sm font-medium text-navy/70">Email Address</label>
              <div className="relative">
                <Mail className="absolute left-3 top-1/2 h-5 w-5 -translate-y-1/2 text-navy/30" />
                <input
                  type="email"
                  placeholder="name@example.com"
                  value={email}
                  onChange={(e) => setEmail(e.target.value)}
                  className="input-field-icon"
                  required
                />
              </div>
            </div>
          )}

          {!account && (
            <div>
              <label className="mb-1 block text-sm font-medium text-navy/70">Create Password</label>
              <div className="relative">
                <Lock className="absolute left-3 top-1/2 h-5 w-5 -translate-y-1/2 text-navy/30" />
                <input
                  type={showPassword ? 'text' : 'password'}
                  placeholder="At least 12 characters"
                  value={password}
                  onChange={(e) => setPassword(e.target.value)}
                  className="input-field-icon pr-11"
                  minLength={12}
                  required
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
          )}

          {!account?.dob && (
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
          )}

          <div>
            <label className="mb-1 block text-sm font-medium text-navy/70">
              Your Role in the Family
            </label>
            <select
              value={relationship}
              onChange={(e) => setRelationship(e.target.value as Relationship)}
              className="input-field"
            >
              {ASSIGNABLE_RELATIONSHIPS.map((rel) => (
                <option key={rel} value={rel}>
                  {JOIN_LABELS[rel as Exclude<Relationship, 'admin'>]}
                </option>
              ))}
            </select>
          </div>

          <div className="flex items-start gap-3 rounded-xl bg-emerald-50 px-4 py-3">
            <ShieldCheck className="mt-0.5 h-5 w-5 shrink-0 text-emerald-600" />
            <p className="text-sm text-emerald-900">
              <span className="font-semibold">Your family circle is private and secure.</span> We
              encrypt all shared memories and personal data.
            </p>
          </div>

          <button type="submit" disabled={loading} className="btn-navy w-full py-4">
            {loading ? 'Joining...' : 'Join Your Family Circle'}
            {!loading && <ArrowRight className="h-5 w-5" />}
          </button>
        </form>

        <p className="mt-6 text-center text-sm text-navy/60">
          {account ? (
            <>
              Signed in{account.email && ` as ${account.email}`}.{' '}
              <button
                type="button"
                onClick={() => void signOut(getAuthInstance())}
                disabled={loading}
                className="font-semibold text-brand hover:underline"
              >
                Not you? Sign out
              </button>
            </>
          ) : (
            <>
              Already have an account?{' '}
              <Link href="/login" className="font-semibold text-brand hover:underline">
                Sign in
              </Link>
            </>
          )}
        </p>
      </div>
    </AuthPageLayout>
  );
}

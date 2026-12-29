'use client';

import { useState } from 'react';
import { signOut } from 'firebase/auth';
import { doc, updateDoc } from 'firebase/firestore';
import { getAuthInstance, getDb, TERMS_VERSION } from '@familyline/shared';
import { friendlyError } from '@/lib/friendlyError';
import { PRIVACY_URL, RULES_URL, TERMS_URL } from '@/lib/site';

/** What a profile stores once someone ticks the box. */
export const agreedToTerms = () => ({
  acceptedTerms: TERMS_VERSION,
  acceptedTermsAt: Date.now(),
});

function PageLink({ href, children }: { href: string; children: string }) {
  return (
    <a className="font-semibold underline" href={href} target="_blank" rel="noreferrer">
      {children}
    </a>
  );
}

/** The box someone ticks before they can use FamilyLine. */
export function AgreeToTermsBox({
  agreed,
  onChange,
}: {
  agreed: boolean;
  onChange: (agreed: boolean) => void;
}) {
  return (
    <label className="flex min-h-touch cursor-pointer items-start gap-3 text-sm text-navy/80">
      <input
        type="checkbox"
        checked={agreed}
        onChange={(e) => onChange(e.target.checked)}
        className="mt-0.5 h-5 w-5 shrink-0 accent-brand"
        required
      />
      <span>
        I agree to the <PageLink href={TERMS_URL}>terms</PageLink>, the{' '}
        <PageLink href={RULES_URL}>community rules</PageLink> and the{' '}
        <PageLink href={PRIVACY_URL}>privacy policy</PageLink>. If I am not an adult, my parent or
        guardian agrees too.
      </span>
    </label>
  );
}

/** Shown instead of the page to anyone who has not agreed to the current terms. */
export function AgreeToTermsScreen({ uid }: { uid: string }) {
  const [agreed, setAgreed] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  const save = async (e: React.FormEvent) => {
    e.preventDefault();
    setSaving(true);
    setError('');
    try {
      await updateDoc(doc(getDb(), 'users', uid), agreedToTerms());
    } catch (err) {
      setError(friendlyError(err));
    } finally {
      setSaving(false);
    }
  };

  return (
    <form onSubmit={save} className="auth-card space-y-4">
      <h1 className="text-xl font-bold text-navy">Before you continue</h1>
      <p className="text-navy/80">
        Please read what we ask of everyone on FamilyLine. Be kind, be yourself, and share only what
        is yours. Bullying, hate and sexual content are not allowed. FamilyLine can’t call emergency
        numbers.
      </p>
      <AgreeToTermsBox agreed={agreed} onChange={setAgreed} />
      {error && (
        <p role="alert" className="text-sm text-red-700">
          {error}
        </p>
      )}
      <button type="submit" disabled={!agreed || saving} className="btn-navy w-full">
        {saving ? 'Saving…' : 'Continue'}
      </button>
      <button
        type="button"
        className="btn-secondary w-full"
        onClick={() => void signOut(getAuthInstance())}
      >
        Sign out
      </button>
    </form>
  );
}

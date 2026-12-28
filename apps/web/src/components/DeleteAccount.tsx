'use client';

import { FormEvent, useState } from 'react';
import { User as FirebaseUser } from 'firebase/auth';
import { deleteAccount, hasPassword } from '@familyline/shared';
import { friendlyError } from '@/lib/friendlyError';

const DELETED = [
  'Your profile, photo and phone number',
  'The photos, videos and news you shared',
  'Your private chats, for both people',
  'Your call history',
];

export function DeleteAccount({ user }: { user: FirebaseUser }) {
  const [open, setOpen] = useState(false);
  const [password, setPassword] = useState('');
  const [working, setWorking] = useState(false);
  const [error, setError] = useState('');
  const needsPassword = hasPassword(user);

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    if (!window.confirm('Delete your account?\n\nThis can’t be undone.')) return;
    setWorking(true);
    setError('');
    try {
      // Signing out follows by itself, and that opens the welcome page.
      await deleteAccount(user, needsPassword ? password : undefined);
    } catch (err) {
      const code = (err as { code?: string }).code;
      setError(
        code === 'auth/requires-recent-login'
          ? 'To make sure it’s you, please sign out, sign in again and come back here.'
          : code === 'auth/invalid-credential' || code === 'auth/wrong-password'
            ? 'That password isn’t right. Please try again.'
            : friendlyError(err, 'We couldn’t delete your account. Please try again.')
      );
      setWorking(false);
    }
  };

  if (!open) {
    return (
      <button
        type="button"
        onClick={() => setOpen(true)}
        className="mt-3 min-h-touch w-full text-sm font-semibold text-navy/70 underline"
      >
        Delete my account
      </button>
    );
  }

  return (
    <form onSubmit={submit} className="card mt-6 space-y-4">
      <h2 className="text-lg font-bold text-navy">Delete my account</h2>
      <p className="text-navy">
        This deletes your account and everything FamilyLine keeps about you:
      </p>
      <ul className="list-disc space-y-1 pl-5 text-navy">
        {DELETED.map((line) => (
          <li key={line}>{line}</li>
        ))}
      </ul>
      <p className="text-sm text-navy/70">
        If you run a family, whoever joined first after you becomes its admin. To choose someone
        yourself, do that above first. A family with nobody else in it is deleted.
      </p>
      {needsPassword && (
        <label className="block">
          <span className="mb-1 block text-sm font-medium text-navy/70">Your password</span>
          <input
            type="password"
            autoComplete="current-password"
            value={password}
            onChange={(e) => setPassword(e.target.value)}
            className="input-field"
            required
          />
        </label>
      )}
      {error && (
        <p role="alert" className="rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">
          {error}
        </p>
      )}
      <div className="flex gap-3">
        <button
          type="button"
          onClick={() => {
            setOpen(false);
            setPassword('');
            setError('');
          }}
          disabled={working}
          className="btn-secondary flex-1 !px-4"
        >
          Keep it
        </button>
        <button
          type="submit"
          disabled={working}
          className="btn-primary flex-1 !bg-red-700 !px-4 hover:!bg-red-800"
        >
          {working ? 'Deleting…' : 'Delete'}
        </button>
      </div>
    </form>
  );
}

'use client';

import { useState } from 'react';
import { X, Link2 } from 'lucide-react';
import { friendlyError } from '@/lib/friendlyError';

interface ConnectFamiliesModalProps {
  open: boolean;
  onClose: () => void;
  onSubmit: (inviteCode: string) => Promise<void>;
  isGroupAdmin: boolean;
}

export function ConnectFamiliesModal({
  open,
  onClose,
  onSubmit,
  isGroupAdmin,
}: ConnectFamiliesModalProps) {
  const [inviteCode, setInviteCode] = useState('');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');

  if (!open) return null;

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!inviteCode.trim()) {
      setError('Please enter an invite code.');
      return;
    }

    setLoading(true);
    setError('');
    try {
      await onSubmit(inviteCode.trim());
      setInviteCode('');
      onClose();
    } catch (err) {
      setError(friendlyError(err, 'We couldn’t send that. Please try again.'));
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="fixed inset-0 z-[60] flex items-end justify-center bg-navy/40 p-4 sm:items-center">
      <div className="w-full max-w-md rounded-2xl bg-white p-6 shadow-xl" role="dialog" aria-modal="true">
        <div className="mb-4 flex items-start justify-between gap-3">
          <div className="flex items-center gap-3">
            <div className="flex h-11 w-11 items-center justify-center rounded-full bg-navy/10">
              <Link2 className="h-5 w-5 text-navy" />
            </div>
            <div>
              <h2 className="text-lg font-semibold text-navy">Link another family</h2>
              <p className="text-sm text-navy/60">So both families can call each other</p>
            </div>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="flex min-h-touch min-w-touch items-center justify-center rounded-full text-navy/50 hover:bg-warm-cream"
            aria-label="Close"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        {!isGroupAdmin ? (
          <p className="rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-800">
            Only your family admin can do this. Please ask them to link the other family.
          </p>
        ) : (
          <form onSubmit={handleSubmit} className="space-y-4">
            <p className="text-sm text-navy/70">
              Ask someone in the other family for their code and type it here. FamilyLine
              support checks and approves each link.
            </p>
            <input
              type="text"
              placeholder="Their family code"
              aria-label="Their family code"
              value={inviteCode}
              onChange={(e) => {
                setInviteCode(e.target.value);
                if (error) setError('');
              }}
              className="input-field uppercase"
              autoFocus
            />
            {error && (
              <div className="rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">{error}</div>
            )}
            <button type="submit" disabled={loading} className="btn-primary w-full">
              {loading ? 'Sending…' : 'Ask to link'}
            </button>
          </form>
        )}
      </div>
    </div>
  );
}

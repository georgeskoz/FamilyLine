'use client';

import {
  ASSIGNABLE_RELATIONSHIPS,
  Relationship,
} from '@familyline/shared';
import { X } from 'lucide-react';

const JOIN_RELATIONSHIP_LABELS: Record<
  Exclude<Relationship, 'admin'>,
  string
> = {
  parent: 'Parent',
  sibling: 'Sibling',
  uncle_aunt: 'Uncle/Aunt',
  cousin: 'Cousin',
  niece_nephew: 'Niece/Nephew',
  in_law: 'In-law',
};

interface JoinGroupModalProps {
  open: boolean;
  step: 'code' | 'relationship';
  code: string;
  groupName: string;
  relationship: Relationship;
  loading: boolean;
  error: string;
  onCodeChange: (value: string) => void;
  onRelationshipChange: (value: Relationship) => void;
  onValidateCode: () => void;
  onConfirmJoin: () => void;
  onBack: () => void;
  onClose: () => void;
}

export function JoinGroupModal({
  open,
  step,
  code,
  groupName,
  relationship,
  loading,
  error,
  onCodeChange,
  onRelationshipChange,
  onValidateCode,
  onConfirmJoin,
  onBack,
  onClose,
}: JoinGroupModalProps) {
  if (!open) return null;

  const normalized = code.replace(/[^A-Z0-9]/gi, '').toUpperCase().slice(0, 6);

  return (
    <div className="fixed inset-0 z-[60] flex items-end justify-center bg-navy/40 p-4 sm:items-center">
      <div className="w-full max-w-md rounded-2xl bg-white p-6 shadow-xl" role="dialog" aria-modal="true">
        <div className="mb-4 flex items-start justify-between gap-3">
          <div>
            <h2 className="text-lg font-semibold text-navy">
              {step === 'code' ? 'Join a Group' : 'Your Relationship'}
            </h2>
            <p className="text-sm text-navy/60">
              {step === 'code'
                ? 'Enter the 6-character invite code from your family admin.'
                : `What is your relationship to ${groupName || 'this family'}?`}
            </p>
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

        {step === 'code' ? (
          <form
            onSubmit={(e) => {
              e.preventDefault();
              onValidateCode();
            }}
            className="space-y-4"
          >
            <input
              type="text"
              inputMode="text"
              autoComplete="off"
              placeholder="ABC123"
              maxLength={6}
              value={normalized}
              onChange={(e) =>
                onCodeChange(e.target.value.replace(/[^A-Z0-9]/gi, '').toUpperCase().slice(0, 6))
              }
              className="input-field text-center text-2xl tracking-[0.35em] uppercase"
              autoFocus
              aria-invalid={Boolean(error)}
              aria-describedby={error ? 'join-group-error' : undefined}
            />
            {error && (
              <div id="join-group-error" className="rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">
                {error}
              </div>
            )}
            <button
              type="submit"
              disabled={loading || normalized.length !== 6}
              className="btn-primary w-full"
            >
              {loading ? 'Checking...' : 'Continue'}
            </button>
          </form>
        ) : (
          <form
            onSubmit={(e) => {
              e.preventDefault();
              onConfirmJoin();
            }}
            className="space-y-4"
          >
            <label className="block">
              <span className="mb-1 block text-sm font-medium text-navy/70">Relationship</span>
              <select
                value={relationship === 'admin' ? 'cousin' : relationship}
                onChange={(e) => onRelationshipChange(e.target.value as Relationship)}
                className="input-field"
                autoFocus
              >
                {ASSIGNABLE_RELATIONSHIPS.map((rel) => (
                  <option key={rel} value={rel}>
                    {JOIN_RELATIONSHIP_LABELS[rel as Exclude<Relationship, 'admin'>]}
                  </option>
                ))}
              </select>
            </label>
            {error && (
              <div className="rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">{error}</div>
            )}
            <button type="submit" disabled={loading} className="btn-primary w-full">
              {loading ? 'Joining...' : 'Join Group'}
            </button>
            <button
              type="button"
              onClick={onBack}
              disabled={loading}
              className="btn-secondary w-full"
            >
              Back
            </button>
          </form>
        )}
      </div>
    </div>
  );
}

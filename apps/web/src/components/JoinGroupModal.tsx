'use client';

import { ASSIGNABLE_RELATIONSHIPS, Relationship } from '@familyline/shared';
import { X } from 'lucide-react';
import { RELATIONSHIP_CHOICE_LABELS } from '@/lib/relationships';

interface JoinGroupModalProps {
  open: boolean;
  step: 'code' | 'relationship';
  code: string;
  groupName: string;
  relationship: Relationship | '';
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

  const normalized = code
    .replace(/[^A-Z0-9]/gi, '')
    .toUpperCase()
    .slice(0, 6);

  return (
    <div className="fixed inset-0 z-[60] flex items-end justify-center bg-navy/40 p-4 sm:items-center">
      <div
        className="w-full max-w-md rounded-2xl bg-white p-6 shadow-xl"
        role="dialog"
        aria-modal="true"
      >
        <div className="mb-4 flex items-start justify-between gap-3">
          <div>
            <h2 className="text-lg font-semibold text-navy">
              {step === 'code' ? 'Join your family' : 'Almost done'}
            </h2>
            <p className="text-sm text-navy/60">
              {step === 'code'
                ? 'Type the code someone in your family sent you. It has 6 letters and numbers.'
                : `How are you related to ${groupName || 'this family'}?`}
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
              aria-label="Family code"
              placeholder="ABC123"
              maxLength={6}
              value={normalized}
              onChange={(e) =>
                onCodeChange(
                  e.target.value
                    .replace(/[^A-Z0-9]/gi, '')
                    .toUpperCase()
                    .slice(0, 6)
                )
              }
              className="input-field text-center text-2xl tracking-[0.35em] uppercase"
              autoFocus
              aria-invalid={Boolean(error)}
              aria-describedby={error ? 'join-group-error' : undefined}
            />
            {error && (
              <div
                id="join-group-error"
                className="rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700"
              >
                {error}
              </div>
            )}
            <button
              type="submit"
              disabled={loading || normalized.length !== 6}
              className="btn-primary w-full"
            >
              {loading ? 'Checking…' : 'Next'}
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
              <span className="mb-1 block text-sm font-medium text-navy/70">I’m a…</span>
              <select
                value={relationship}
                onChange={(e) => onRelationshipChange(e.target.value as Relationship)}
                className="input-field"
                autoFocus
                required
              >
                <option value="" disabled>
                  Choose one
                </option>
                {ASSIGNABLE_RELATIONSHIPS.map((rel) => (
                  <option key={rel} value={rel}>
                    {RELATIONSHIP_CHOICE_LABELS[rel as Exclude<Relationship, 'admin'>]}
                  </option>
                ))}
              </select>
            </label>
            {error && (
              <div className="rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">{error}</div>
            )}
            <button type="submit" disabled={loading} className="btn-primary w-full">
              {loading ? 'Joining…' : 'Join family'}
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

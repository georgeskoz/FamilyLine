'use client';

import { X } from 'lucide-react';

interface CreateGroupModalProps {
  open: boolean;
  name: string;
  loading: boolean;
  error: string;
  onNameChange: (value: string) => void;
  onSubmit: () => void;
  onClose: () => void;
}

export function CreateGroupModal({
  open,
  name,
  loading,
  error,
  onNameChange,
  onSubmit,
  onClose,
}: CreateGroupModalProps) {
  if (!open) return null;

  return (
    <div className="fixed inset-0 z-[60] flex items-end justify-center bg-navy/40 p-4 sm:items-center">
      <div className="w-full max-w-md rounded-2xl bg-white p-6 shadow-xl" role="dialog" aria-modal="true">
        <div className="mb-4 flex items-start justify-between gap-3">
          <div>
            <h2 className="text-lg font-semibold text-navy">Start a new family</h2>
            <p className="text-sm text-navy/60">You’ll be its admin, and can invite everyone next.</p>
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
        <form
          onSubmit={(e) => {
            e.preventDefault();
            onSubmit();
          }}
          className="space-y-4"
        >
          <input
            type="text"
            placeholder="For example, The Haddads"
            aria-label="Family name"
            value={name}
            onChange={(e) => onNameChange(e.target.value)}
            className="input-field"
            autoFocus
          />
          {error && (
            <div className="rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">{error}</div>
          )}
          <button type="submit" disabled={loading} className="btn-primary w-full">
            {loading ? 'Creating…' : 'Create family'}
          </button>
        </form>
      </div>
    </div>
  );
}

'use client';

import { useEffect } from 'react';
import { CheckCircle2, X } from 'lucide-react';

interface ToastProps {
  message: string;
  open: boolean;
  onClose: () => void;
  durationMs?: number;
}

export function Toast({ message, open, onClose, durationMs = 3500 }: ToastProps) {
  useEffect(() => {
    if (!open) return;
    const timer = window.setTimeout(onClose, durationMs);
    return () => window.clearTimeout(timer);
  }, [open, onClose, durationMs]);

  if (!open || !message) return null;

  return (
    <div className="fixed bottom-24 left-1/2 z-[60] w-[calc(100%-2rem)] max-w-md -translate-x-1/2 sm:bottom-8">
      <div
        role="status"
        className="flex items-center gap-3 rounded-xl bg-navy px-4 py-3 text-white shadow-lg"
      >
        <CheckCircle2 className="h-5 w-5 shrink-0 text-emerald-300" />
        <p className="flex-1 text-sm font-medium">{message}</p>
        <button
          type="button"
          onClick={onClose}
          className="flex min-h-touch min-w-touch items-center justify-center rounded-full text-white/70 hover:bg-white/10 hover:text-white"
          aria-label="Dismiss"
        >
          <X className="h-4 w-4" />
        </button>
      </div>
    </div>
  );
}

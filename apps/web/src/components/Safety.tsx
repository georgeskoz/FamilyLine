'use client';

import { createContext, ReactNode, useContext, useMemo, useState } from 'react';
import { MoreVertical, X } from 'lucide-react';
import {
  blockPerson,
  Report,
  REPORT_REASON_LABELS,
  ReportTarget,
  sendReport,
  unblockPerson,
} from '@familyline/shared';
import { useAuthContext } from '@/components/AuthProvider';
import { Toast } from '@/components/Toast';
import { friendlyError } from '@/lib/friendlyError';

interface SafetyActions {
  report: (target: ReportTarget) => void;
  block: (uid: string, name: string) => Promise<void>;
  unblock: (uid: string, name: string) => Promise<void>;
}

const SafetyContext = createContext<SafetyActions | null>(null);

const nameOr = (name: string) => name.trim() || 'this person';

/** Whether the signed-in person blocked someone, or reported something and no longer sees it. */
export function useHiddenFromMe() {
  const { userProfile } = useAuthContext();
  const people = userProfile?.blockedPeople;
  const content = userProfile?.hiddenContent;
  return useMemo(
    () => ({
      isBlocked: (uid: string) => Boolean(people && uid in people),
      isHidden: (id: string) => Boolean(content?.includes(id)),
    }),
    [people, content]
  );
}

/** Holds the report form and the messages, which must outlive the thing they are about. */
export function SafetyProvider({ children }: { children: ReactNode }) {
  const { firebaseUser } = useAuthContext();
  const uid = firebaseUser?.uid;
  const [target, setTarget] = useState<ReportTarget | null>(null);
  const [message, setMessage] = useState('');

  const actions = useMemo<SafetyActions>(() => {
    const save = async (work: () => Promise<void>, done: string, failed: string) => {
      try {
        await work();
        setMessage(done);
      } catch (err) {
        setMessage(friendlyError(err, failed));
      }
    };
    return {
      report: setTarget,
      block: async (otherUid, otherName) => {
        const name = nameOr(otherName);
        if (
          !uid ||
          !window.confirm(
            `Block ${name}?\n\nThey won’t be able to call or message you, and you won’t see what they share. We don’t tell them. You can unblock them in Settings.`
          )
        ) {
          return;
        }
        await save(
          () => blockPerson(uid, otherUid, name),
          `${name} is blocked.`,
          `We couldn’t block ${name}. Please try again.`
        );
      },
      unblock: async (otherUid, otherName) => {
        const name = nameOr(otherName);
        if (!uid) return;
        await save(
          () => unblockPerson(uid, otherUid),
          `${name} is unblocked.`,
          `We couldn’t unblock ${name}. Please try again.`
        );
      },
    };
  }, [uid]);

  return (
    <SafetyContext.Provider value={actions}>
      {children}
      {target && uid && (
        <ReportDialog
          target={target}
          uid={uid}
          onClose={() => setTarget(null)}
          onSent={() => {
            setTarget(null);
            setMessage('Thank you. FamilyLine will look at this within 24 hours.');
          }}
        />
      )}
      <Toast message={message} open={Boolean(message)} onClose={() => setMessage('')} tone="info" />
    </SafetyContext.Provider>
  );
}

/** Only works below `AppShell`. */
export function useSafetyActions(): SafetyActions {
  const actions = useContext(SafetyContext);
  if (!actions) throw new Error('useSafetyActions needs AppShell around it');
  return actions;
}

interface SafetyMenuProps {
  target: ReportTarget;
  /** Extra choices shown last, such as removing someone from the family. */
  more?: { label: string; onClick: () => void }[];
}

/** The “…” menu on anything another person shared: report it, or block them. */
export function SafetyMenu({ target, more = [] }: SafetyMenuProps) {
  const { firebaseUser } = useAuthContext();
  const { isBlocked } = useHiddenFromMe();
  const { report, block, unblock } = useSafetyActions();
  const [open, setOpen] = useState(false);

  const { reportedUid, reportedName } = target;
  if (!reportedUid || reportedUid === firebaseUser?.uid) return null;

  const blocked = isBlocked(reportedUid);
  const choices = [
    { label: 'Report', onClick: () => report(target) },
    {
      label: `${blocked ? 'Unblock' : 'Block'} ${nameOr(reportedName)}`,
      onClick: () => void (blocked ? unblock : block)(reportedUid, reportedName),
    },
    ...more,
  ];

  return (
    <div
      className="relative shrink-0"
      onKeyDown={(e) => {
        if (e.key === 'Escape') setOpen(false);
      }}
    >
      <button
        type="button"
        onClick={() => setOpen((value) => !value)}
        className="flex min-h-touch min-w-touch items-center justify-center rounded-full text-navy/60 hover:bg-navy/5 hover:text-navy"
        aria-label={`Choices for ${nameOr(reportedName)}`}
        aria-expanded={open}
      >
        <MoreVertical className="h-5 w-5" />
      </button>
      {open && (
        <>
          <div className="fixed inset-0 z-40" onClick={() => setOpen(false)} aria-hidden />
          <ul className="absolute right-0 top-full z-50 w-60 rounded-xl bg-white p-1 text-left shadow-lg ring-1 ring-navy/10">
            {choices.map((choice) => (
              <li key={choice.label}>
                <button
                  type="button"
                  className="min-h-touch w-full rounded-lg px-3 text-left font-medium text-navy hover:bg-navy/5"
                  onClick={() => {
                    setOpen(false);
                    choice.onClick();
                  }}
                >
                  {choice.label}
                </button>
              </li>
            ))}
          </ul>
        </>
      )}
    </div>
  );
}

function ReportDialog({
  target,
  uid,
  onClose,
  onSent,
}: {
  target: ReportTarget;
  uid: string;
  onClose: () => void;
  onSent: () => void;
}) {
  const [reason, setReason] = useState<Report['reason'] | null>(null);
  const [note, setNote] = useState('');
  const [sending, setSending] = useState(false);
  const [error, setError] = useState('');

  const send = async () => {
    if (!reason) return;
    setSending(true);
    setError('');
    try {
      await sendReport(uid, target, reason, note);
      onSent();
    } catch (err) {
      setError(friendlyError(err, 'We couldn’t send your report. Please try again.'));
      setSending(false);
    }
  };

  const title =
    target.targetType === 'person'
      ? `Report ${nameOr(target.reportedName)}`
      : 'What’s wrong with this?';

  return (
    <div className="fixed inset-0 z-[60] flex items-end justify-center bg-navy/40 p-4 sm:items-center">
      <div
        className="max-h-[90vh] w-full max-w-md overflow-y-auto rounded-2xl bg-white p-6 shadow-xl"
        role="dialog"
        aria-modal="true"
        aria-label={title}
      >
        <div className="mb-3 flex items-start justify-between gap-3">
          <h2 className="text-lg font-semibold text-navy">{title}</h2>
          <button
            type="button"
            onClick={onClose}
            className="-mr-2 -mt-2 flex min-h-touch min-w-touch items-center justify-center rounded-full text-navy/50 hover:bg-warm-cream"
            aria-label="Close"
          >
            <X className="h-5 w-5" />
          </button>
        </div>
        <p className="mb-3 text-sm text-navy/70">
          {target.targetType === 'message'
            ? 'FamilyLine will see this one message, not the rest of your chat. Your family won’t know you reported it.'
            : 'Only FamilyLine will see your report. Your family won’t know you sent it.'}
        </p>
        <fieldset className="mb-3">
          <legend className="sr-only">Why are you reporting this?</legend>
          {Object.entries(REPORT_REASON_LABELS).map(([value, label]) => (
            <label key={value} className="flex min-h-touch items-center gap-3 text-navy">
              <input
                type="radio"
                name="report-reason"
                className="h-5 w-5 accent-brand"
                checked={reason === value}
                onChange={() => setReason(value as Report['reason'])}
              />
              {label}
            </label>
          ))}
        </fieldset>
        <textarea
          value={note}
          onChange={(e) => setNote(e.target.value)}
          maxLength={500}
          rows={2}
          aria-label="Anything else? (optional)"
          placeholder="Anything else? (optional)"
          className="input-field mb-3"
        />
        {error && (
          <p role="alert" className="mb-3 rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">
            {error}
          </p>
        )}
        <button
          type="button"
          onClick={() => void send()}
          disabled={!reason || sending}
          className="btn-primary w-full"
        >
          {sending ? 'Sending…' : 'Send report'}
        </button>
      </div>
    </div>
  );
}

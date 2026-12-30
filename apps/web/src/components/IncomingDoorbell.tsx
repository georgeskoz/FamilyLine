'use client';

import { useEffect, useState } from 'react';
import { collection, onSnapshot, query, where } from 'firebase/firestore';
import { Bell } from 'lucide-react';
import {
  answerDoorbell,
  DoorbellEvent,
  FamilyGroup,
  getDb,
  useDoorbellEvents,
} from '@familyline/shared';
import { useAuthContext } from '@/components/AuthProvider';
import { useHiddenFromMe } from '@/components/Safety';
import { playDoorbell } from '@/lib/doorbellChime';
import { friendlyError } from '@/lib/friendlyError';

// Kept outside React, because every page has its own AppShell.
const putOff = new Set<string>();

/** Shows and sounds the doorbell on any page when a relative rings it. */
export function IncomingDoorbell({ groups }: { groups: FamilyGroup[] }) {
  const { firebaseUser, userProfile } = useAuthContext();
  const uid = firebaseUser?.uid ?? '';
  const { isBlocked } = useHiddenFromMe();
  const [ownGroupIds, setOwnGroupIds] = useState<string[]>([]);
  const [, refresh] = useState(0);

  // Linked families are in `groups` too, but their door is not yours.
  useEffect(() => {
    if (!uid) return;
    return onSnapshot(
      query(collection(getDb(), 'familyMembers'), where('uid', '==', uid)),
      (snap) => setOwnGroupIds(snap.docs.map((d) => String(d.data().groupId))),
      (err) => console.error('[doorbell] could not load families:', err)
    );
  }, [uid]);

  const { ringing } = useDoorbellEvents(
    groups.map((g) => g.id).filter((id) => ownGroupIds.includes(id))
  );
  const event = ringing.find(
    (e) => e.ringerUid !== uid && !isBlocked(e.ringerUid) && !putOff.has(e.id)
  );
  if (!uid || !event) return null;

  const answer = (coming: boolean) =>
    answerDoorbell(event.id, uid, userProfile?.displayName ?? '', coming);

  return (
    <DoorbellAlert
      key={event.id}
      event={event}
      onLater={() => {
        putOff.add(event.id);
        refresh((n) => n + 1);
        // It closes at once, even when the answer can't be sent.
        answer(false).catch((err) => console.error('[doorbell] could not answer:', err));
      }}
      onAnswer={() => answer(true)}
    />
  );
}

function DoorbellAlert({
  event,
  onLater,
  onAnswer,
}: {
  event: DoorbellEvent;
  onLater: () => void;
  onAnswer: () => Promise<void>;
}) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => playDoorbell(), []);

  const answer = async () => {
    setBusy(true);
    setError('');
    try {
      await onAnswer();
    } catch (err) {
      setError(friendlyError(err));
      setBusy(false);
    }
  };

  return (
    <div className="fixed inset-0 z-[90] flex items-end justify-center bg-navy/40 p-4 sm:items-center">
      <div
        role="alertdialog"
        aria-modal="true"
        aria-label="Doorbell"
        className="w-full max-w-md rounded-2xl bg-white p-6 text-center shadow-xl"
      >
        <div className="mx-auto mb-4 flex h-20 w-20 items-center justify-center rounded-full bg-accent/20">
          <Bell className="h-10 w-10 animate-pulse text-amber-700" aria-hidden />
        </div>
        <p className="text-2xl font-bold text-navy">{event.ringerName}</p>
        <p className="mt-1 text-navy/70">is at the door · {event.groupName}</p>
        {error && (
          <p role="alert" className="mt-4 rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">
            {error}
          </p>
        )}
        <div className="mt-6 flex gap-3">
          <button type="button" onClick={onLater} disabled={busy} className="btn-secondary flex-1">
            Later
          </button>
          <button
            type="button"
            onClick={() => void answer()}
            disabled={busy}
            className="btn-primary flex-1"
          >
            {busy ? 'Answering…' : 'I’m coming'}
          </button>
        </div>
      </div>
    </div>
  );
}

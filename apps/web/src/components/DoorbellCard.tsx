'use client';

import { useState } from 'react';
import { Bell } from 'lucide-react';
import {
  cancelDoorbell,
  DOORBELL_ANSWER_SHOWN_MS,
  doorbellAnswer,
  DoorbellEvent,
  formatRelativeTime,
  isDoorbellRinging,
  ringDoorbell,
  useDoorbellEvents,
} from '@familyline/shared';
import { friendlyError } from '@/lib/friendlyError';

function whatHappened(event: DoorbellEvent): string {
  if (event.status === 'acknowledged') {
    return event.acknowledgedByName ? `Answered by ${event.acknowledgedByName}` : 'Answered';
  }
  if (event.status === 'dismissed') return 'Cancelled';
  return isDoorbellRinging(event)
    ? 'Ringing now'
    : event.acknowledgedByName
      ? `${event.acknowledgedByName} said later`
      : 'No answer';
}

interface DoorbellCardProps {
  groupId: string;
  groupName: string;
  uid: string;
  name: string;
  onMessage: (message: string) => void;
}

export function DoorbellCard({ groupId, groupName, uid, name, onMessage }: DoorbellCardProps) {
  const { events, ringing } = useDoorbellEvents([groupId]);
  const [busy, setBusy] = useState(false);
  const [showRecent, setShowRecent] = useState(false);
  const mine = ringing.find((event) => event.ringerUid === uid);
  const myLast = events.find((event) => event.ringerUid === uid);
  const answer =
    myLast && Date.now() - myLast.createdAt <= DOORBELL_ANSWER_SHOWN_MS
      ? doorbellAnswer(myLast)
      : null;

  const run = async (work: () => Promise<void>, done?: string) => {
    setBusy(true);
    try {
      await work();
      if (done) onMessage(done);
    } catch (err) {
      onMessage(friendlyError(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <section className="card mt-6 !p-4">
      <div className="flex items-center gap-3">
        <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-accent/20 text-amber-700">
          <Bell className="h-6 w-6" aria-hidden />
        </span>
        <div className="min-w-0 flex-1">
          <h2 className="font-bold text-navy">Doorbell</h2>
          <p className={answer ? 'font-semibold text-navy' : 'text-sm text-navy/70'} role="status">
            {answer ??
              (mine ? 'Waiting for someone to answer…' : 'Tell everyone you’re at the door')}
          </p>
        </div>
        {mine ? (
          <button
            type="button"
            disabled={busy}
            onClick={() => void run(() => cancelDoorbell(mine.id))}
            className="btn-secondary !px-5"
          >
            Stop
          </button>
        ) : (
          <button
            type="button"
            disabled={busy}
            onClick={() =>
              void run(
                () => ringDoorbell({ groupId, groupName, ringerUid: uid, ringerName: name }),
                'Ding dong! We’re letting your family know.'
              )
            }
            className="btn-gold !px-5"
          >
            Ring
          </button>
        )}
      </div>
      {events.length > 0 && (
        <button
          type="button"
          onClick={() => setShowRecent((open) => !open)}
          aria-expanded={showRecent}
          className="mt-1 min-h-touch text-sm font-semibold text-brand"
        >
          {showRecent ? 'Hide who rang recently' : 'See who rang recently'}
        </button>
      )}
      {showRecent && (
        <ul className="space-y-2">
          {events.slice(0, 5).map((event) => (
            <li key={event.id} className="flex justify-between gap-3 text-sm">
              <span>
                <span className="font-semibold text-navy">{event.ringerName}</span>
                <span className="block text-navy/70">{whatHappened(event)}</span>
              </span>
              <span className="shrink-0 text-navy/60">{formatRelativeTime(event.createdAt)}</span>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

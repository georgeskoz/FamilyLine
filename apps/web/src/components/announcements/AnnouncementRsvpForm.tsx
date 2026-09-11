'use client';

import { useEffect, useState } from 'react';
import {
  collection,
  doc,
  onSnapshot,
  setDoc,
} from 'firebase/firestore';
import {
  Announcement,
  AnnouncementRsvp,
  AnnouncementRsvpStatus,
  getDb,
} from '@familyline/shared';

interface AnnouncementRsvpFormProps {
  announcement: Announcement;
  uid: string;
  displayName: string;
}

export function AnnouncementRsvpForm({
  announcement,
  uid,
  displayName,
}: AnnouncementRsvpFormProps) {
  const details = announcement.eventDetails;
  const [status, setStatus] = useState<AnnouncementRsvpStatus>('yes');
  const [guestCount, setGuestCount] = useState(1);
  const [ceremony, setCeremony] = useState(true);
  const [reception, setReception] = useState(false);
  const [rsvps, setRsvps] = useState<AnnouncementRsvp[]>([]);
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState('');

  const showParts =
    announcement.category === 'wedding' || announcement.category === 'passing';
  const ceremonyLabel =
    announcement.category === 'passing' ? 'Service' : 'Ceremony';
  const receptionLabel =
    announcement.category === 'wedding' ? 'Restaurant / reception' : 'Reception';

  useEffect(() => {
    if (!details?.rsvpEnabled) return;
    const unsub = onSnapshot(
      collection(getDb(), 'announcements', announcement.id, 'rsvps'),
      (snap) => {
        const items = snap.docs.map((d) => ({
          uid: d.id,
          ...d.data(),
        })) as AnnouncementRsvp[];
        setRsvps(items);
        const mine = items.find((r) => r.uid === uid);
        if (mine) {
          setStatus(mine.status);
          setGuestCount(Math.max(1, mine.guestCount || 1));
          setCeremony(Boolean(mine.attendingCeremony));
          setReception(Boolean(mine.attendingReception));
        }
      }
    );
    return unsub;
  }, [announcement.id, details?.rsvpEnabled, uid]);

  if (!details?.rsvpEnabled) return null;

  const yesGuests = rsvps
    .filter((r) => r.status === 'yes')
    .reduce((sum, r) => sum + (r.guestCount || 0), 0);

  const save = async () => {
    setSaving(true);
    setMessage('');
    try {
      await setDoc(doc(getDb(), 'announcements', announcement.id, 'rsvps', uid), {
        uid,
        displayName,
        status,
        guestCount: status === 'no' ? 0 : guestCount,
        attendingCeremony: status !== 'no' && ceremony,
        attendingReception: status !== 'no' && reception,
        updatedAt: Date.now(),
      });
      setMessage('RSVP saved.');
    } catch (err) {
      setMessage(err instanceof Error ? err.message : 'Could not save RSVP.');
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="mt-3 rounded-xl border border-amber-600/30 bg-white/70 p-3">
      <p className="text-sm font-extrabold text-navy">Will you attend?</p>
      {yesGuests > 0 && (
        <p className="text-xs text-navy/55">
          {yesGuests} confirmed guest{yesGuests === 1 ? '' : 's'} so far
        </p>
      )}
      <div className="mt-2 flex flex-wrap gap-2">
        {(['yes', 'no', 'maybe'] as const).map((value) => (
          <button
            key={value}
            type="button"
            onClick={() => setStatus(value)}
            className={`rounded-full px-3 py-1 text-sm font-semibold ${
              status === value ? 'bg-navy text-white' : 'bg-white ring-1 ring-navy/10'
            }`}
          >
            {value === 'yes' ? 'Yes' : value === 'no' ? 'No' : 'Maybe'}
          </button>
        ))}
      </div>
      {status !== 'no' && (
        <>
          <div className="mt-3 flex items-center gap-3 text-sm">
            <span className="font-semibold text-navy">How many people?</span>
            <button
              type="button"
              className="rounded-full px-2 ring-1 ring-navy/15"
              onClick={() => setGuestCount((n) => Math.max(1, n - 1))}
            >
              −
            </button>
            <span className="font-bold">{guestCount}</span>
            <button
              type="button"
              className="rounded-full px-2 ring-1 ring-navy/15"
              onClick={() => setGuestCount((n) => Math.min(20, n + 1))}
            >
              +
            </button>
          </div>
          {showParts && (
            <div className="mt-2 space-y-1 text-sm">
              <label className="flex items-center gap-2">
                <input
                  type="checkbox"
                  checked={ceremony}
                  onChange={(e) => setCeremony(e.target.checked)}
                />
                {ceremonyLabel}
              </label>
              <label className="flex items-center gap-2">
                <input
                  type="checkbox"
                  checked={reception}
                  onChange={(e) => setReception(e.target.checked)}
                />
                {receptionLabel}
              </label>
            </div>
          )}
        </>
      )}
      <button
        type="button"
        onClick={save}
        disabled={saving}
        className="btn-navy mt-3 px-3 py-1.5 text-sm"
      >
        {saving ? 'Saving…' : 'Save RSVP'}
      </button>
      {message && <p className="mt-2 text-xs text-navy/60">{message}</p>}
    </div>
  );
}

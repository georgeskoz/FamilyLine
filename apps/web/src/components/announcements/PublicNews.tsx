'use client';

import { useEffect, useState } from 'react';
import {
  arrayUnion,
  collection,
  doc,
  limit,
  onSnapshot,
  orderBy,
  query,
  where,
  writeBatch,
} from 'firebase/firestore';
import { Announcement, FamilyGroup, getDb, Report, User } from '@familyline/shared';
import { friendlyError } from '@/lib/friendlyError';
import { AnnouncementCard } from './AnnouncementCard';

const REASONS: Record<Report['reason'], string> = {
  bullying: 'Bullying or hate',
  sexual: 'Nudity or sexual content',
  violence: 'Violence or threats',
  child: 'A child may be at risk',
  other: 'Something else',
};

interface PublicNewsProps {
  uid: string;
  profile: User;
  groups: FamilyGroup[];
}

/** News that other families shared with everyone on FamilyLine. */
export function PublicNews({ uid, profile, groups }: PublicNewsProps) {
  const [news, setNews] = useState<Announcement[]>([]);
  const [hidden, setHidden] = useState<string[]>([]);
  const [reporting, setReporting] = useState('');
  const [message, setMessage] = useState('');
  const [showAll, setShowAll] = useState(false);

  useEffect(
    () =>
      onSnapshot(
        query(
          collection(getDb(), 'announcements'),
          where('visibility', '==', 'everyone'),
          orderBy('createdAt', 'desc'),
          limit(50)
        ),
        (snap) =>
          setNews(snap.docs.map((item) => ({ ...item.data(), id: item.id }) as Announcement)),
        (err) => {
          console.error('[public news] listener failed:', err);
          setNews([]);
        }
      ),
    []
  );

  const nearby = new Set(groups.flatMap((g) => [g.id, ...(g.connectedGroupIds ?? [])]));
  const visible = news.filter(
    (item) =>
      !nearby.has(item.groupId) &&
      !(item.authorUid in (profile.blockedPeople ?? {})) &&
      !(profile.hiddenContent ?? []).includes(item.id) &&
      !hidden.includes(item.id)
  );

  const report = async (item: Announcement, reason: Report['reason']) => {
    try {
      const db = getDb();
      const batch = writeBatch(db);
      batch.set(doc(collection(db, 'reports')), {
        reporterUid: uid,
        reason,
        note: '',
        status: 'open',
        createdAt: Date.now(),
        targetType: 'announcement',
        targetId: item.id,
        reportedUid: item.authorUid,
        reportedName: item.authorName,
        groupId: item.groupId,
        text: [item.title, item.body].filter(Boolean).join('\n\n').slice(0, 2000),
        mediaUrl: item.media?.[0]?.url ?? '',
        mediaType: item.media?.[0] ? 'photo' : '',
      });
      batch.update(doc(db, 'users', uid), { hiddenContent: arrayUnion(item.id) });
      await batch.commit();
      setHidden((ids) => [...ids, item.id]);
      setMessage('Thank you. We’ll look at it within 24 hours, and you won’t see it again.');
    } catch (err) {
      setMessage(friendlyError(err, 'We couldn’t send your report. Please try again.'));
    } finally {
      setReporting('');
    }
  };

  if (visible.length === 0 && !message) return null;

  return (
    <section className="mb-8">
      <h2 className="mb-3 text-lg font-extrabold text-navy">News from other families</h2>
      {message && (
        <p role="status" className="mb-3 text-sm text-navy/70">
          {message}
        </p>
      )}
      <div className="space-y-3">
        {(showAll ? visible : visible.slice(0, 3)).map((item) => (
          <div key={item.id}>
            <AnnouncementCard announcement={item} canAnswer={false} />
            {reporting === item.id ? (
              <div className="mt-2 flex flex-wrap gap-2" role="group" aria-label="Why report this?">
                {(Object.keys(REASONS) as Report['reason'][]).map((reason) => (
                  <button
                    key={reason}
                    type="button"
                    className="btn-secondary min-h-touch px-3 text-sm"
                    onClick={() => void report(item, reason)}
                  >
                    {REASONS[reason]}
                  </button>
                ))}
                <button
                  type="button"
                  className="min-h-touch px-3 text-sm font-semibold text-navy/70"
                  onClick={() => setReporting('')}
                >
                  Cancel
                </button>
              </div>
            ) : (
              <button
                type="button"
                className="min-h-touch px-1 text-sm font-semibold text-navy/70 underline"
                onClick={() => setReporting(item.id)}
              >
                Report
              </button>
            )}
          </div>
        ))}
      </div>
      {!showAll && visible.length > 3 && (
        <button type="button" className="btn-secondary mt-3" onClick={() => setShowAll(true)}>
          See more public news
        </button>
      )}
    </section>
  );
}

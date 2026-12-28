'use client';

import { useEffect, useState } from 'react';
import { collection, limit, onSnapshot, orderBy, query, where } from 'firebase/firestore';
import { Announcement, FamilyGroup, getDb } from '@familyline/shared';
import { useHiddenFromMe } from '@/components/Safety';
import { AnnouncementCard } from './AnnouncementCard';

interface PublicNewsProps {
  groups: FamilyGroup[];
}

/** News that other families shared with everyone on FamilyLine. */
export function PublicNews({ groups }: PublicNewsProps) {
  const [news, setNews] = useState<Announcement[]>([]);
  const { isBlocked, isHidden } = useHiddenFromMe();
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
    (item) => !nearby.has(item.groupId) && !isBlocked(item.authorUid) && !isHidden(item.id)
  );

  if (visible.length === 0) return null;

  return (
    <section className="mb-8">
      <h2 className="mb-3 text-lg font-extrabold text-navy">News from other families</h2>
      <div className="space-y-3">
        {(showAll ? visible : visible.slice(0, 3)).map((item) => (
          <AnnouncementCard key={item.id} announcement={item} canAnswer={false} />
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

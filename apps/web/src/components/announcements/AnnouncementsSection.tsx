'use client';

import { useEffect, useState } from 'react';
import { collection, onSnapshot, orderBy, query, where } from 'firebase/firestore';
import { Megaphone, Plus } from 'lucide-react';
import { Announcement, getDb } from '@familyline/shared';
import { useHiddenFromMe } from '@/components/Safety';
import { AnnouncementCard } from './AnnouncementCard';
import { AnnouncementRsvpForm } from './AnnouncementRsvpForm';
import { CreateAnnouncementForm } from './CreateAnnouncementForm';

interface AnnouncementsSectionProps {
  groupId: string;
  groupName: string;
  authorUid: string;
  authorName: string;
  canPostPublicly: boolean;
}

export function AnnouncementsSection({
  groupId,
  groupName,
  authorUid,
  authorName,
  canPostPublicly,
}: AnnouncementsSectionProps) {
  const [all, setAnnouncements] = useState<Announcement[]>([]);
  const { isBlocked, isHidden } = useHiddenFromMe();
  const announcements = all.filter((item) => !isBlocked(item.authorUid) && !isHidden(item.id));
  const [loading, setLoading] = useState(true);
  const [showForm, setShowForm] = useState(false);

  useEffect(() => {
    if (!groupId) {
      setAnnouncements([]);
      setLoading(false);
      return;
    }

    const q = query(
      collection(getDb(), 'announcements'),
      where('groupId', '==', groupId),
      orderBy('createdAt', 'desc')
    );

    const unsubscribe = onSnapshot(
      q,
      (snapshot) => {
        setAnnouncements(
          snapshot.docs.map((docSnap) => ({
            id: docSnap.id,
            ...docSnap.data(),
          })) as Announcement[]
        );
        setLoading(false);
      },
      (err) => {
        console.error('[announcements] listener failed:', err);
        setAnnouncements([]);
        setLoading(false);
      }
    );

    return unsubscribe;
  }, [groupId]);

  return (
    <section className="mb-8">
      <div className="mb-3 flex items-center justify-between gap-2">
        <div className="flex items-center gap-2">
          <Megaphone className="h-5 w-5 text-amber-700" />
          <h2 className="text-lg font-extrabold text-navy">Family news</h2>
        </div>
        {!showForm && (
          <button
            type="button"
            onClick={() => setShowForm(true)}
            className="btn-secondary gap-1 px-3 py-1.5 text-sm"
          >
            <Plus className="h-4 w-4" />
            Add news
          </button>
        )}
      </div>
      {showForm && (
        <div className="mb-4">
          <CreateAnnouncementForm
            groupId={groupId}
            groupName={groupName}
            authorUid={authorUid}
            authorName={authorName}
            canPostPublicly={canPostPublicly}
            onCreated={() => setShowForm(false)}
            onCancel={() => setShowForm(false)}
          />
        </div>
      )}

      {loading ? (
        <div className="flex justify-center py-6">
          <div className="h-6 w-6 animate-spin rounded-full border-4 border-navy/20 border-t-brand" />
        </div>
      ) : announcements.length === 0 ? (
        <div className="rounded-2xl border border-dashed border-amber-600/30 bg-[#FFF8EC]/60 px-4 py-6 text-sm text-navy/55">
          No news yet. Share a birthday, a wedding, a new baby or anything the family should know.
        </div>
      ) : (
        <div className="space-y-3">
          {announcements.map((item) => (
            <div key={item.id}>
              <AnnouncementCard announcement={item} />
              <AnnouncementRsvpForm announcement={item} uid={authorUid} displayName={authorName} />
            </div>
          ))}
        </div>
      )}
    </section>
  );
}

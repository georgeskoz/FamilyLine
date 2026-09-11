'use client';

import {
  Announcement,
  announcementBadgeLabel,
  formatRelativeTime,
} from '@familyline/shared';

interface AnnouncementCardProps {
  announcement: Announcement;
}

export function AnnouncementCard({ announcement }: AnnouncementCardProps) {
  const badge = announcementBadgeLabel(announcement);

  return (
    <article className="rounded-2xl border-[1.5px] border-amber-600/40 bg-[#FFF8EC] p-4">
      <div className="mb-2 flex items-center gap-2">
        <span className="inline-flex items-center rounded-full bg-navy/5 px-2.5 py-1 text-xs font-bold uppercase tracking-wide text-navy">
          {badge}
        </span>
        {announcement.pinned && (
          <span className="text-xs font-semibold text-amber-700">Pinned</span>
        )}
      </div>
      <h3 className="text-base font-extrabold text-navy">{announcement.title}</h3>
      {announcement.body.trim() && (
        <p className="mt-1.5 line-clamp-4 text-sm leading-relaxed text-navy/80">
          {announcement.body}
        </p>
      )}
      <p className="mt-3 text-xs text-navy/50">
        {[
          announcement.authorName,
          announcement.groupName,
          formatRelativeTime(announcement.createdAt),
        ]
          .filter(Boolean)
          .join(' · ')}
      </p>
    </article>
  );
}

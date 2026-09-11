'use client';

import {
  Announcement,
  announcementBadgeLabel,
  formatRelativeTime,
} from '@familyline/shared';

interface AnnouncementCardProps {
  announcement: Announcement;
}

function formatEventDate(ms?: number): string {
  if (!ms) return '';
  return new Date(ms).toLocaleDateString(undefined, {
    month: 'short',
    day: 'numeric',
    year: 'numeric',
  });
}

export function AnnouncementCard({ announcement }: AnnouncementCardProps) {
  const badge = announcementBadgeLabel(announcement);
  const details = announcement.eventDetails;
  const when = [
    formatEventDate(details?.eventDateMs),
    details?.eventTimeText?.trim(),
    details?.ceremonyLocation?.trim() || details?.locationName?.trim(),
  ].filter(Boolean);

  return (
    <article className="rounded-2xl border-[1.5px] border-amber-600/40 bg-[#FFF8EC] p-4">
      <div className="mb-2 flex flex-wrap items-center gap-2">
        <span className="inline-flex items-center rounded-full bg-navy/5 px-2.5 py-1 text-xs font-bold uppercase tracking-wide text-navy">
          {badge}
        </span>
        {announcement.pinned && (
          <span className="text-xs font-semibold text-amber-700">Pinned</span>
        )}
        {details?.rsvpEnabled && (
          <span className="text-xs font-semibold text-amber-800">RSVP open</span>
        )}
      </div>
      <h3 className="text-base font-extrabold text-navy">{announcement.title}</h3>
      {details?.honoreeNames?.trim() && (
        <p className="mt-1 text-sm font-semibold text-navy/70">{details.honoreeNames}</p>
      )}
      {when.length > 0 && (
        <p className="mt-1 text-sm font-medium text-navy">{when.join(' · ')}</p>
      )}
      {announcement.category === 'wedding' && details?.receptionLocation && (
        <p className="mt-1 text-sm text-navy/75">
          Reception: {details.receptionLocation}
          {details.receptionTime ? ` · ${details.receptionTime}` : ''}
        </p>
      )}
      {announcement.category === 'passing' && (
        <div className="mt-2 space-y-0.5 text-sm text-navy/75">
          {details?.visitationLocation && (
            <p>Visitation: {details.visitationLocation}</p>
          )}
          {details?.ceremonyLocation && <p>Service: {details.ceremonyLocation}</p>}
          {details?.flowersOrDonations && (
            <p>Flowers / donations: {details.flowersOrDonations}</p>
          )}
        </div>
      )}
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

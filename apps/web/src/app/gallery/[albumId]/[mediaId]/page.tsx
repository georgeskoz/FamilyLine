'use client';

import { useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { useParams } from 'next/navigation';
import { ArrowLeft, ChevronLeft, ChevronRight } from 'lucide-react';
import { doc, getDoc } from 'firebase/firestore';
import { getDb, useAlbumMedia, Media, Album, formatRelativeTime } from '@familyline/shared';
import { AppShell } from '@/components/AppShell';
import { SafetyMenu, useHiddenFromMe } from '@/components/Safety';
import { AuthGuard } from '@/components/AuthGuard';

export default function MediaPage() {
  const params = useParams();
  const albumId = params.albumId as string;
  const mediaId = params.mediaId as string;
  const { media: all, loading } = useAlbumMedia(albumId);
  const { isBlocked, isHidden } = useHiddenFromMe();
  const media = useMemo(
    () => all.filter((m) => !isBlocked(m.uploaderUid) && !isHidden(m.id)),
    [all, isBlocked, isHidden]
  );
  const [album, setAlbum] = useState<Album | null>(null);
  const [item, setItem] = useState<Media | null>(null);

  useEffect(() => {
    getDoc(doc(getDb(), 'albums', albumId)).then((snap) => {
      if (snap.exists()) {
        const data = snap.data();
        setAlbum({
          id: snap.id,
          groupId: String(data.groupId ?? ''),
          name: String(data.name ?? 'Album'),
          description: String(data.description ?? ''),
          coverUrl: String(data.coverUrl ?? ''),
          createdByUid: String(data.createdByUid ?? ''),
          createdByName: String(data.createdByName ?? ''),
          createdAt: Number(data.createdAt ?? 0),
          mediaCount: Number(data.mediaCount ?? 0),
        });
      }
    });
  }, [albumId]);

  useEffect(() => {
    const found = media.find((m) => m.id === mediaId);
    if (found) {
      setItem(found);
      return;
    }
    getDoc(doc(getDb(), 'media', mediaId)).then((snap) => {
      if (snap.exists()) {
        const data = snap.data();
        setItem({
          id: snap.id,
          albumId: String(data.albumId ?? ''),
          groupId: String(data.groupId ?? ''),
          uploaderUid: String(data.uploaderUid ?? ''),
          uploaderName: String(data.uploaderName ?? ''),
          type: (data.type as Media['type']) ?? 'photo',
          url: String(data.url ?? ''),
          thumbnailUrl: String(data.thumbnailUrl ?? data.url ?? ''),
          caption: String(data.caption ?? ''),
          uploadedAt: Number(data.uploadedAt ?? 0),
          flagged: Boolean(data.flagged),
        });
      }
    });
  }, [media, mediaId]);

  const currentIndex = media.findIndex((m) => m.id === mediaId);
  const prevItem = currentIndex > 0 ? media[currentIndex - 1] : null;
  const nextItem =
    currentIndex >= 0 && currentIndex < media.length - 1 ? media[currentIndex + 1] : null;

  return (
    <AuthGuard>
      <AppShell>
        <div className="mb-4 flex items-center justify-between">
          <Link
            href={`/gallery/${albumId}`}
            className="inline-flex items-center gap-2 text-sm font-medium text-navy/70"
          >
            <ArrowLeft className="h-4 w-4" />
            {album?.name ?? 'Album'}
          </Link>
          <div className="flex gap-2">
            {prevItem && (
              <Link
                href={`/gallery/${albumId}/${prevItem.id}`}
                className="flex min-h-touch min-w-touch items-center justify-center rounded-xl border border-navy/15 bg-white"
                aria-label="Previous"
              >
                <ChevronLeft className="h-5 w-5" />
              </Link>
            )}
            {nextItem && (
              <Link
                href={`/gallery/${albumId}/${nextItem.id}`}
                className="flex min-h-touch min-w-touch items-center justify-center rounded-xl border border-navy/15 bg-white"
                aria-label="Next"
              >
                <ChevronRight className="h-5 w-5" />
              </Link>
            )}
          </div>
        </div>

        {loading && !item ? (
          <div className="flex justify-center py-12">
            <div className="h-8 w-8 animate-spin rounded-full border-4 border-navy/20 border-t-navy" />
          </div>
        ) : !item || isBlocked(item.uploaderUid) || isHidden(item.id) ? (
          <div className="card py-10 text-center text-navy/60">This is no longer in the album.</div>
        ) : (
          <div className="space-y-4">
            <div className="overflow-hidden rounded-2xl bg-black">
              {item.type === 'video' ? (
                <video src={item.url} controls className="max-h-[70vh] w-full" playsInline />
              ) : (
                // eslint-disable-next-line @next/next/no-img-element
                <img
                  src={item.url}
                  alt={item.caption || 'Family photo'}
                  className="max-h-[70vh] w-full object-contain"
                />
              )}
            </div>
            <div className="card">
              {item.caption && <p className="mb-2 text-lg font-medium text-navy">{item.caption}</p>}
              <div className="flex items-center justify-between gap-2">
                <p className="text-sm text-navy/60">
                  {item.uploaderName || 'Family member'} · {formatRelativeTime(item.uploadedAt)}
                </p>
                <SafetyMenu
                  target={{
                    targetType: 'media',
                    targetId: item.id,
                    reportedUid: item.uploaderUid,
                    reportedName: item.uploaderName ?? '',
                    groupId: item.groupId,
                    text: item.caption,
                    mediaUrl: item.url,
                    mediaType: item.type,
                  }}
                />
              </div>
            </div>
          </div>
        )}
      </AppShell>
    </AuthGuard>
  );
}
